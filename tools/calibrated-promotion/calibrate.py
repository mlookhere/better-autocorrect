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

def family_evaluate(model, thresholds, rows):
    # The candidate edit count is observable; intended edit distance is not.
    selected = [r for r in rows if r["eligible"] and
                probability(model, r) >= thresholds[str(r["edits"])]]
    clean = sum(r["clean"] for r in rows)
    false = sum(r["clean"] for r in selected)
    correct = sum(r["correct"] for r in selected)
    n = len(selected)
    lower = 1-upper_bound(n-correct,n) if n else None
    upper = upper_bound(false,clean) if clean else None
    families = {}
    for edits in (1,2):
        eligible = [r for r in rows if r["eligible"] and r["edits"] == edits]
        accepted = [r for r in selected if r["edits"] == edits]
        good = sum(r["correct"] for r in accepted)
        count = len(accepted)
        families[str(edits)] = {
            "eligible_candidates": len(eligible),
            "eligible_correct_candidates": sum(r["correct"] for r in eligible),
            "replacements": count, "correct": good, "wrong": count-good,
            "false_clean": sum(r["clean"] for r in accepted),
            "precision": good/count if count else None,
            "precision_lower_95": 1-upper_bound(count-good,count) if count else None}
    assert sum(f["replacements"] for f in families.values()) == n
    assert sum(f["correct"] for f in families.values()) == correct
    assert sum(f["false_clean"] for f in families.values()) == false
    errors = len(rows)-clean
    return {"rows":len(rows),"clean":clean,"errors":errors,
            "replacements":n,"correct":correct,"wrong":n-correct,"false_clean":false,
            "precision":correct/n if n else None,"recall":correct/errors if errors else None,
            "precision_lower_95":lower,"false_clean_upper_95":upper,
            "false_clean_per_100":100*false/clean if clean else None,
            "joint_bounds_met":lower is not None and upper is not None and lower>=.98 and upper<=.002,
            "candidate_families":families}

def choose_family_policy(model, selection):
    # Reuse existing threshold search independently; no label-dependent routing.
    exploratory = {str(edits): choose_threshold(model, [
        r for r in selection if r["eligible"] and r["edits"] == edits]) for edits in (1,2)}
    evidence = family_evaluate(model, exploratory, selection)
    accepted = evidence["joint_bounds_met"]
    return {"exploratory_thresholds":exploratory,
            "joint_safety_thresholds":dict(exploratory) if accepted else {"1":1.01,"2":1.01},
            "selection_joint_bounds_met":accepted,
            "selection_minimum_clean_zero_failures":math.ceil(math.log(.05)/math.log1p(-.002)),
            "research_only":True,"release_ready":False}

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
    family_policy = choose_family_policy(model, selection)
    model["family_policy"] = family_policy
    a.model.write_text(json.dumps(model,sort_keys=True,indent=2)+"\n")
    # Read evaluation only after the policy is frozen on disk.
    evaluation=read_rows(a.evaluation)
    if {r["group"] for r in calibration}&{r["group"] for r in evaluation}:
        raise ValueError("overlapping calibration/evaluation groups")
    family_reports = {name: {
        "exploratory": family_evaluate(model, family_policy["exploratory_thresholds"], rows),
        "joint_safety": family_evaluate(model, family_policy["joint_safety_thresholds"], rows)
    } for name, rows in (("train", train), ("selection", selection), ("evaluation", evaluation))}
    print(json.dumps({"family_policy":family_policy,"family_reports":family_reports,"train":evaluate(model,threshold,train),"selection":evaluate(model,threshold,selection),
                      "evaluation":evaluate(model,threshold,evaluation),"threshold":threshold,
                      "model_sha256":hashlib.sha256(a.model.read_bytes()).hexdigest(),
                      "release_ready":False,"synthetic":True},sort_keys=True,indent=2))

if __name__=="__main__":
    main()
