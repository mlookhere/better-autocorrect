"""Build transient holdout inputs from pinned ETS annotation-only data."""
import csv
import json
from pathlib import Path
import sys
from analyze import WORD, align, partition
source,out=map(Path,sys.argv[1:])
rows=[]
with source.open(encoding="utf-8-sig",newline="") as stream:
    for r in csv.DictReader(stream,delimiter="\t"):
        typed,intended=r["Misspelling"],r["Correction"]
        if r["Type"]=="M" and partition(r["Filename"])=="holdout" and WORD.fullmatch(typed) and WORD.fullmatch(intended) and typed!=intended:
            rows.append({"typed":typed,"intended":intended,"distance":align(intended,typed)[0]})
if len(rows)!=1549:
    raise ValueError("unexpected holdout count")
out.write_text(json.dumps(rows))
print(json.dumps({"holdout_cases":len(rows),"research_only":True}))
