"""Acquire the publisher's explicit English CC0 export; never the general dump."""
import argparse
import bz2
import hashlib
import json
from pathlib import Path
import re
import tempfile
from urllib.request import Request, urlopen

from compile_live_english import compile_counts, MAX_BYTES

URL = "https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences_CC0.tsv.bz2"
MAX_ARCHIVE_BYTES = 16 * 1024 * 1024
CHUNK = 64 * 1024


def copy_bounded(source, destination, limit):
    digest = hashlib.sha256()
    size = 0
    while block := source.read(CHUNK):
        size += len(block)
        if size > limit:
            raise ValueError("download or extraction budget exceeded")
        digest.update(block)
        destination.write(block)
    if size == 0:
        raise ValueError("empty source")
    return digest.hexdigest(), size


def unpack(archive: Path, destination: Path, expected_sha256: str | None):
    if archive.stat().st_size > MAX_ARCHIVE_BYTES:
        raise ValueError("archive budget exceeded")
    with archive.open("rb") as source:
        archive_sha256 = hashlib.file_digest(source, "sha256").hexdigest()
    if expected_sha256 is not None and archive_sha256 != expected_sha256:
        raise ValueError("archive SHA256 mismatch")
    with bz2.open(archive, "rb") as source, destination.open("xb") as target:
        input_sha256, input_bytes = copy_bounded(source, target, MAX_BYTES)
    return archive_sha256, input_sha256, input_bytes


def acquire(output: Path, expected_sha256: str | None) -> None:
    if expected_sha256 is not None and not re.fullmatch(r"[0-9a-f]{64}", expected_sha256):
        raise ValueError("invalid archive SHA256")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        archive = root / "source.bz2"
        tsv = root / "source.tsv"
        request = Request(URL, headers={"User-Agent": "BetterAutocorrect/asset-audit"})
        with urlopen(request, timeout=30) as response, archive.open("xb") as target:
            if response.geturl() != URL:
                raise ValueError("unexpected source redirect")
            downloaded_sha256, archive_bytes = copy_bounded(response, target, MAX_ARCHIVE_BYTES)
        archive_sha256, input_sha256, input_bytes = unpack(archive, tsv, expected_sha256)
        if downloaded_sha256 != archive_sha256:
            raise ValueError("download identity mismatch")
        unigrams, bigrams, manifest = compile_counts(tsv, input_sha256)
        manifest.update({"archive_url": URL, "archive_sha256": archive_sha256,
                         "archive_bytes": archive_bytes, "input_bytes": input_bytes,
                         "archive_pin_verified": expected_sha256 is not None})
        output.mkdir(parents=True, exist_ok=False)
        (output / "unigrams.tsv").write_bytes(unigrams)
        (output / "bigrams.tsv").write_bytes(bigrams)
        (output / "manifest.json").write_text(json.dumps(manifest, sort_keys=True, indent=2) + "\n",
                                              encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--discover", action="store_true", help="Audit mutable publisher export; not a release pin")
    mode.add_argument("--archive-sha256")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    acquire(args.output, args.archive_sha256)


if __name__ == "__main__":
    main()
