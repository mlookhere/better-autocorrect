"""Human centroid-derived word evaluation. Never emit prompts, taps or participant IDs."""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import sys
from urllib.request import urlopen

# In CI the pinned empirical-touch module is copied into this directory.
from analyze import acquire, layout, read_taps, split, confusion, predict, LETTERS, HOLDOUT, PINS, BASE

PROMPT_PIN = ("a311cf515c08a2654d2b79b086dc5921e919ea8a", 89172)
WORD = re.compile(r"(?<![A-Za-z'])[A-Za-z]{3,24}(?![A-Za-z'])")
ROWS = ("qwertyuiop", "asdfghjkl", "zxcvbnm")
KEYS = {letter:(2*i+j,2*j) for j,row in enumerate(ROWS) for i,letter in enumerate(row)}
DIALECTS = ("en_US","en_GB-ise","en_CA","en_AU")

def verified_prompt(directory):
    pin,size = PROMPT_PIN
    with urlopen(BASE+"prompt_data.csv",timeout=120) as stream:
        data=stream.read(size+1)
    if len(data)!=size or hashlib.sha1(f"blob {len(data)}\0".encode()+data).hexdigest()!=pin:
        raise ValueError("prompt source changed")
    path=directory/"prompt_data.csv"
    path.write_bytes(data)
    return path

def trial_key(row):
    return tuple(row[k] for k in ("participant_id","task_id","trial_id"))

def reconstruct(prompts, taps, centers, width, height):
    trials=defaultdict(lambda:defaultdict(list))
    for row in taps:
        key=trial_key(row)
        if key[0] not in HOLDOUT or row["was_deleted"]!="False":
            continue
        trials[key][int(row["ref_char_index_in_prompt"])].append(row)
    observations=[]
    audit=Counter()
    seen=set()
    for prompt in prompts:
        key=trial_key(prompt)
        if key[0] not in HOLDOUT or prompt["prompt_type"]!="phrase":
            continue
        if key in seen:
            raise ValueError("duplicate prompt")
        seen.add(key)
        audit["phrase_trials"]+=1
        for match in WORD.finditer(prompt["prompt"]):
            audit["eligible_prompt_words"]+=1
            letters=match.group().lower()
            rows=[trials[key].get(i,[]) for i in range(match.start(),match.end())]
            if any(len(items)!=1 for items in rows):
                audit["missing_or_duplicate_alignment"]+=1
                continue
            aligned=[items[0] for items in rows]
            if any(r["ref_char"]!=letter for r,letter in zip(aligned,letters)):
                audit["label_mismatch"]+=1
                continue
            timestamps=[int(r["timestamp_ms"]) for r in aligned]
            if any(a>=b for a,b in zip(timestamps,timestamps[1:])):
                audit["nonmonotonic_alignment"]+=1
                continue
            points=[(float(r["first_frame_touch_x"])/width,float(r["first_frame_touch_y"])/height) for r in aligned]
            if not all(math.isfinite(v) for point in points for v in point):
                raise ValueError("nonfinite centroid")
            observed="".join(predict(x,y,centers) for x,y in points)
            observations.append((key[0],observed,letters))
            audit["reconstructed_words"]+=1
            audit["substitution_errors"]+=observed!=letters
    return observations,dict(audit)

def lexical(path):
    with path.open() as stream:
        if next(stream).strip()!="# better-autocorrect-lexicon-v1 research-only":
            raise ValueError("invalid lexical pack")
        return {line.split("\t",1)[0] for line in stream}

def auxiliary(path, role, source):
    with path.open() as stream:
        header=json.loads(next(stream))
        if header.get("schema")!=1 or header.get("research_only") is not True or header.get("role")!=role or header.get("source")!=source:
            raise ValueError("invalid auxiliary pack")
        yield from (json.loads(line) for line in stream)

def valid(word):
    return bool(re.fullmatch(r"[a-z]{1,32}",word))

def fixed_penalty(observed,intended):
    a,b=KEYS[observed],KEYS[intended]
    d=(a[0]-b[0])**2+(a[1]-b[1])**2
    return 1.1 if d<=5 else 2.0

def empirical_penalties(matrix):
    totals={k:sum(row.values())+.5*len(LETTERS) for k,row in matrix.items()}
    # Log P(observed | observed) - log P(observed | intended).
    # Equal-position evidence cancels in the single-substitution experiment.
    return {i:{o:math.log((matrix[o][o]+.5)/totals[o])-math.log((matrix[i][o]+.5)/totals[i])
               for o in LETTERS} for i in LETTERS}

def candidates(word,words):
    return [(word[:i]+letter+word[i+1:],old,letter)
            for i,old in enumerate(word) for letter in LETTERS
            if old!=letter and word[:i]+letter+word[i+1:] in words]

