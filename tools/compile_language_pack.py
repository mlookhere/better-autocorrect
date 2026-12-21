"""Compile a reviewed, normalized AOSP research input; never ship automatically."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re

HEADER = "# better-autocorrect-lexicon-v1 research-only\n"
MAX_INPUT = 128 * 1024 * 1024
MAX_OUTPUT = 8 * 1024 * 1024
MAX_ENTRIES = 250_000
WORD = re.compile(r"[a-z]{1,32}\Z")
SOURCES = {"aosp-en-us", "aosp-en"}
KNOWN = {"word", "f", "flags", "originalFreq", "not_a_word", "possibly_offensive", "blacklist"}

def digest(data):
    return hashlib.sha256(data).hexdigest()

def compile_pack(raw, source, expected_sha256):
    if source not in SOURCES or len(raw) > MAX_INPUT:
        raise ValueError("unsupported source or input too large")
    if digest(raw) != expected_sha256:
        raise ValueError("normalized input SHA-256 mismatch")
    scores, blocked, counts = {}, set(), Counter()
    for line in raw.splitlines():
        if not line.strip():
            continue
        row = json.loads(line)
        if not isinstance(row, dict) or row.get("kind") not in {"word", "shortcut", "bigram"}:
            raise ValueError("invalid normalized record")
        if row["kind"] != "word":
            counts["nonword"] += 1
            continue
        surface, key, score, attrs = (row.get(k) for k in ("surface", "key", "score", "attributes"))
        if not isinstance(surface, str) or not isinstance(key, str) or not isinstance(attrs, dict):
            raise ValueError("invalid word record")
        # Require exact lowercase surface; never promote a name by case folding.
        if not WORD.fullmatch(surface) or key != surface:
            counts["case_or_unsupported"] += 1
            continue
        original = attrs.get("originalFreq")
        safe = (row.get("eligible") is True and type(score) is int and 1 <= score <= 255
                and attrs.get("word") == surface and attrs.get("f") == str(score)
                and set(attrs) <= KNOWN and attrs.get("flags", "") == ""
                and (original is None or (isinstance(original, str) and original.isascii() and original.isdecimal()))
                and all(attrs.get(f, "false") == "false" for f in ("not_a_word", "possibly_offensive", "blacklist")))
        if not safe:
            blocked.add(key)
            counts["quarantined"] += 1
            continue
        if key in scores:
            counts["duplicate"] += 1
        scores[key] = max(scores.get(key, 0), score)
    for key in blocked:
        scores.pop(key, None)
    if not 0 < len(scores) <= MAX_ENTRIES:
        raise ValueError("empty or oversized language pack")
    output = (HEADER + "".join(f"{word}\t{scores[word]}\n" for word in sorted(scores))).encode("ascii")
    if len(output) > MAX_OUTPUT:
        raise ValueError("language pack too large")
    return output, {"schema": 1, "research_only": True, "source": source,
                    "input_sha256": expected_sha256, "pack_sha256": digest(output),
                    "entries": len(scores), "bytes": len(output), "excluded": dict(counts),
                    "conflicted_keys": len(blocked), "score_kind": "aosp-raw-ordinal"}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path)
    parser.add_argument("--source", required=True, choices=sorted(SOURCES))
    parser.add_argument("--expected-sha256", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.input.stat().st_size > MAX_INPUT:
        parser.error("input too large")
    data, report = compile_pack(args.input.read_bytes(), args.source, args.expected_sha256)
    args.output.mkdir(parents=True, exist_ok=False)
    (args.output / "lexicon.tsv").write_bytes(data)
    (args.output / "pack-report.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(json.dumps(report, indent=2, sort_keys=True))

if __name__ == "__main__":
    main()
