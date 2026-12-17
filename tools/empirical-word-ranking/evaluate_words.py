"""Transient per-word parity and ablation; only aggregate metrics leave CI."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
import tempfile
from evaluate import (verified_prompt, reconstruct, lexical, auxiliary, valid, rank,
                      empirical_penalties, DIALECTS, HOLDOUT)
from analyze import layout

def summarize(fixtures, run):
    decisions=run["decisions"]
    if len(fixtures)!=len(decisions):
        raise ValueError("decision count mismatch")
    clean=sum(f["typed"]==f["intended"] for f in fixtures)
    errors=len(fixtures)-clean
    auto=correct=false_clean=assisted=unwanted=incomplete=0
    for f,d in zip(fixtures,decisions):
        same=f["typed"]==f["intended"]
        replacement=d.get("replacement")
        suggestions=d["suggestions"]
        if not d["complete"]:
            incomplete+=1
            if replacement is not None:
                raise ValueError("incomplete search replaced text")
        if replacement is not None:
            auto+=1
            correct+=not same and replacement==f["intended"]
            false_clean+=same
        if not same:
            assisted+=replacement==f["intended"] or (replacement is None and f["intended"] in suggestions[:2])
        elif replacement is None and suggestions:
            unwanted+=1
    return {"cases":len(fixtures),"clean":clean,"errors":errors,"replacements":auto,"correct":correct,
            "wrong":auto-correct,"false_clean":false_clean,"assisted_top_two":assisted,
            "unwanted_clean_suggestions":unwanted,"incomplete":incomplete,
            "precision":correct/auto if auto else None,"recall":correct/errors if errors else None,
            "assisted_recall":assisted/errors if errors else None,"p95_microseconds":run["p95Microseconds"]}

def main():
    p=argparse.ArgumentParser()
    for name in ("input","packs","domain","channel","authored","binary","output"):
        p.add_argument("--"+name,required=True,type=Path)
    a=p.parse_args()
    prompt=verified_prompt(a.input)
    centers,w,h=layout(json.loads((a.input/"keyboard_data.json").read_text()))
    with prompt.open(newline="",encoding="utf-8") as prompts,(a.input/"touch_data.csv").open(newline="",encoding="utf-8") as taps:
        observations,audit=reconstruct(csv.DictReader(prompts),csv.DictReader(taps),centers,w,h)
    if len(observations)!=1349 or {r[0] for r in observations}!=HOLDOUT:
        raise ValueError("unexpected held-out coverage")
    human=[{"typed":o,"intended":i} for _,o,i in observations]
    authored=json.loads(a.authored.read_text())
    counts={k:n for k,s,n in auxiliary(a.packs/"symspell-unigram.jsonl","frequency","symspell-unigram") if k==s and valid(k)}
    protected=set(a.domain.read_text().split())
    dialect_paths=[]
    for locale in DIALECTS:
        name="scowl-"+locale
        path=a.packs/(name+".jsonl")
        dialect_paths.append(path)
        protected.update(k for k,s,v in auxiliary(path,"spelling",name) if v and k==s and valid(k))
    penalties=empirical_penalties(json.loads(a.channel.read_text())["train_nearest_confusion"])
    results={}
    with tempfile.TemporaryDirectory() as temp:
        for name in ("aosp-en","aosp-en-us"):
            words=lexical(a.packs/(name+".tsv"))
            results[name]={}
            for kind,fixtures in (("human",human),("authored",authored)):
                path=Path(temp)/"cases.json"
                path.write_text(json.dumps(fixtures))
                args=[a.binary,a.packs/(name+".tsv"),a.packs/"symspell-unigram.jsonl",a.packs/"symspell-bigram.jsonl",
                      *dialect_paths,a.domain,a.channel,path]
                runs=json.loads(subprocess.check_output([str(x.resolve()) for x in args]))
                summary={mode:summarize(fixtures,run) for mode,run in runs.items()}
                if kind=="human":
                    for mode,cost in (("fixedSingle",None),("empiricalSingle",penalties)):
                        matched=0
                        for f,d in zip(fixtures,runs[mode]["decisions"]):
                            replacement,suggestions,has=rank(f["typed"],words,counts,protected,cost)
                            matched+=(replacement==d.get("replacement") and suggestions==d["suggestions"] and has==d["hasCandidates"] and d["complete"])
                        if matched!=len(fixtures):
                            raise ValueError(f"{name}/{mode}: {matched}/{len(fixtures)} decision parity")
                        summary[mode]["python_parity"]=matched
                results[name][kind]=summary
    report={"schema":1,"research_only":True,"alignment_audit":audit,"results":results}
    a.output.write_text(json.dumps(report,indent=2,sort_keys=True)+"\n")
    print(json.dumps(report,indent=2,sort_keys=True))

if __name__=="__main__":
    main()
