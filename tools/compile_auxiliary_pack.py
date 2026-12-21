"""Compile separate research-only frequency, dialect and pronunciation assets."""
from collections import Counter
import json
import re
from compile_language_pack import digest

FORMATS = {"frequency": "word", "context": "bigram", "spelling": "word", "phonetics": "pronunciation"}
PHONE = re.compile(r"[A-Z]+[012]?\Z")

def text_field(value):
    if not isinstance(value, str) or not value or len(value) > 256 or any(ord(c) < 32 or ord(c) == 127 for c in value):
        raise ValueError("invalid text field")
    return value

def compile_auxiliary(raw, source):
    role = source["role"]
    kind = FORMATS[role]
    entries, counts = set(), Counter()
    for line in raw.splitlines():
        if not line.strip():
            continue
        row = json.loads(line)
        if row.get("kind") != kind:
            raise ValueError("unexpected record kind")
        key = text_field(row["key"])
        surface = text_field(row["surface"])
        if role in {"frequency", "context"}:
            count = row["count"]
            if type(count) is not int or not 0 <= count <= 2**64 - 1:
                raise ValueError("invalid occurrence count")
            if role == "context" and len(surface.split()) != 2:
                raise ValueError("invalid bigram")
            entry = (key, surface, count)
        elif role == "spelling":
            # Keep case and dialect; validity is not correction authorization.
            if type(row.get("valid_surface")) is not bool:
                raise ValueError("invalid spelling record")
            entry = (key, surface, row["valid_surface"])
        else:
            phones = row["phones"]
            if not isinstance(phones, list) or not phones or len(phones) > 128 or not all(isinstance(p, str) and PHONE.fullmatch(p) for p in phones):
                raise ValueError("invalid pronunciation")
            entry = (key, surface, text_field(row["variant"]), " ".join(phones))
        counts["records"] += 1
        entries.add(entry)
    if not entries:
        raise ValueError("empty auxiliary pack")
    # JSON arrays preserve spaces, Unicode, case and score types without TSV escaping.
    header = {"schema":1,"research_only":True,"role":role,"source":source["id"],"locale":source.get("locale")}
    output = ("\n".join([json.dumps(header, sort_keys=True, separators=(",",":"))] +
        [json.dumps(e, ensure_ascii=False, separators=(",",":")) for e in sorted(entries)]) + "\n").encode()
    if len(output) > 64 * 1024 * 1024:
        raise ValueError("auxiliary pack too large")
    return output, {"entries":len(entries),"records":counts["records"],"bytes":len(output),
                    "sha256":digest(output),"role":role,"research_only":True}
