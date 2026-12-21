"""Bounded public OSF component metadata discovery. No file contents are accessed."""
import argparse
from collections import Counter, deque
import json
from pathlib import Path
import re
from urllib.error import URLError

from acquire import fetch

ROOT = "5xwng"
API = "https://api.osf.io/v2/nodes/"
MAX_METADATA = 1024 * 1024
MAX_NODES = 8
MAX_DEPTH = 2
MAX_ENTRIES = 100
GUID = re.compile(r"[a-z0-9]{5,12}\Z")
LICENSE_ID = re.compile(r"[a-f0-9]{24}\Z")
PROVIDERS = {"osfstorage", "github", "dropbox", "googledrive", "box", "s3", "onedrive", "dataverse", "figshare"}
ARCHIVE_EXTENSIONS = (".zip", ".tar", ".tar.gz", ".tgz", ".7z")

def public_node(node):
    if (node["type"] != "nodes" or not GUID.fullmatch(node["id"])
            or node["attributes"]["public"] is not True):
        raise ValueError("unexpected public node")
    return node["id"]

def inventory(get=fetch):
    result = {"project": ROOT, "eligible": False, "archive_downloaded": False,
              "nodes": [], "truncated": False}
    queue = deque([(ROOT, 0)])
    seen = {ROOT}
    def request(url):
        return json.loads(get(url, MAX_METADATA))
    def listing(url):
        response = request(url)
        rows = response["data"]
        if not isinstance(rows, list) or len(rows) > MAX_ENTRIES:
            raise ValueError("unexpected list")
        if response.get("links", {}).get("next"):
            result["truncated"] = True
        return rows
    try:
        while queue:
            guid, depth = queue.popleft()
            url = API + guid + "/"
            node = request(url)["data"]
            if public_node(node) != guid:
                raise ValueError("node identity mismatch")
            license_data = node.get("relationships", {}).get("license", {}).get("data")
            license_id = license_data.get("id") if isinstance(license_data, dict) else None
            # Only validated public license resource identifiers, not arbitrary strings.
            entry = {"public_node": guid, "depth": depth,
                     "license_relationship_present": bool(license_id)}
            if isinstance(license_id, str) and LICENSE_ID.fullmatch(license_id):
                entry["public_license_id"] = license_id
            providers = Counter()
            for row in listing(url + "files/"):
                name = row["attributes"].get("name")
                providers[name if isinstance(name, str) and name in PROVIDERS else "other"] += 1
            entry["providers"] = dict(sorted(providers.items()))
            kinds = Counter()
            sizes = hashes = archives = archive_sizes = archive_hashes = 0
            for row in listing(url + "files/osfstorage/"):
                attrs = row["attributes"]
                kind = attrs.get("kind")
                if kind not in {"file", "folder"}:
                    raise ValueError("unknown storage entry kind")
                kinds[kind] += 1
                if kind != "file":
                    continue
                size = attrs.get("size")
                sized = isinstance(size, int) and not isinstance(size, bool) and size >= 0
                hashed = bool((attrs.get("extra") or {}).get("hashes"))
                sizes += sized
                hashes += hashed
                name = attrs.get("name")
                if isinstance(name, str) and name.lower().endswith(ARCHIVE_EXTENSIONS):
                    archives += 1
                    archive_sizes += sized
                    archive_hashes += hashed
            children = listing(url + "children/")
            for child in children:
                child_id = public_node(child)
                if child_id in seen:
                    continue
                if depth >= MAX_DEPTH or len(seen) >= MAX_NODES:
                    result["truncated"] = True
                    continue
                seen.add(child_id)
                queue.append((child_id, depth + 1))
            entry.update(child_entries=len(children), native_entries=dict(sorted(kinds.items())),
                         files_with_size=sizes, files_with_hash_metadata=hashes,
                         archive_candidates=archives, archives_with_size=archive_sizes,
                         archives_with_hash_metadata=archive_hashes)
            # Native folders and external providers are not recursively followed here.
            if kinds["folder"] or any(name != "osfstorage" for name in providers):
                result["truncated"] = True
            result["nodes"].append(entry)
        result["status"] = "metadata-partial-review-required" if result["truncated"] else "metadata-observed-review-required"
    except (URLError, TimeoutError):
        result["status"] = "metadata-unavailable"
    except (ValueError, KeyError, TypeError, AttributeError):
        result["status"] = "metadata-invalid-or-unexpected"
    return result

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = json.dumps(inventory(), indent=2, sort_keys=True) + "\n"
    args.output.write_text(output, encoding="utf-8")
    print(output, end="")

if __name__ == "__main__":
    main()
