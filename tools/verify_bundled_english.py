"""Require exact packaged English resource paths and pinned repository blob identities."""
import argparse
import hashlib
from pathlib import Path

ASSETS = {
    "fiction/unigrams.tsv": "dc3122dfa8be4ba94e375a5fca425f013257914c",
    "fiction/bigrams.tsv": "286570fd9f4724481e59a5b63abb04caead97aef",
    "fiction/NOTICE.md": "a67b4cadf7d4496d26aa59060442a9256fcd2f85",
    "fiction/manifest.json": "0e3303b21a669cf261f34ba26903f0c5fb840916",
    "validity/candidates.txt": "289ef4a46a586b5c9b377f6a91761c91019eb5f5",
    "validity/protected-dialects.txt": "a30ff71aa99685e6fb5a0615b8e7c3842c74c5c5",
    "validity/Copyright": "efca59787cec3cae06819a52eb8397a5ee81c8ac",
    "validity/NOTICE.md": "538b01e8bffa51fd6819c19eb0cb304004d3ee71",
    "validity/manifest.json": "dd92d97fd53872e09514665457813ffb2d48bedf",
    "validity/protected-dialects.json": "63bd58ccf5299e85b493387f11a2f1bb4735917e",
}


def verify(root: Path) -> int:
    if not root.is_dir() or root.is_symlink():
        raise ValueError("missing or linked resource directory")
    entries = list(root.rglob("*"))
    if any(path.is_symlink() for path in entries):
        raise ValueError("linked resource")
    actual = {path.relative_to(root).as_posix() for path in entries if path.is_file()}
    if actual != ASSETS.keys():
        raise ValueError(f"resource inventory mismatch: missing={sorted(ASSETS.keys() - actual)}, extra={sorted(actual - ASSETS.keys())}")
    total = 0
    for name, pin in ASSETS.items():
        path = root / name
        if path.stat().st_size > 8 * 1024 * 1024:
            raise ValueError(f"oversized resource: {name}")
        data = path.read_bytes()
        digest = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
        if digest != pin:
            raise ValueError(f"resource digest mismatch: {name}")
        total += len(data)
    return total


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    args = parser.parse_args()
    print(f"Verified {len(ASSETS)} English resources, {verify(args.root)} bytes")
