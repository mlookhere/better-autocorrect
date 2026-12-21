"""Source eligibility and public metadata only; never download participant data."""
import argparse
import json
from pathlib import Path
from urllib.error import URLError
from collections import Counter
from acquire import fetch

NODE = "https://api.osf.io/v2/nodes/5xwng/"
STORAGE = NODE + "files/osfstorage/"
MAX_METADATA = 1024 * 1024

def eligibility(registry):
    sources = {s["id"]: s for s in registry["sources"]}
    finnish, noisy = sources["how-we-type-mobile-log"], sources["noisy-typing-2023"]
    if finnish["language"] != "fi" or finnish["english_lexical_eligible"] is not False:
        raise ValueError("Finnish source must not qualify for English")
    if noisy["language"] != "en" or noisy["english_lexical_eligible"] is not False:
        raise ValueError("unreviewed source must not qualify")
    if noisy["metadata_url"] != NODE or noisy["storage_url"] != STORAGE:
        raise ValueError("unexpected metadata origin")
    return {"how-we-type-mobile-log": {"language": "fi", "english_eligible": False,
                "reason": "published Finnish prompts"},
            "noisy-typing-2023": {"language": "en", "english_eligible": False,
                "reason": "metadata, file pins and data terms require review"}}

def probe(get=fetch):
    report = {"project": "5xwng", "archive_downloaded": False, "eligible": False}
    try:
        node = json.loads(get(NODE, MAX_METADATA))["data"]
        if node["id"] != "5xwng" or node["type"] != "nodes" or node["attributes"]["public"] is not True:
            raise ValueError("unexpected OSF project identity")
        attributes = node["attributes"]
        # OSF license relationship is a public metadata identifier, not legal approval.
        relationship = node.get("relationships", {}).get("license", {})
        license_data = relationship.get("data")
        license_id = license_data.get("id") if isinstance(license_data, dict) else None
        # Never emit unconstrained strings from the response.
        report.update(project_identity_verified=True, license_relationship_present=bool(license_id))
        if not license_id and relationship.get("links"):
            report["license_relationship_link_present"] = True
        listing = json.loads(get(STORAGE, MAX_METADATA))
        entries = listing["data"]
        if not isinstance(entries, list) or len(entries) > 100:
            raise ValueError("unexpected storage listing")
        kinds = Counter()
        sizes = 0
        hashes = 0
        for entry in entries:
            attrs = entry["attributes"]
            kind = attrs.get("kind")
            if kind not in {"file", "folder"}:
                raise ValueError("unknown storage entry kind")
            kinds[kind] += 1
            if kind == "file":
                size = attrs.get("size")
                if isinstance(size, int) and not isinstance(size, bool) and size >= 0:
                    sizes += 1
                extra = attrs.get("extra") or {}
                if extra.get("hashes"):
                    hashes += 1
        report.update(status="metadata-observed-review-required", root_entries=len(entries),
                      entry_kinds=dict(sorted(kinds.items())), files_with_size=sizes,
                      files_with_hash_metadata=hashes,
                      additional_pages=bool(listing.get("links", {}).get("next")))
    except (URLError, TimeoutError):
        report.update(status="metadata-unavailable")
    except (ValueError, KeyError, TypeError, AttributeError):
        report.update(status="metadata-invalid-or-unexpected")
    return report

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    registry = json.loads(Path("data/public-telemetry.json").read_text())
    report = {"research_only": True, "eligibility": eligibility(registry), "noisy_typing_metadata": probe()}
    output = json.dumps(report, indent=2, sort_keys=True) + "\n"
    args.output.write_text(output, encoding="utf-8")
    print(output, end="")

if __name__ == "__main__":
    main()
