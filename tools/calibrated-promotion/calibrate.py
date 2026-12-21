"""Fit and select on calibration groups only. Frozen evaluation is descriptive research."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scaled-evaluation"))
from evidence import upper_bound

WIDTH = 8
FEATURES = ["original_margin","runner_margin","weighted_cost","edits","context","log_count","length","log_candidates"]

def read_rows(path):
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    validate(rows)
    return rows

def validate(rows):
    if not rows or len({r["id"] for r in rows}) != len(rows):
        raise ValueError("empty or duplicate rows")
    for r in rows:
        if not isinstance(r["group"], str) or not r["group"] or any(type(r[k]) is not bool for k in ("clean","eligible","correct")):
            raise ValueError("invalid labels")
        f = r["features"]
        if r["eligible"] and (len(f) != WIDTH or any(type(x) not in (float,int) or not math.isfinite(x) for x in f) or r["edits"] not in (1,2)):
            raise ValueError("invalid features")
        if r["clean"] and r["correct"]:
            raise ValueError("replacement cannot equal unchanged original")

def partition(rows):
    return ([r for r in rows if hashlib.sha256(("confidence-v1:"+r["group"]).encode()).digest()[0] < 160],
            [r for r in rows if hashlib.sha256(("confidence-v1:"+r["group"]).encode()).digest()[0] >= 160])

def sigmoid(x):
    return 1/(1+math.exp(-max(-40,min(40,x))))

def fit(rows):
    data = [r for r in rows if r["eligible"]]
    if len(data) < 20 or len({r["correct"] for r in data}) != 2:
        raise ValueError("insufficient mixed training observations")
    mean = [sum(r["features"][i] for r in data)/len(data) for i in range(WIDTH)]
    scale = [max(1e-6,math.sqrt(sum((r["features"][i]-mean[i])**2 for r in data)/len(data))) for i in range(WIDTH)]
    x = [[1.0]+[(v-m)/s for v,m,s in zip(r["features"],mean,scale)] for r in data]
    weights = [0.0]*(WIDTH+1)
    for _ in range(400):
        grad = [0.0]*len(weights)
        for a,r in zip(x,data):
            residual = sigmoid(sum(w*v for w,v in zip(weights,a)))-float(r["correct"])
            for i,v in enumerate(a):
                grad[i] += residual*v
        weights = [w-.1*(g/len(data)+(.02*w if i else 0)) for i,(w,g) in enumerate(zip(weights,grad))]
    return {"schema":1,"features":FEATURES,"mean":mean,"scale":scale,"weights":weights}

def probability(model,row):
    x = [1.0]+[(v-m)/s for v,m,s in zip(row["features"],model["mean"],model["scale"])]
    return sigmoid(sum(w*v for w,v in zip(model["weights"],x)))

def choose_threshold(model,rows):
    # Fixed threshold grid; use selection subset only. If evidence is insufficient, abstain.
    best = None
    scored = [(probability(model,r),r) for r in rows if r["eligible"]]
    for i in range(50,100):
        threshold = i/100
        selected = [r for p,r in scored if p >= threshold]
        n = len(selected)
        correct = sum(r["correct"] for r in selected)
        if not n or 1-upper_bound(n-correct,n) < .98:
            continue
        if best is None or correct > best[0]:
            best = (correct,threshold)
    return best[1] if best else 1.01

def evaluate(model,threshold,rows):
    selected = [r for r in rows if r["eligible"] and probability(model,r)>=threshold]
    correct=sum(r["correct"] for r in selected)
    clean=sum(r["clean"] for r in rows)
    false=sum(r["clean"] for r in selected)
    errors=len(rows)-clean
    n=len(selected)
    return {"rows":len(rows),"eligible":sum(r["eligible"] for r in rows),"replacements":n,
            "correct":correct,"wrong":n-correct,"clean":clean,"false_clean":false,
            "precision":correct/n if n else None,"recall":correct/errors if errors else None,
            "precision_lower_95":1-upper_bound(n-correct,n) if n else None,
            "false_clean_upper_95":upper_bound(false,clean) if clean else None,
            "two_edit_replacements":sum(r["edits"]==2 for r in selected),
            "two_edit_correct":sum(r["edits"]==2 and r["correct"] for r in selected)}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--calibration",required=True,type=Path)
    p.add_argument("--evaluation",required=True,type=Path)
    p.add_argument("--model",required=True,type=Path)
    a=p.parse_args()
    calibration=read_rows(a.calibration)
    train,selection=partition(calibration)
    model=fit(train)
    threshold=choose_threshold(model,selection)
    model["threshold"]=threshold
    model["research_only"]=True
    a.model.write_text(json.dumps(model,sort_keys=True,indent=2)+"\n")
    # Read evaluation only after the policy is frozen on disk.
    evaluation=read_rows(a.evaluation)
    if {r["group"] for r in calibration}&{r["group"] for r in evaluation}:
        raise ValueError("overlapping calibration/evaluation groups")
    print(json.dumps({"train":evaluate(model,threshold,train),"selection":evaluate(model,threshold,selection),
                      "evaluation":evaluate(model,threshold,evaluation),"threshold":threshold,
                      "model_sha256":hashlib.sha256(a.model.read_bytes()).hexdigest(),
                      "release_ready":False,"synthetic":True},sort_keys=True,indent=2))

if __name__=="__main__":
    main()
