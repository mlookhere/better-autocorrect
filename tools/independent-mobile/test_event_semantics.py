import io
import json
import unittest
from decimal import Decimal
from zipfile import ZipFile
from event_semantics import audit, replay, event_kind

def archive(targets, rows, extra=None):
    buffer = io.BytesIO()
    with ZipFile(buffer, "w") as z:
        z.writestr("study/Sentences.csv", "sentence_n,sentence\n" + targets)
        z.writestr("study/Typing_log/private.csv", "id,block,sentence_n,trialtime,event\n" + rows)
        if extra is not None:
            z.writestr("study/Typing_log/private2.csv", "id,block,sentence_n,trialtime,event\n" + extra)
    return buffer.getvalue()

class SemanticTests(unittest.TestCase):
    def test_replay_backspace_and_space(self):
        self.assertEqual(replay([(Decimal(i), event) for i,event in enumerate("caBt dog")]), ("ct dog", None))
        self.assertEqual(event_kind("B"), "backspace")
        self.assertEqual(event_kind(" "), "space")
        self.assertEqual(event_kind("A"), "unsupported")

    def test_replay_rejects_ambiguous_events(self):
        for events, reason in [([(0,"B")], "empty_backspace"), ([(0,"a"),(0,"b")], "nonincreasing_or_negative_time"),
                               ([(-1,"a")], "nonincreasing_or_negative_time"), ([(0,"ENTER")], "unsupported_event")]:
            self.assertEqual(replay(events), (None, reason))

    def test_join_counts_and_aggregate_only(self):
        result = audit(archive("1,cat\n2,dog\n", "99,1,1,0,c\n99,1,1,1,a\n99,1,1,2,t\n99,1,2,0,x\n98,1,3,0,z\n"))
        self.assertEqual(result["participant_count"], 2)
        self.assertEqual(result["trial_groups"], 3)
        self.assertEqual(result["counts"], {"event_rows":5,"unmatched_event_rows":1,"joined_trials":2,
            "replayable_trials":2,"exact_replay_matches":1,"equal_word_count_trials":2})
        self.assertEqual(result["rejected_trials"], {"missing_target":1})
        def strings(value):
            if isinstance(value, dict):
                for key, item in value.items():
                    yield key
                    yield from strings(item)
            elif isinstance(value, (list, tuple)):
                for item in value:
                    yield from strings(item)
            elif isinstance(value, (str, int)):
                yield str(value)
        exported = set(strings(result))
        for forbidden in ("99", "98", "cat", "dog", "private", "private.csv", "study/Typing_log/private.csv"):
            self.assertNotIn(forbidden, exported)
        self.assertNotIn("private", json.dumps(result))

    def test_duplicate_targets_and_split_trials_rejected(self):
        with self.assertRaises(ValueError):
            audit(archive("1,cat\n1,dog\n","99,1,1,0,c\n"))
        with self.assertRaises(ValueError):
            audit(archive("1,cat\n","99,1,1,0,c\n","99,1,1,1,a\n"))
