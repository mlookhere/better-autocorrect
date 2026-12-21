"""Validate documented target joins and conservative key replay; aggregate output only."""
import argparse
from collections import Counter
import csv
from decimal import Decimal, InvalidOperation
import io
import json
from pathlib import Path, PurePosixPath
import re
from zipfile import ZipFile

from acquire import verified, members

MAX_ROWS = 200_000
MAX_TRIAL_EVENTS = 2048
MAX_TARGETS = 1000
ID = re.compile(r"[0-9]{1,9}\Z")
TEXT = re.compile(r"[a-z]+(?: [a-z]+)*\Z")

def table(archive, member, required):
    with archive.open(member) as stream:
        reader = csv.DictReader(io.TextIOWrapper(stream, encoding="utf-8-sig", newline=""), strict=True)
        names = reader.fieldnames or []
        if len(names) != len(set(names)) or not required.issubset(names):
            raise ValueError("documented CSV fields missing or ambiguous")
        for row in reader:
            if None in row or any(value is None for value in row.values()):
                raise ValueError("malformed CSV row")
            yield row

def identifier(value):
    if not ID.fullmatch(value):
        raise ValueError("invalid numeric grouping key")
    return int(value)

def time_value(value):
    try:
        result = Decimal(value)
    except InvalidOperation:
        raise ValueError("invalid trial time") from None
    if not result.is_finite():
        raise ValueError("invalid trial time")
    return result

def event_kind(event):
    if len(event) == 1 and "a" <= event <= "z":
        return "letter"
    if event == " ":
        return "space"
    if event == "B":
        return "backspace"
    return "unsupported"

def replay(events):
    if not events or len(events) > MAX_TRIAL_EVENTS:
        return None, "invalid_event_count"
    buffer = []
    previous = None
    for timestamp, event in events:
        if timestamp < 0 or (previous is not None and timestamp <= previous):
            return None, "nonincreasing_or_negative_time"
        previous = timestamp
        kind = event_kind(event)
        if kind == "unsupported":
            return None, "unsupported_event"
        if kind == "backspace":
            if not buffer:
                return None, "empty_backspace"
            buffer.pop()
        else:
            buffer.append(event)
    return "".join(buffer), None

def audit(data):
    with ZipFile(io.BytesIO(data)) as archive:
        files = members(archive)
        targets = [m for m in files if PurePosixPath(m.filename).name == "Sentences.csv"]
        logs = [m for m in files if PurePosixPath(m.filename).parent.name == "Typing_log"
                and PurePosixPath(m.filename).suffix == ".csv"]
        if len(targets) != 1 or not logs:
            raise ValueError("documented target table or logs missing")
        reference = {}
        for row in table(archive, targets[0], {"sentence_n", "sentence"}):
            key = identifier(row["sentence_n"])
            if key in reference or len(reference) >= MAX_TARGETS or not row["sentence"] or len(row["sentence"]) > 1024:
                raise ValueError("invalid or duplicate target")
            reference[key] = row["sentence"]
        if not reference:
            raise ValueError("empty target table")
        groups = {}
        counts = Counter()
        kinds = Counter()
        people = set()
        for member in logs:
            local = {}
            for row in table(archive, member, {"id", "block", "sentence_n", "trialtime", "event"}):
                counts["event_rows"] += 1
                if counts["event_rows"] > MAX_ROWS:
                    raise ValueError("event row bound exceeded")
                key = tuple(identifier(row[name]) for name in ("id", "block", "sentence_n"))
                people.add(key[0])
                kind = event_kind(row["event"])
                kinds[kind] += 1
                if key[2] not in reference:
                    counts["unmatched_event_rows"] += 1
                events = local.setdefault(key, [])
                if len(events) >= MAX_TRIAL_EVENTS:
                    raise ValueError("trial event bound exceeded")
                events.append((time_value(row["trialtime"]), row["event"]))
            for key, events in local.items():
                if key in groups:
                    raise ValueError("trial split across log members")
                groups[key] = events
        if not groups:
            raise ValueError("no trial groups")
        rejected = Counter()
        for key, events in groups.items():
            target = reference.get(key[2])
            if target is None:
                rejected["missing_target"] += 1
                continue
            counts["joined_trials"] += 1
            output, reason = replay(events)
            if reason:
                rejected[reason] += 1
                continue
            if not TEXT.fullmatch(target) or not TEXT.fullmatch(output):
                rejected["unsupported_text_shape"] += 1
                continue
            counts["replayable_trials"] += 1
            if output == target:
                counts["exact_replay_matches"] += 1
            if len(output.split()) == len(target.split()):
                counts["equal_word_count_trials"] += 1
        if counts["replayable_trials"] + sum(rejected.values()) != len(groups):
            raise ValueError("trial accounting mismatch")
        return {
            "target_rows": len(reference), "log_members": len(logs),
            "participant_count": len(people), "trial_groups": len(groups),
            "counts": {name: counts[name] for name in ("event_rows", "unmatched_event_rows",
                "joined_trials", "replayable_trials", "exact_replay_matches", "equal_word_count_trials")},
            "event_categories": dict(sorted(kinds.items())),
            "rejected_trials": dict(sorted(rejected.items())),
        }

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    registry = json.loads(Path("data/public-telemetry.json").read_text())
    source = next(s for s in registry["sources"] if s["id"] == "how-we-type-mobile-log")
    # Source is still quarantined: no event or reconstructed text is written.
    result = {"source": source["id"], "sha256": source["sha256"], "research_only": True,
              "quarantined": True, "semantics_only": True, **audit(verified(source))}
    output = json.dumps(result, sort_keys=True, indent=2) + "\n"
    args.output.write_text(output, encoding="utf-8")
    print(output, end="")

if __name__ == "__main__":
    main()
