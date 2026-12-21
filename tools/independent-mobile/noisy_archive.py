"""Verify a specific third-party archive lead in quarantine; no record parsing."""
import argparse
import hashlib
import io
import json
from pathlib import Path
from urllib.error import URLError
from zipfile import ZipFile

from acquire import fetch, members

NODE = "https://api.osf.io/v2/nodes/5xwng/"
LICENSE_ID = "563c1cf88c5e4a3877f9e96a"
LICENSE = "https://api.osf.io/v2/licenses/" + LICENSE_ID + "/"
DOWNLOAD = "https://osf.io/download/sdb23/"
OBSERVED_SHA256 = "286468f58cc2d91acda2955035db15ec06eb309ae40dce1af16ebdb24e7fa821"
MAX_METADATA = 1024 * 1024
MAX_ARCHIVE = 128 * 1024 * 1024
MAX_MEMBER = 480 * 1024 * 1024
MAX_EXPANDED = 512 * 1024 * 1024
EXPECTED = {
    "noisy_typing/json/noisy_typing.json",
    "noisy_typing/json/keyboards.json",
    "noisy_typing/json/readme.txt",
}

def verify_license(get):
    node = json.loads(get(NODE, MAX_METADATA))["data"]
    if node["id"] != "5xwng" or node["type"] != "nodes" or node["attributes"]["public"] is not True:
        raise ValueError("unexpected project identity")
    relation = node["relationships"]["license"]["data"]
    if relation["id"] != LICENSE_ID:
        raise ValueError("unexpected project license")
    record = json.loads(get(LICENSE, MAX_METADATA))["data"]
    if record["id"] != LICENSE_ID or record["type"] != "licenses":
        raise ValueError("unexpected license identity")
    url = record["attributes"]["url"].rstrip("/")
    if url not in {"https://creativecommons.org/licenses/by/4.0",
                   "https://creativecommons.org/licenses/by/4.0/legalcode"}:
        raise ValueError("unexpected license terms")

def inventory(raw):
    if not 0 < len(raw) <= MAX_ARCHIVE or hashlib.sha256(raw).hexdigest() != OBSERVED_SHA256:
        raise ValueError("archive does not match observed third-party checksum or bounds")
    with ZipFile(io.BytesIO(raw)) as archive:
        entries = members(archive, max_member=MAX_MEMBER, max_total=MAX_EXPANDED)
        by_name = {member.filename: member for member in entries}
        if not EXPECTED.issubset(by_name) or any(by_name[name].file_size <= 0 for name in EXPECTED):
            raise ValueError("expected archive members missing or empty")
        return {"bytes": len(raw), "sha256": OBSERVED_SHA256, "members": len(entries),
                "expanded_bytes": sum(member.file_size for member in entries),
                "expected_members_present": True,
                "record_json_bytes": by_name["noisy_typing/json/noisy_typing.json"].file_size,
                "keyboard_json_bytes": by_name["noisy_typing/json/keyboards.json"].file_size,
                "documentation_bytes": by_name["noisy_typing/json/readme.txt"].file_size}

def probe(get=fetch):
    result = {"project": "5xwng", "file_guid_lead": "sdb23", "eligible": False,
              "quarantined": True, "research_only": True, "archive_downloaded": False,
              "checksum_provenance": "third-party-observation", "publisher_checksum_verified": False}
    try:
        verify_license(get)
    except (URLError, TimeoutError):
        return {**result, "status": "license-metadata-unavailable"}
    except (KeyError, TypeError, AttributeError, ValueError):
        return {**result, "status": "license-metadata-unverified"}
    result["project_license"] = "CC-BY-4.0"
    try:
        raw = get(DOWNLOAD, MAX_ARCHIVE)
    except (URLError, TimeoutError):
        return {**result, "status": "archive-unavailable"}
    # Wrong bytes, unexpected archive structure and oversize data fail CI.
    return {**result, **inventory(raw), "archive_downloaded": True,
            "status": "observed-archive-verified-review-required"}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = json.dumps(probe(), indent=2, sort_keys=True) + "\n"
    args.output.write_text(output, encoding="utf-8")
    print(output, end="")

if __name__ == "__main__":
    main()
