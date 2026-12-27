"""Compare aggregate retrieval reports on the same training sample."""
import json
from pathlib import Path


BUCKETS = {"clean", "guardedError", "targetAbsent", "outsideOSA", "withinOSA"}
COMPLETE = {"completeBoth", "completeTwoOnly"}
INCOMPLETE = {"incompleteBothObserved", "incompleteOneOnlyObserved",
              "incompleteTwoOnlyObserved", "incompleteNoHitObserved"}
CATEGORIES = {"identity", "substitution", "transposition", "extra", "missing", "complex"}


def count(value):
    if type(value) is not int or value < 0:
        raise ValueError("invalid nonnegative integer count")
    return value


def partition(accounting):
    b, o = accounting["buckets"], accounting["outcomes"]
    if set(b) != BUCKETS or set(o) != COMPLETE | INCOMPLETE:
        raise ValueError("unexpected partition keys")
    cases, complete, incomplete = (count(accounting[key]) for key in
                                  ("cases", "completeSearches", "incompleteSearches"))
    for value in (*b.values(), *o.values()):
        count(value)
    searched = cases - b["clean"] - b["guardedError"]
    if (sum(b.values()) != cases or sum(o.values()) != b["withinOSA"]
            or complete + incomplete != searched
            or sum(o[key] for key in COMPLETE) > complete
            or sum(o[key] for key in INCOMPLETE) > incomplete):
        raise ValueError("retrieval partition mismatch")
    return (cases, complete, incomplete, *(b[key] for key in sorted(BUCKETS)),
            *(o[key] for key in sorted(COMPLETE | INCOMPLETE)))


def summarize(acquisition, reports):
    eligible = count(acquisition["train_single_token_eligible"])
    selected = count(acquisition["train_single_token_sample_cases"])
    if not 0 < selected == min(eligible, 4096) or count(acquisition["train_single_token_sample_limit"]) != 4096:
        raise ValueError("training sample count mismatch")
    if set(reports) != {"aosp-en", "aosp-en-us"}:
        raise ValueError("expected both English packs")
    composition = None
    packs = {}
    for name, report in reports.items():
        a = report["accounting"]
        b, o = a["buckets"], a["outcomes"]
        overall = partition(a)
        groups = report["categories"]
        if not groups or set(groups) - CATEGORIES:
            raise ValueError("unexpected category keys")
        vectors = []
        for key, group in groups.items():
            vectors.append(partition(group))
            if group["cases"] == 0 or group["buckets"]["clean"] != (group["cases"] if key == "identity" else 0):
                raise ValueError("invalid category partition")
        if tuple(map(sum, zip(*vectors))) != overall:
            raise ValueError("category partitions do not reconcile")
        categories = {key: value["cases"] for key, value in groups.items()}
        if (a["cases"] != selected or sum(categories.values()) != selected
                or b["clean"] != categories.get("identity", 0)):
            raise ValueError("retrieval report count mismatch")
        if composition is not None and composition != categories:
            raise ValueError("sample category composition mismatch")
        composition = categories
        errors = selected - b["clean"]
        searched = errors - b["guardedError"]
        one = o["completeBoth"] + o["incompleteBothObserved"] + o["incompleteOneOnlyObserved"]
        two = (o["completeBoth"] + o["completeTwoOnly"]
               + o["incompleteBothObserved"] + o["incompleteTwoOnlyObserved"])
        unknown = o["incompleteOneOnlyObserved"] + o["incompleteNoHitObserved"]
        packs[name] = {
            "errorEvents": errors, "searchedErrors": searched,
            "oneEditHits": one, "twoEditObservedHits": two,
            "twoEditUnobservedWithinRadius": unknown,
            "twoEditRadiusUpperHits": two + unknown,
            "observedAdditionalHits": o["completeTwoOnly"] + o["incompleteTwoOnlyObserved"],
            "observedLostOneEditHits": o["incompleteOneOnlyObserved"],
            "completeSearches": a["completeSearches"], "incompleteSearches": a["incompleteSearches"],
        }
    return {"researchOnly": True, "sampleCases": selected, "eligibleTrainEvents": eligible,
            "sampleCategories": composition, "packs": packs}


if __name__ == "__main__":
    acquisition = json.loads(Path("ite-report.json").read_text())
    reports = {name: json.loads(Path(f"{name}-ite-retrieval-report.json").read_text())
               for name in ("aosp-en", "aosp-en-us")}
    print(json.dumps(summarize(acquisition, reports), indent=2, sort_keys=True))
