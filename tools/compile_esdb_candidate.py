"""Build a notice-bound ESDB protection candidate; never install or publish it."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re

from language_data import download, git_blob

SOURCE_ID = "scowl-en_US"
SOURCE_BLOB = "2f851e84a7f58f928f0ca852ee3c156381a8ca54"
NOTICE_SHA256 = "9101b00a7d504f925073d1360c4745c58bd76329f163542ab01fb8de710ad96a"
REVISION = "fb126c0b3666c73ee6e2e76a0302c3725cca0ac7"
UPSTREAM = f"https://raw.githubusercontent.com/en-wl/wordlist-diff/{REVISION}/"
HEADER = b"# better-autocorrect-protection-v1 candidate-only\n"
MAX_RAW = 8 * 1024 * 1024
MAX_NOTICE = 64 * 1024
MAX_OUTPUT = 4 * 1024 * 1024
MAX_WORDS = 250_000
WORD = re.compile(r"[a-z]{3,32}\Z")

def sha256(data):
    return hashlib.sha256(data).hexdigest()

def verify(raw, notice):
    if not 0 < len(raw) <= MAX_RAW or not 0 < len(notice) <= MAX_NOTICE:
        raise ValueError("source or notice outside size bounds")
    if git_blob(raw) != SOURCE_BLOB or sha256(notice) != NOTICE_SHA256:
        raise ValueError("reviewed source or notice pin mismatch")

def compile_words(raw):
    if not 0 < len(raw) <= MAX_RAW:
        raise ValueError("source outside size bounds")
    words, counts = set(), Counter()
    for line in raw.decode("utf-8-sig").split("\n"):
        if line.endswith("\r"):
            line = line[:-1]
        if not line:
            continue
        if any(ord(c) < 32 or ord(c) == 127 for c in line):
            raise ValueError("control character in source")
        counts["source_rows"] += 1
        if not WORD.fullmatch(line):
            counts["unsupported"] += 1
        elif line in words:
            counts["duplicates"] += 1
        else:
            words.add(line)
            if len(words) > MAX_WORDS:
                raise ValueError("word count exceeds budget")
    if not words:
        raise ValueError("empty candidate vocabulary")
    pack = HEADER + ("\n".join(sorted(words)) + "\n").encode("ascii")
    if len(pack) > MAX_OUTPUT:
        raise ValueError("candidate exceeds byte budget")
    return pack, {"entries": len(words), "bytes": len(pack), **counts}

def build(raw, notice):
    verify(raw, notice)
    pack, counts = compile_words(raw)
    if counts["entries"] < 10_000:
        raise ValueError("real source below coverage smoke floor")
    return pack, {
        "schema": 1, "status": "candidate-only", "role": "exact-token-protection",
        "source": SOURCE_ID, "revision": REVISION, "source_blob": SOURCE_BLOB,
        "source_sha256": sha256(raw), "notice_sha256": sha256(notice),
        "candidate_sha256": sha256(pack), **counts,
    }

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    raw = download(UPSTREAM + "en_US.txt")
    notice = download(UPSTREAM + "Copyright")
    pack, report = build(raw, notice)
    if build(raw, notice) != (pack, report):
        raise ValueError("non-deterministic compilation")
    args.output.mkdir(parents=True, exist_ok=False)
    (args.output / "protection.txt").write_bytes(pack)
    (args.output / "Copyright").write_bytes(notice)
    (args.output / "report.json").write_text(
        json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, sort_keys=True, indent=2))

if __name__ == "__main__":
    main()
