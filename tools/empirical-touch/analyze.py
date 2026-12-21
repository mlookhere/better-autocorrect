"""Participant-disjoint spatial baseline on pinned Google TSI; aggregate output only."""
import argparse
import csv
import hashlib
import json
import math
from pathlib import Path
import string
from urllib.request import urlopen

LETTERS = string.ascii_lowercase
REVISION = "b7a6d7fb3d2ce9f8d5bb24ec492a720636da7bd4"
BASE = f"https://raw.githubusercontent.com/google-research-datasets/tap-typing-with-touch-sensing-images/{REVISION}/"
PINS = {
    "touch_data.csv": ("992c2456d2a53f00f408b427f567de3cdc8f733a", 28332692),
    "keyboard_data.json": ("5298c04cefc696725b041b93b0f50275c5ee5d37", 5409),
    "LICENSE": ("4ea99c213c5c0c005ae4e80df8e52169d06896ec", 18656),
}
HOLDOUT = frozenset(f"user{i:02d}" for i in range(13, 17))

def acquire(directory):
    directory.mkdir(parents=True, exist_ok=False)
    for name, (pin, size) in PINS.items():
        with urlopen(BASE+name, timeout=120) as stream:
            data = stream.read(size+1)
        actual = hashlib.sha1(f"blob {len(data)}\0".encode()+data).hexdigest()
        if len(data) != size or actual != pin:
            raise ValueError(f"unexpected source bytes: {name}")
        (directory/name).write_bytes(data)

def layout(data):
    info = data["keyboard_info"]
    width, height = float(info["most_common_key_width"]), float(info["most_common_key_height"])
    if not all(math.isfinite(v) and v > 0 for v in (width,height)):
        raise ValueError("invalid layout scale")
    centers = {}
    for key in LETTERS:
        cell = data["keys_info"][key]
        x,y = float(cell["key_center_x"])/width, float(cell["key_center_y"])/height
        if not math.isfinite(x) or not math.isfinite(y):
            raise ValueError("invalid center")
        centers[key] = (x,y)
    if len(set(centers.values())) != 26:
        raise ValueError("duplicate key centers")
    return centers, width, height

def read_taps(path, width, height):
    records, participants, total = [], set(), 0
    with path.open(newline="", encoding="utf-8") as stream:
        for row in csv.DictReader(stream):
            total += 1
            participant, key = row["participant_id"], row["ref_char"]
            participants.add(participant)
            if key not in LETTERS or len(key) != 1:
                continue
            x,y = float(row["first_frame_touch_x"])/width, float(row["first_frame_touch_y"])/height
            if not all(math.isfinite(v) for v in (x,y)):
                raise ValueError("nonfinite touch centroid")
            # Include both retained and deleted labeled taps; no filtering on outcomes.
            records.append((participant,key,x,y))
    if total != 43735 or participants != {f"user{i:02d}" for i in range(1,17)}:
        raise ValueError("unexpected source coverage")
    return records,total

def split(records):
    return ([r for r in records if r[0] not in HOLDOUT], [r for r in records if r[0] in HOLDOUT])

def offsets(records, centers):
    residuals={k:[] for k in centers}
    for _,key,x,y in records:
        cx,cy=centers[key]
        residuals[key].append((x-cx,y-cy))
    return residuals

def fit(records, centers):
    residuals=offsets(records,centers)
    n=len(records)
    if not n:
        raise ValueError("empty training")
    gx=sum(x for values in residuals.values() for x,_ in values)/n
    gy=sum(y for values in residuals.values() for _,y in values)/n
    # Fixed shrinkage pseudo-count; no held-out tuning.
    means={}
    for key,values in residuals.items():
        k=len(values)
        means[key]=((sum(x for x,_ in values)+30*gx)/(k+30),
                    (sum(y for _,y in values)+30*gy)/(k+30))
    vx=max(.025, sum((x-means[k][0])**2 for k,values in residuals.items() for x,_ in values)/n)
    vy=max(.025, sum((y-means[k][1])**2 for k,values in residuals.items() for _,y in values)/n)
    return {"global":(gx,gy),"per_key":means,"variance":(vx,vy)}

def predict(x,y,centers,model=None,per_key=False):
    if model is None:
        return min(centers,key=lambda k: ((x-centers[k][0])**2+(y-centers[k][1])**2,k))
    vx,vy=model["variance"]
    def score(k):
        cx,cy=centers[k]
        dx,dy=model["per_key"][k] if per_key else model["global"]
        return ((x-cx-dx)**2/vx+(y-cy-dy)**2/vy,k)
    return min(centers,key=score)

def confusion(records, centers):
    matrix={k:{j:0 for j in centers} for k in centers}
    for _,key,x,y in records:
        matrix[key][predict(x,y,centers)]+=1
    return matrix

def substitution_costs(matrix):
    # Relative negative log-likelihood against a correct nearest-center hit.
    # Alpha=.5 smooths unseen pairs; no production cost scale implied.
    return {k:{j:round(max(0.0,math.log((row[k]+.5)/(n+.5))),6)
               for j,n in row.items()} for k,row in matrix.items()}

def evaluate(records, centers, model):
    if not records:
        raise ValueError("empty test")
    outcomes={"nearest":0,"global_offset":0,"per_key":0}
    for _,key,x,y in records:
        outcomes["nearest"]+=predict(x,y,centers)==key
        outcomes["global_offset"]+=predict(x,y,centers,model)==key
        outcomes["per_key"]+=predict(x,y,centers,model,True)==key
    return {k:{"correct":v,"total":len(records),"accuracy":v/len(records)} for k,v in outcomes.items()}

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--input",required=True,type=Path)
    parser.add_argument("--output",required=True,type=Path)
    parser.add_argument("--download",action="store_true")
    args=parser.parse_args()
    if args.download:
        acquire(args.input)
    # Also verify a locally supplied snapshot.
    for name,(pin,size) in PINS.items():
        data=(args.input/name).read_bytes()
        if len(data)!=size or hashlib.sha1(f"blob {len(data)}\0".encode()+data).hexdigest()!=pin:
            raise ValueError(f"integrity mismatch: {name}")
    centers,width,height=layout(json.loads((args.input/"keyboard_data.json").read_text()))
    records,total=read_taps(args.input/"touch_data.csv",width,height)
    train,test=split(records)
    if len({r[0] for r in train})!=12 or len({r[0] for r in test})!=4:
        raise ValueError("unexpected participant split")
    model=fit(train,centers)
    matrix=confusion(train,centers)
    report={"schema":1,"research_only":True,"source_revision":REVISION,
            "source_license":"CC BY 4.0","source_total_taps":total,
            "letter_taps":len(records),"train_taps":len(train),"test_taps":len(test),
            "train_participants":12,"test_participants":4,
            "heldout":evaluate(test,centers,model),"parameters":model,
            "train_nearest_confusion":matrix,"relative_substitution_cost":substitution_costs(matrix)}
    args.output.write_text(json.dumps(report,sort_keys=True,indent=2)+"\n")
    print(json.dumps({k:v for k,v in report.items() if k not in {"parameters","train_nearest_confusion","relative_substitution_cost"}},indent=2))

if __name__=="__main__":
    main()
