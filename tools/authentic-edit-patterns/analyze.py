"""Research-only edit event statistics from pinned ETS spelling annotations."""
import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path
import re
from urllib.request import urlopen

REVISION="252ee893b75dbf6186facf9ffda5fc4bc5dc9eca"
BASE=f"https://raw.githubusercontent.com/EducationalTestingService/TOEFL-Spell/{REVISION}/"
PINS={"Annotations.tsv":("6cbf249a1a46e82d50635a5086de880b6cd3b732",227761),
      "LICENSE.md":("6201d7ce65eeaa3c455679603321cc4fe7bfcd03",261)}
WORD=re.compile(r"[a-z]{1,32}\Z")
FIELDS=["Filename","OffsetSpan","Misspelling","Type","Correction"]

def acquire(path):
    path.mkdir(parents=True,exist_ok=False)
    for name,(pin,size) in PINS.items():
        with urlopen(BASE+name,timeout=60) as stream:
            data=stream.read(size+1)
        if len(data)!=size or hashlib.sha1(f"blob {len(data)}\0".encode()+data).hexdigest()!=pin:
            raise ValueError("source integrity mismatch")
        (path/name).write_bytes(data)

def align(intended,typed):
    """Minimum OSA edits. Keep up to two distinct sorted event multisets.
    Repeated positions with identical events collapse; genuinely ambiguous event
    multisets are excluded rather than assigning arbitrary error labels.
    """
    if not WORD.fullmatch(intended) or not WORD.fullmatch(typed):
        raise ValueError("unsupported word")
    # Every cell contains cost and at most two distinct optimal event multisets.
    rows=[]
    for i in range(len(intended)+1):
        row=[]
        for j in range(len(typed)+1):
            if i==j==0:
                row.append((0,{()}))
                continue
            options=[]
            def add(cell,event=None):
                cost,sets=cell
                options.append((cost+int(event is not None),
                    {tuple(sorted(s+(event,))) if event is not None else s for s in sets}))
            if i: add(rows[i-1][j],("delete",intended[i-1],""))
            if j: add(row[j-1],("insert","",typed[j-1]))
            if i and j:
                x,y=intended[i-1],typed[j-1]
                add(rows[i-1][j-1],None if x==y else ("substitute",x,y))
            if i>1 and j>1 and intended[i-2:i]==typed[j-2:j][::-1] and intended[i-2]!=intended[i-1]:
                add(rows[i-2][j-2],("transpose",intended[i-2:i],typed[j-2:j]))
            best=min(x[0] for x in options)
            signatures=set().union(*(s for c,s in options if c==best))
            row.append((best,set(sorted(signatures)[:2])))
        rows.append(row)
    cost,signatures=rows[-1][-1]
    return cost,next(iter(signatures)) if len(signatures)==1 else None

def partition(essay):
    return "train" if hashlib.sha256(("toefl-edit-v1:"+essay).encode()).digest()[0]<192 else "holdout"

def analyze(rows):
    audit=Counter()
    groups={"train":set(),"holdout":set()}
    counts={"train":Counter(),"holdout":Counter()}
    summaries={"train":Counter(),"holdout":Counter()}
    for row in rows:
        audit["annotations"]+=1
        if row["Type"]!="M":
            audit["other_annotation_type"]+=1
            continue
        audit["type_M"]+=1
        typed,intended=row["Misspelling"],row["Correction"]
        if not WORD.fullmatch(typed) or not WORD.fullmatch(intended) or typed==intended:
            audit["unsupported_or_identity"]+=1
            continue
        essay=row["Filename"]
        if not essay: raise ValueError("missing essay grouping")
        split=partition(essay)
        groups[split].add(essay)
        summary=summaries[split]
        summary["eligible_pairs"]+=1
        distance,events=align(intended,typed)
        summary["distance_"+str(distance)]+=1
        if events is None:
            summary["ambiguous_events"]+=1
            continue
        summary["unambiguous_pairs"]+=1
        for event in events:
            counts[split][event]+=1
            summary["operation_"+event[0]]+=1
    if not groups["train"] or not groups["holdout"] or groups["train"]&groups["holdout"]:
        raise ValueError("invalid essay split")
    result={}
    for split in groups:
        result[split]={"essay_groups":len(groups[split]),**dict(summaries[split])}
    heldout=counts["holdout"]
    seen=sum(n for e,n in heldout.items() if e in counts["train"])
    total=sum(heldout.values())
    if total<=0: raise ValueError("empty heldout events")
    result["heldout_event_coverage"]={"seen":seen,"total":total,"fraction":seen/total}
    # Event counts are aggregate derivatives; retain dataset's share-alike license.
    result["train_events"]=[{"operation":op,"intended":i,"observed":o,"count":n}
                             for (op,i,o),n in sorted(counts["train"].items())]
    return {"schema":1,"research_only":True,"source_revision":REVISION,
            "source_license":"CC BY-SA 4.0","audit":dict(audit),"results":result}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--input",required=True,type=Path)
    p.add_argument("--output",required=True,type=Path)
    a=p.parse_args()
    acquire(a.input)
    with (a.input/"Annotations.tsv").open(encoding="utf-8-sig",newline="") as stream:
        reader=csv.DictReader(stream,delimiter="\t")
        if reader.fieldnames!=FIELDS: raise ValueError("unexpected annotation schema")
        report=analyze(reader)
    if report["audit"]["type_M"]!=6121 or report["audit"]["annotations"]!=6233:
        raise ValueError("unexpected annotation coverage")
    a.output.write_text(json.dumps(report,indent=2,sort_keys=True)+"\n")
    # No raw spellings, essay identifiers or full annotations in log.
    print(json.dumps({**report,"results":{k:v for k,v in report["results"].items() if k!="train_events"}},indent=2,sort_keys=True))

if __name__=="__main__":
    main()