def rank(word,words,counts,protected,penalties=None):
    if not valid(word) or len(word)<3 or word in words or word in protected:
        return None,[],False
    original=math.log1p(counts.get(word,0))
    ranked=[]
    for value,old,new in candidates(word,words):
        penalty=fixed_penalty(old,new) if penalties is None else penalties[new][old]
        ranked.append((math.log1p(counts.get(value,0))-penalty,value))
    ranked.sort(key=lambda x:(-x[0],x[1]))
    if not ranked:
        return None,[],False
    best,value=ranked[0]
    margin=best-original
    runner=best-ranked[1][0] if len(ranked)>1 else margin
    suggestions=[v for s,v in ranked if s>original][:2]
    # Existing experimental one-edit margins, not fitted to this human subset.
    short=len(word)==3
    automatic=(counts.get(value,0)>=10000 and margin>=(6 if short else 4)
               and runner>=(2.5 if short else 1.5))
    return value if automatic else None,suggestions,bool(ranked)

def metrics(observations,words,counts,protected,penalties):
    c=Counter()
    for _,observed,intended in observations:
        clean=observed==intended
        c["total"]+=1
        c["clean" if clean else "errors"]+=1
        if not clean:
            c["one_substitution_errors"]+=sum(a!=b for a,b in zip(observed,intended))==1
            c["known_error_originals"]+=observed in words or observed in protected
            c["intended_in_lexicon"]+=intended in words
        replacement,suggestions,_=rank(observed,words,counts,protected,penalties)
        if replacement is not None:
            c["replacements"]+=1
            c["correct_replacements"]+=replacement==intended
            c["false_clean_replacements"]+=clean
            c["wrong_error_replacements"]+=not clean and replacement!=intended
        if not clean:
            c["assisted_top_two"]+=replacement==intended or (replacement is None and intended in suggestions)
        elif replacement is None and suggestions:
            c["unwanted_clean_suggestions"]+=1
    keys=("total","clean","errors","one_substitution_errors","known_error_originals","intended_in_lexicon","replacements",
          "correct_replacements","false_clean_replacements","wrong_error_replacements","assisted_top_two","unwanted_clean_suggestions")
    out={k:c[k] for k in keys}
    out.update(precision=c["correct_replacements"]/c["replacements"] if c["replacements"] else None,
               recall=c["correct_replacements"]/c["errors"] if c["errors"] else None,
               assisted_recall=c["assisted_top_two"]/c["errors"] if c["errors"] else None)
    return out

def evaluate(observations,words,counts,protected,penalties):
    report=metrics(observations,words,counts,protected,penalties)
    per=[metrics([row for row in observations if row[0]==p],words,counts,protected,penalties) for p in sorted(HOLDOUT)]
    recall=[x["recall"] for x in per if x["recall"] is not None]
    report["participant_macro_recall"]=sum(recall)/len(recall) if recall else None
    report["participant_recall_range"]=[min(recall),max(recall)] if recall else None
    return report

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--input",required=True,type=Path)
    p.add_argument("--packs",required=True,type=Path)
    p.add_argument("--domain",required=True,type=Path)
    p.add_argument("--output",required=True,type=Path)
    a=p.parse_args()
    acquire(a.input)
    prompt_path=verified_prompt(a.input)
    centers,width,height=layout(json.loads((a.input/"keyboard_data.json").read_text()))
    records,_=read_taps(a.input/"touch_data.csv",width,height)
    train,_=split(records)
    penalties=empirical_penalties(confusion(train,centers))
    with prompt_path.open(newline="",encoding="utf-8") as prompts,(a.input/"touch_data.csv").open(newline="",encoding="utf-8") as taps:
        observations,audit=reconstruct(csv.DictReader(prompts),csv.DictReader(taps),centers,width,height)
    if not observations or len({r[0] for r in observations})!=4:
        raise ValueError("held-out coverage incomplete")
    counts={k:n for k,s,n in auxiliary(a.packs/"symspell-unigram.jsonl","frequency","symspell-unigram") if k==s and valid(k)}
    protected=set(a.domain.read_text().split())
    for locale in DIALECTS:
        name="scowl-"+locale
        protected.update(k for k,s,v in auxiliary(a.packs/(name+".jsonl"),"spelling",name) if v and k==s and valid(k))
    results={}
    for name in ("aosp-en","aosp-en-us"):
        words=lexical(a.packs/(name+".tsv"))
        results[name]={"fixed":evaluate(observations,words,counts,protected,None),
                       "empirical":evaluate(observations,words,counts,protected,penalties)}
    output={"schema":1,"research_only":True,"source":"Google TSI CC BY 4.0","train_participants":12,
            "test_participants":4,"alignment_audit":audit,"results":results}
    a.output.write_text(json.dumps(output,sort_keys=True,indent=2)+"\n")
    print(json.dumps(output,sort_keys=True,indent=2))

if __name__=="__main__":
    main()
