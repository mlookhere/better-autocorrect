"""Compile pinned Tatoeba CC0 English TSV into bounded frequency evidence, not word validity."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re

SOURCE = "https://tatoeba.org/en/downloads#sentences-cc0"
MAX_BYTES = 128 * 1024 * 1024
MAX_ROWS = 1_000_000
MAX_WORDS = 100_000
MAX_PAIRS = 300_000
WORD = re.compile(r"[a-z]{1,32}")
PUNCTUATION = '.,!?;:"()[]'


def compile_counts(path: Path, expected_sha256: str) -> tuple[bytes, bytes, dict]:
    if not re.fullmatch(r"[0-9a-f]{64}", expected_sha256):
        raise ValueError("invalid SHA256")
    words, pairs = Counter(), Counter()
    seen_ids, seen_text = set(), set()
    rows = english = unique = 0
    digest = hashlib.sha256()
    with path.open("rb") as source:
        size = 0
        for raw in source:
            size += len(raw)
            digest.update(raw)
            rows += 1
            if size > MAX_BYTES or rows > MAX_ROWS or len(raw) > 8192:
                raise ValueError("input budget exceeded")
            fields = raw.decode("utf-8").rstrip("\r\n").split("\t")
            if len(fields) != 4 or not fields[0].isascii() or not fields[0].isdigit() or not fields[3]:
                raise ValueError("invalid CC0 export row")
            identifier, language, sentence, _ = fields
            if identifier in seen_ids:
                raise ValueError("duplicate sentence id")
            seen_ids.add(identifier)
            if language != "eng":
                continue
            english += 1
            key = hashlib.sha256(sentence.encode("utf-8")).digest()
            if key in seen_text:
                continue
            seen_text.add(key)
            unique += 1
            previous = None
            for surface in sentence.split():
                word = surface.strip(PUNCTUATION)
                lower = word.lower()
                if not WORD.fullmatch(lower) or not (word == lower or word == lower.capitalize()):
                    previous = None
                    continue
                words[lower] += 1
                if previous is not None and surface[0] not in PUNCTUATION:
                    pairs[previous, lower] += 1
                previous = lower if surface[-1] not in PUNCTUATION else None
            if len(words) > MAX_WORDS * 2 or len(pairs) > MAX_PAIRS * 4:
                raise ValueError("counter budget exceeded")
    if digest.hexdigest() != expected_sha256:
        raise ValueError("source SHA256 mismatch")
    if not words or not pairs:
        raise ValueError("empty English frequency evidence")
    selected = dict(sorted(words.items(), key=lambda item: (-item[1], item[0]))[:MAX_WORDS])
    eligible = ((pair, count) for pair, count in pairs.items()
                if count >= 2 and pair[0] in selected and pair[1] in selected)
    selected_pairs = dict(sorted(eligible, key=lambda item: (-item[1], item[0]))[:MAX_PAIRS])
    if not selected_pairs:
        raise ValueError("no repeated English pairs")
    unigram = "".join(f"{word}\t{count}\n" for word, count in sorted(selected.items())).encode()
    bigram = "".join(f"{a}\t{b}\t{count}\n" for (a, b), count in sorted(selected_pairs.items())).encode()
    manifest = {"schema": 1, "source": SOURCE, "license": "CC0-1.0",
                "source_sha256": expected_sha256, "rows": rows, "english_rows": english,
                "unique_english_sentences": unique, "observed_tokens": sum(words.values()),
                "observed_pairs": sum(pairs.values()), "unigrams": len(selected),
                "bigrams": len(selected_pairs), "unigram_sha256": hashlib.sha256(unigram).hexdigest(),
                "bigram_sha256": hashlib.sha256(bigram).hexdigest(),
                "frequency_evidence_only": True, "automatic_approved": False}
    return unigram, bigram, manifest


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    unigram, bigram, manifest = compile_counts(args.input, args.sha256)
    args.output.mkdir(parents=True, exist_ok=False)
    (args.output / "unigrams.tsv").write_bytes(unigram)
    (args.output / "bigrams.tsv").write_bytes(bigram)
    (args.output / "manifest.json").write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
