"""Check numerical parity with the independently implemented human-word reference."""
import json
import math
from pathlib import Path
import sys
from evaluate import empirical_penalties

source = json.loads(Path(sys.argv[1]).read_text())
swift = json.loads(Path(sys.argv[2]).read_text())
expected = empirical_penalties(source["train_nearest_confusion"])
if set(swift["penalties"]) != set(expected):
    raise ValueError("missing intended keys")
errors = []
for intended,row in expected.items():
    actual = swift["penalties"][intended]
    if set(actual) != set(row):
        raise ValueError("missing observed keys")
    for observed,value in row.items():
        diff = abs(actual[observed] - value)
        if not math.isfinite(diff) or diff > 1e-10:
            raise ValueError("numerical mismatch")
        errors.append(diff)
assert swift["smoke"]["identity"] == 0
assert 0 < swift["smoke"]["transpose"] <= 1.4
assert 0 < swift["smoke"]["two_missing"] <= 4
print(json.dumps({"schema":1,"substitution_pairs":len(errors),"maximum_absolute_difference":max(errors),
                  "multi_edit_smoke":swift["smoke"],"research_only":True},indent=2))
