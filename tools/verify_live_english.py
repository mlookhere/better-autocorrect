"""Reproduce the pinned English Fiction / ESDB candidate assets, without raw corpus storage."""
import argparse
from collections import Counter
from pathlib import Path
import json
import re

from language_data import download, git_blob

WORD = re.compile(r"[a-z]{1,32}")
UNIGRAM = re.compile(r"([a-z]{1,32}),([1-9][0-9]*),([0-9.]+)")
BIGRAM = re.compile(r"([a-z]{1,32}) ([a-z]{1,32}),([1-9][0-9]*)")
MAX_COUNT = (1 << 64) - 1
FICTION_REVISION = "e20471c15a758be3362b16d07870b34df4f7ccc3"
ESDB_REVISION = "fb126c0b3666c73ee6e2e76a0302c3725cca0ac7"
FICTION = f"https://raw.githubusercontent.com/orgtre/google-books-ngram-frequency/{FICTION_REVISION}/ngrams/"
ESDB = f"https://raw.githubusercontent.com/en-wl/wordlist-diff/{ESDB_REVISION}/"
SOURCES = {
    "unigrams": (FICTION + "1grams_english-fiction.csv", "6759636c988aed072b560fc8edb745a8d6b9c408"),
    "bigrams": (FICTION + "2grams_english-fiction.csv", "60b1b722871e1dedf503eb4c0602d18a1b50a919"),
    "us": (ESDB + "en_US.txt", "2f851e84a7f58f928f0ca852ee3c156381a8ca54"),
    "gb": (ESDB + "en_GB-ise.txt", "ad745c6ba11bb6d5c7a3917d5ba441a2d3a39ea4"),
    "ca": (ESDB + "en_CA.txt", "93c40d877c4366efdd94028288c63a264f98784d"),
    "au": (ESDB + "en_AU.txt", "5861c7a65dd9a307714df7e33574840902169454"),
    "notice": (ESDB + "Copyright", "efca59787cec3cae06819a52eb8397a5ee81c8ac"),
}


def rows(data: bytes, header: str, limit: int):
    lines = data.decode("utf-8").splitlines()
    if not lines or lines[0] != header or not 1 <= len(lines) - 1 <= limit:
        raise ValueError("unexpected CSV header or row count")
    return lines[1:]


def derive(sources: dict[str, bytes]) -> tuple[dict[str, bytes], dict]:
    counts = {}
    rejected_words = rejected_pairs = 0
    for line in rows(sources["unigrams"], "ngram,freq,cumshare", 10000):
        match = UNIGRAM.fullmatch(line)
        if not match:
            rejected_words += 1
            continue
        word, value, _ = match.groups()
        count = int(value)
        if word in counts or count > MAX_COUNT:
            raise ValueError("duplicate word or excessive count")
        counts[word] = count

    pairs = {}
    incoming, outgoing = Counter(), Counter()
    for line in rows(sources["bigrams"], "ngram,freq", 5000):
        match = BIGRAM.fullmatch(line)
        if not match or any(word not in counts for word in match.groups()[:2]):
            rejected_pairs += 1
            continue
        a, b, value = match.groups()
        count = int(value)
        if (a, b) in pairs or not 2 <= count <= MAX_COUNT:
            raise ValueError("invalid or duplicate pair")
        outgoing[a] += count
        incoming[b] += count
        if outgoing[a] > counts[a] or incoming[b] > counts[b]:
            raise ValueError("inconsistent occurrence counts")
        pairs[a, b] = count

    dialects = {}
    for key in ("us", "gb", "ca", "au"):
        words = {line for line in sources[key].decode("utf-8").splitlines() if WORD.fullmatch(line)}
        if not 1 <= len(words) <= 250000:
            raise ValueError("invalid vocabulary size")
        dialects[key] = words
    protected = set().union(*dialects.values())
    candidates = counts.keys() & dialects["us"]
    if not candidates or not pairs or len(protected) > 250000:
        raise ValueError("missing or excessive evidence")
    if not sources["notice"].strip():
        raise ValueError("missing notice")

    def lines(words):
        return "".join(f"{word}\n" for word in sorted(words)).encode("ascii")

    assets = {
        "fiction/unigrams.tsv": "".join(f"{word}\t{counts[word]}\n" for word in sorted(counts)).encode("ascii"),
        "fiction/bigrams.tsv": "".join(f"{a}\t{b}\t{pairs[a, b]}\n" for a, b in sorted(pairs)).encode("ascii"),
        "validity/candidates.txt": lines(candidates),
        "validity/protected-dialects.txt": lines(protected),
        "validity/Copyright": sources["notice"],
    }
    metrics = {
        "unigrams": len(counts), "bigrams": len(pairs),
        "unigram_rejected": rejected_words, "bigram_rejected": rejected_pairs,
        "validity_words": len(dialects["us"]), "attested_candidates": len(candidates),
        "excluded_frequency_forms": len(counts) - len(candidates),
        "union_words": len(protected), "dialect_counts": {k: len(v) for k, v in dialects.items()},
    }
    return assets, metrics


def verify(root: Path, sources: dict[str, bytes]) -> dict:
    for key, (_, pin) in SOURCES.items():
        if git_blob(sources[key]) != pin:
            raise ValueError(f"source pin mismatch: {key}")
    assets, metrics = derive(sources)
    for path, expected in assets.items():
        if (root / path).read_bytes() != expected:
            raise ValueError(f"derived asset mismatch: {path}")
    return {**metrics, "asset_blobs": {path: git_blob(data) for path, data in assets.items()},
            "source_pins_verified": True, "automatic_approved": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path("data/live-english"))
    args = parser.parse_args()
    sources = {key: download(url) for key, (url, _) in SOURCES.items()}
    print(json.dumps(verify(args.root, sources), sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
