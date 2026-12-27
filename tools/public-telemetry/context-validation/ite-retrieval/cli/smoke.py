"""Synthetic end-to-end smoke for the compiled research CLI; no acquired data."""
from itertools import product
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "report"))
from summarize import summarize


def jsonl(path, rows):
    path.write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf-8")
    return path


def main():
    cli = Path(sys.argv[1]).resolve()
    with TemporaryDirectory() as directory:
        root = Path(directory)
        lex = root / "lex.tsv"
        lex.write_text("# better-autocorrect-lexicon-v1 research-only\na\t1\ncat\t2\ndog\t3\nhello\t4\nthe\t5\n", encoding="utf-8")
        prior = jsonl(root / "prior.jsonl", [
            {"schema": 1, "research_only": True, "role": "frequency", "source": "symspell-unigram"},
            ["cat", "cat", 100], ["the", "the", 200],
        ])
        protection = [
            jsonl(root / f"{locale}.jsonl", [
                {"schema": 1, "research_only": True, "role": "spelling",
                 "source": f"scowl-{locale}", "locale": locale},
                ["name", "name", True],
            ])
            for locale in ("en_US", "en_GB-ise", "en_CA", "en_AU")
        ]
        domain = root / "domain.txt"
        domain.write_text("alias\n", encoding="utf-8")
        pairs = [("cat", "cat"), ("cat", "dog"), ("name", "cat"), ("alias", "cat"),
                 ("xxx", "qxx"), ("zzz", "dog"), ("teh", "the"), ("cte", "cat")]
        rows = [{"typed": typed, "intended": intended} for typed, intended in pairs]
        sample = jsonl(root / "sample.jsonl", rows)
        command = [cli, sample, lex, prior, *protection, domain]

        def run():
            return subprocess.run(command, capture_output=True, text=True, timeout=30)

        result = run()
        if result.returncode or result.stderr:
            raise ValueError("valid synthetic retrieval fixture failed")
        report = json.loads(result.stdout)
        accounting = report["accounting"]
        assert accounting["cases"] == 8
        assert accounting["buckets"] == {
            "clean": 1, "guardedError": 3, "targetAbsent": 1,
            "outsideOSA": 1, "withinOSA": 2,
        }
        assert accounting["outcomes"]["completeBoth"] == 1
        assert accounting["outcomes"]["completeTwoOnly"] == 1
        assert accounting["completeSearches"] == 4
        assert accounting["incompleteSearches"] == 0
        assert report["categories"]["identity"]["cases"] == 1
        assert report["categories"]["transposition"]["outcomes"]["completeBoth"] == 1
        assert sum(group["cases"] for group in report["categories"].values()) == 8
        assert report["oneEditMicroseconds"]["count"] == 4
        assert report["twoEditMicroseconds"]["count"] == 4

        # Exercise the actual Swift report schema with a different lexicon on
        # exactly the same events; the removed target must not change taxonomy.
        lex.write_text(lex.read_text(encoding="utf-8").replace("the\t5\n", ""), encoding="utf-8")
        result = run()
        assert result.returncode == 0 and not result.stderr
        second = json.loads(result.stdout)
        acquisition = {"train_single_token_eligible": len(rows),
                       "train_single_token_sample_cases": len(rows),
                       "train_single_token_sample_limit": 4096}
        summary = summarize(acquisition, {"aosp-en": report, "aosp-en-us": second})
        assert summary["sampleCases"] == 8
        for name, hits in (("aosp-en", (1, 2)), ("aosp-en-us", (0, 1))):
            pack = summary["packs"][name]
            assert pack["errorEvents"] == 7 and pack["searchedErrors"] == 4
            assert (pack["oneEditHits"], pack["twoEditObservedHits"]) == hits
            assert pack["observedAdditionalHits"] == 1
            assert pack["observedLostOneEditHits"] == 0
            assert pack["twoEditRadiusUpperHits"] == hits[1]
            assert pack["completeSearches"] == 4 and pack["incompleteSearches"] == 0

        def reject():
            result = run()
            assert result.returncode != 0 and not result.stdout
            assert result.stderr == "ITE retrieval study failed validation\n"

        # Reject empty, malformed, out-of-contract and over-cap inputs without
        # emitting the offending record or a partial aggregate.
        for bad in ([], [{"typed": "SECRET", "intended": "cat"}],
                    [{"typed": "cat"}], [rows[0]] * 4097):
            jsonl(sample, bad)
            reject()
        sample.write_text('not JSON: SECRET\n', encoding="utf-8")
        reject()
        jsonl(sample, rows)
        lex.write_text("invalid header\n", encoding="utf-8")
        reject()
        # A dense synthetic vocabulary exhausts the real match budget. Compare
        # with a sparse vocabulary on identical events: unknown is not a miss.
        dense_rows = [{"typed": typed, "intended": intended} for typed, intended in (
            ("azaa", "aaaa"), ("azaa", "avaa"), ("azaa", "vaaa"),
            ("azaa", "zzaa"), ("azaa", "vvvv"), ("zzzz", "aaaa"),
            ("aaaa", "aaaa"), ("aaaa", "vvvv"), ("name", "aaaa"),
        )]
        jsonl(sample, dense_rows)
        alphabet = "abcdefghijklmnopqrstuv"
        words = sorted("".join(chars) for length in (3, 4) for chars in product(alphabet, repeat=length))
        lex.write_text("# better-autocorrect-lexicon-v1 research-only\n" +
                       "".join(f"{word}\t1\n" for word in words), encoding="utf-8")
        result = run()
        assert result.returncode == 0 and not result.stderr
        dense = json.loads(result.stdout)
        assert dense["twoEditCandidates"]["p95"] == 1024
        lex.write_text("# better-autocorrect-lexicon-v1 research-only\naaaa\t1\navaa\t1\nvaaa\t1\nvvvv\t1\n", encoding="utf-8")
        result = run()
        assert result.returncode == 0 and not result.stderr
        sparse = json.loads(result.stdout)
        acquisition = {"train_single_token_eligible": len(dense_rows),
                       "train_single_token_sample_cases": len(dense_rows),
                       "train_single_token_sample_limit": 4096}
        packs = summarize(acquisition, {"aosp-en": dense, "aosp-en-us": sparse})["packs"]
        for pack in packs.values():
            assert pack["errorEvents"] == 8 and pack["searchedErrors"] == 6
            assert pack["oneEditHits"] == 2 and pack["twoEditRadiusUpperHits"] == 3
        assert packs["aosp-en"]["incompleteSearches"] == 5
        assert packs["aosp-en"]["twoEditObservedHits"] == 2
        assert packs["aosp-en"]["twoEditUnobservedWithinRadius"] == 1
        assert packs["aosp-en-us"]["incompleteSearches"] == 0
        assert packs["aosp-en-us"]["twoEditObservedHits"] == 3
        assert packs["aosp-en-us"]["twoEditUnobservedWithinRadius"] == 0
    print("ITE retrieval CLI smoke passed: 4 paired reports, 8/9 events each, 6 rejected fixtures")


if __name__ == "__main__":
    main()
