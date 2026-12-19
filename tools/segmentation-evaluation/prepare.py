"""Generate reproducible model-derived spacing stress cases; no human accuracy claim."""
import argparse
import hashlib
import json
from pathlib import Path
import re

WORD = re.compile(r"[a-z]{1,32}\Z")
DIALECTS = ("en_US","en_GB-ise","en_CA","en_AU")

def auxiliary(path, role, source):
    with path.open(encoding="utf-8") as stream:
        h = json.loads(next(stream))
        if h.get("schema") != 1 or h.get("research_only") is not True or h.get("role") != role or h.get("source") != source:
            raise ValueError("unexpected auxiliary pack")
        yield from (json.loads(line) for line in stream)

def stable(value):
    return hashlib.sha256(("spacing-v1:"+value).encode()).digest()

def eligible(word, words):
    return bool(WORD.fullmatch(word)) and word in words and (len(word)>1 or word in {"a","i"})

def generate(pairs, words, excluded, size=500):
    # Hash order is independent of count, favoring neither frequent nor rare pairs.
    seen = set(excluded)
    errors = []
    for phrase in sorted(pairs, key=lambda s:(stable(s),s)):
        a,b = phrase.split(" ")
        typed = a+b
        if not (3 <= len(typed) <= 32 and eligible(a,words) and eligible(b,words)) or typed in seen:
            continue
        seen.add(typed)
        intended = " ".join("I" if w=="i" else w for w in (a,b))
        errors.append({"id":len(errors)+1,"category":"modelJoined","typed":typed,"intended":intended,"protect":False})
        if len(errors)==size: break
    clean = []
    for word in sorted(words,key=lambda s:(stable(s),s)):
        if word in seen or not (3 <= len(word) <= 32) or not WORD.fullmatch(word):
            continue
        seen.add(word)
        clean.append({"id":size+len(clean)+1,"category":"modelKnownClean","typed":word,"intended":word,"protect":False})
        if len(clean)==size: break
    if len(errors)!=size or len(clean)!=size:
        raise ValueError("insufficient stress fixtures")
    return errors+clean

def main():
    p = argparse.ArgumentParser()
    for name in ("packs","lexical","domain","authored","output"):
        p.add_argument("--"+name,required=True,type=Path)
    a=p.parse_args()
    with a.lexical.open(encoding="utf-8") as stream:
        if next(stream).strip()!="# better-autocorrect-lexicon-v1 research-only":
            raise ValueError("invalid lexical pack")
        words={line.split("\t",1)[0] for line in stream}
    protected={w for w in a.domain.read_text().split() if WORD.fullmatch(w)}
    for locale in DIALECTS:
        name="scowl-"+locale
        protected.update(k for k,s,v in auxiliary(a.packs/(name+".jsonl"),"spelling",name) if v and k==s and WORD.fullmatch(k))
    pairs={}
    for k,s,n in auxiliary(a.packs/"symspell-bigram.jsonl","context","symspell-bigram"):
        if k!=s: continue
        terms=k.split(" ")
        if len(terms)!=2 or not all(WORD.fullmatch(w) for w in terms): continue
        if type(n) is not int or not 0<=n<=2**64-1 or k in pairs:
            raise ValueError("invalid pair")
        if n: pairs[k]=n
    authored=json.loads(a.authored.read_text())
    excluded={r["typed"].lower() for r in authored}
    excluded.update(r["intended"].lower().replace(" ","") for r in authored)
    generated=generate(pairs,words,excluded)
    snapshot={"words":sorted(words),"protected":sorted(protected),"pairs":pairs,
              "authored":authored,"generated":generated}
    a.output.write_text(json.dumps(snapshot,sort_keys=True,separators=(",",":"))+"\n")
    digest=hashlib.sha256(json.dumps(generated,sort_keys=True,separators=(",",":")).encode()).hexdigest()
    print(json.dumps({"generated_cases":len(generated),"generated_sha256":digest,"observed_pairs":len(pairs)}))

if __name__=="__main__": main()
