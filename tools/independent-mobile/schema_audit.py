"""Quarantined source schema inventory; never export filenames, rows or user identifiers."""
import argparse
from collections import Counter
import csv
import io
import json
from pathlib import Path, PurePosixPath
import re
from zipfile import ZipFile

from acquire import verified, members

MAX_SAMPLE = 128 * 1024
MAX_ROWS = 100
MAX_COLUMNS = 128
# Only recognized field names can appear in output; unknown names are counted.
FIELDS = {
    "participant", "participant_id", "participantid", "subject", "subject_id", "user_id",
    "trial", "trial_id", "trialid", "sentence_id", "sentenceid", "condition", "block", "session",
    "target", "target_sentence", "target_text", "targetsentence", "reference", "prompt",
    "presented", "presented_text", "sentence", "stimulus",
    "typed", "typed_text", "typed_sentence", "typedsentence", "transcribed", "transcribed_text",
    "entered_text", "input", "input_text", "text", "output", "output_text",
    "key", "key_code", "keycode", "keypress", "key_pressed", "event", "event_type",
    "time", "timestamp", "elapsed", "index", "character", "char", "x", "y",
}
TARGET = {"target", "target_sentence", "target_text", "targetsentence", "reference", "prompt",
          "presented", "presented_text", "sentence", "stimulus"}
INPUT = {"typed", "typed_text", "typed_sentence", "typedsentence", "transcribed", "transcribed_text",
         "entered_text", "input", "input_text", "text", "output", "output_text",
         "key", "key_code", "keycode", "keypress", "key_pressed", "event", "event_type"}
GROUP = {"participant", "participant_id", "participantid", "subject", "subject_id", "user_id",
         "trial", "trial_id", "trialid", "sentence_id", "sentenceid", "condition", "block", "session"}

def normalized(value):
    return re.sub(r"[^a-z0-9]+", "_", value.strip().lower()).strip("_")

def schema(sample, truncated):
    try:
        text = sample.decode("utf-8-sig")
    except UnicodeDecodeError:
        return {"status": "unsupported-encoding"}
    if truncated:
        text = text.rsplit("\n", 1)[0] if "\n" in text else ""
    if not text.strip():
        return {"status": "empty-sample"}
    try:
        dialect = csv.Sniffer().sniff(text[:8192], delimiters=",\t;")
        reader = csv.reader(io.StringIO(text), dialect, strict=True)
        first = next(reader)
        if not 1 < len(first) <= MAX_COLUMNS:
            return {"status": "unsupported-width"}
        names = [normalized(field) for field in first]
        recognized = set(names) & FIELDS
        # A data row may happen to contain a known word. Require multiple distinct
        # recognized fields before treating the first row as a potential header.
        header = len(recognized) >= 2 and len(set(names)) == len(names)
        widths = Counter()
        for _, row in zip(range(MAX_ROWS), reader):
            if len(row) > MAX_COLUMNS:
                return {"status": "unsupported-width"}
            widths[len(row)] += 1
    except (csv.Error, StopIteration):
        return {"status": "unrecognized-tabular-format"}
    if not header:
        return {"status": "no-recognized-header", "first_row_width": len(first),
                "sampled_row_widths": dict(sorted(widths.items()))}
    return {"status": "candidate-header", "delimiter": {"\t": "tab", ",": "comma", ";": "semicolon"}[dialect.delimiter],
            "columns": len(first), "recognized_fields": sorted(recognized),
            "unknown_columns": len(first) - len(recognized),
            "sampled_row_widths": dict(sorted(widths.items())),
            "target_field_present": bool(recognized & TARGET),
            "input_or_event_field_present": bool(recognized & INPUT),
            "group_field_present": bool(recognized & GROUP)}

def audit(data):
    profiles = Counter()
    with ZipFile(io.BytesIO(data)) as archive:
        files = members(archive)
        for member in files:
            suffix = PurePosixPath(member.filename).suffix.lower()
            if suffix not in {".csv", ".tsv", ".txt", ".log"}:
                profile = {"status": "uninspected-member"}
            else:
                with archive.open(member) as stream:
                    sample = stream.read(MAX_SAMPLE + 1)
                profile = schema(sample[:MAX_SAMPLE], len(sample) > MAX_SAMPLE)
            profiles[json.dumps(profile, sort_keys=True)] += 1
        return {"members": len(files), "expanded_bytes": sum(m.file_size for m in files),
                "profiles": [{"members": count, **json.loads(profile)}
                             for profile, count in sorted(profiles.items())]}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    registry = json.loads(Path("data/public-telemetry.json").read_text())
    source = next(s for s in registry["sources"] if s["id"] == "how-we-type-mobile-log")
    result = {"source": source["id"], "sha256": source["sha256"], "bytes": source["size"],
              "research_only": True, "quarantined": True, "schema_only": True,
              **audit(verified(source))}
    output = json.dumps(result, sort_keys=True, indent=2) + "\n"
    args.output.write_text(output, encoding="utf-8")
    print(output, end="")

if __name__ == "__main__":
    main()
