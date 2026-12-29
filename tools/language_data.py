"""Acquire pinned research datasets. No runtime dependency or implicit redistribution."""
import argparse
import base64
from collections import Counter
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import unicodedata
from urllib.error import HTTPError
from urllib.request import urlopen
from time import sleep

MAX_DOWNLOAD = 32 * 1024 * 1024

def git_blob(data):
    return hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()

def download(url, encoded=False):
    # Retry only transient HTTP responses; never retry malformed or changed data.
    delays = (2, 4, 8, 16)
    for attempt in range(len(delays) + 1):
        try:
            with urlopen(url, timeout=90) as response:
                data = response.read(MAX_DOWNLOAD + 1)
            break
        except HTTPError as error:
            if error.code not in {429, 502, 503, 504} or attempt == len(delays):
                raise
            error.close()
            sleep(delays[attempt])
    if len(data) > MAX_DOWNLOAD:
        raise ValueError("download exceeds size limit")
    return base64.b64decode(b"".join(data.split()), validate=True) if encoded else data

def normalized(value):
    return unicodedata.normalize("NFC", value.replace("’", "'")).casefold()

def token(value):
    return bool(value and len(value) <= 64 and any(c.isalpha() for c in value)
                and all(c.isalpha() or unicodedata.category(c).startswith("M") or c in "'-" for c in value))

def fields(line):
    result = {}
    for part in line.split(","):
        key, sep, value = part.partition("=")
        if not sep or not key or key in result:
            raise ValueError(f"invalid combined record: {line[:100]}")
        result[key] = value
    return result

AOSP_FIELDS = {"word", "f", "flags", "originalFreq", "not_a_word", "possibly_offensive", "blacklist"}

def aosp_eligible(value, attrs):
    # Only known benign metadata is accepted; nonempty compact flags stay quarantined.
    original = attrs.get("originalFreq")
    return (token(value) and attrs["f"] != "whitelist" and int(attrs["f"]) > 0
            and set(attrs) <= AOSP_FIELDS
            and attrs.get("flags", "") == ""
            and (original is None or (original.isascii() and original.isdecimal()))
            and all(attrs.get(flag, "false") == "false" for flag in
                    ("not_a_word", "possibly_offensive", "blacklist")))

def parse_aosp(lines):
    parent = None
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("dictionary="):
            continue
        kind = line.partition("=")[0]
        if kind not in {"word", "shortcut", "bigram"}:
            raise ValueError(f"unrecognized combined record: {kind}")
        attrs = fields(line)
        value = attrs[kind]
        if not value or "f" not in attrs:
            raise ValueError("missing dictionary value or score")
        score = attrs["f"]
        if score != "whitelist" and not 0 <= int(score) <= 255:
            raise ValueError("unexpected AOSP score")
        record = {"kind":kind, "surface":value, "key":normalized(value),
                  "score":score if score == "whitelist" else int(score),
                  "attributes":attrs}
        if kind == "word":
            parent = value
            # Unknown flags remain visible, never silently become trusted vocabulary.
            record["eligible"] = aosp_eligible(value, attrs)
        else:
            if parent is None:
                raise ValueError("child record before parent")
            record["parent"] = parent
            record["eligible"] = False
        yield record

def parse_counts(lines, width):
    for line in lines:
        parts = line.split()
        if not parts:
            continue
        if len(parts) != width + 1:
            raise ValueError(f"invalid count row: {line[:100]}")
        count = int(parts[-1])
        if count < 0:
            raise ValueError("negative count")
        words = parts[:-1]
        yield {"kind":"word" if width == 1 else "bigram", "surface":" ".join(words),
               "key":" ".join(map(normalized, words)), "count":count,
               "eligible":False}  # frequency alone is not spelling validation

def parse_wordlist(lines):
    for line in lines:
        surface = line.strip()
        if surface:
            yield {"kind":"word", "surface":surface, "key":normalized(surface),
                   "valid_surface":token(surface), "eligible":False}

def parse_cmu(lines):
    for line in lines:
        line = line.split(" #", 1)[0].strip()
        if not line or line.startswith((";;;", "#")):
            continue
        parts = line.split()
        if len(parts) < 2:
            raise ValueError("missing pronunciation")
        surface = re.sub(r"\(\d+\)$", "", parts[0])
        yield {"kind":"pronunciation", "surface":surface, "key":normalized(surface),
               "phones":parts[1:], "variant":parts[0], "eligible":False}

def records(data, fmt):
    if fmt == "aosp":
        with gzip.GzipFile(fileobj=io.BytesIO(data)) as zipped:
            with io.TextIOWrapper(zipped, encoding="utf-8") as text:
                yield from parse_aosp(text)
    else:
        lines = io.StringIO(data.decode("utf-8-sig"))
        if fmt == "unigram":
            yield from parse_counts(lines, 1)
        elif fmt == "bigram":
            yield from parse_counts(lines, 2)
        elif fmt == "wordlist":
            yield from parse_wordlist(lines)
        elif fmt == "cmu":
            yield from parse_cmu(lines)
        else:
            raise ValueError(f"unknown format {fmt}")

def acquire(source, output):
    name = source["id"]
    encoded = source.get("encoding") == "gitiles-base64"
    raw = download(source["url"], encoded)
    if git_blob(raw) != source["blob"]:
        raise ValueError(f"{name}: source blob changed; review before updating pin")
    notice = download(source["notice"], encoded)
    if not notice.strip():
        raise ValueError(f"{name}: empty notice")
    (output / f"{name}.notice.txt").write_bytes(notice)
    counts = Counter()
    attribute_keys = Counter()
    flag_values = Counter()
    keys, eligible = set(), set()
    with (output / f"{name}.jsonl").open("w", encoding="utf-8", newline="\n") as handle:
        for record in records(raw, source["format"]):
            counts[record["kind"]] += 1
            if record["kind"] == "word":
                keys.add(record["key"])
                if source["format"] == "aosp":
                    attribute_keys.update(record["attributes"].keys())
                    flag_values[record["attributes"].get("flags", "<absent>")] += 1
            if record["eligible"]:
                eligible.add(record["key"])
            handle.write(json.dumps(record, ensure_ascii=False, sort_keys=True) + "\n")
    if not counts:
        raise ValueError(f"{name}: empty dataset")
    return {"id":name, "sha256":hashlib.sha256(raw).hexdigest(),
            "git_blob":source["blob"], "notice_sha256":hashlib.sha256(notice).hexdigest(),
            "counts":dict(counts), "unique_word_keys":len(keys),
            "candidate_eligible_keys":len(eligible), "attribute_keys":dict(attribute_keys),
            "flag_values":dict(flag_values), "source":source}, keys, eligible

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--manifest", type=Path, default=Path("data/sources.json"))
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    reports, errors = [], []
    union, trusted = set(), set()
    for source in json.loads(args.manifest.read_text())["sources"]:
        try:
            report, keys, eligible = acquire(source, args.output)
            reports.append(report)
            union.update(keys)
            trusted.update(eligible)
            if source["format"] == "aosp" and len(eligible) < 10_000:
                errors.append({"id":source["id"], "error":"candidate coverage below research smoke floor (10000)"})
        except (OSError, ValueError, EOFError) as exc:
            errors.append({"id":source["id"], "error":str(exc)})
    report = {"schema":1, "research_only":True, "sources":reports,
              "errors":errors, "unique_word_keys_union":len(union),
              "aosp_candidate_eligible_union":len(trusted)}
    (args.output / "report.json").write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(json.dumps(report, indent=2))
    if errors:
        raise SystemExit(1)

if __name__ == "__main__":
    main()
