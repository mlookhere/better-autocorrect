"""Stream pinned large archives to disk; export only bounded aggregate assets."""
import argparse
from collections import Counter
import csv
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import re
import shutil
import struct
from urllib.request import Request, urlopen
from zipfile import ZipFile
from acquire import segments, CONTRACTIONS, PREVIOUS

GIB=1024**3
WORD=re.compile(r"[a-z]{1,32}\Z")
TOKEN=re.compile(r"[a-z]+(?:'[a-z]+)?\Z")
ATTRIBUTION={
    "oanc":"Open American National Corpus, https://anc.org/data/oanc/; unrestricted use/redistribution, contribution of derived data requested.",
    "ite":"Katri Leino, ITE Typing dataset (2024), https://doi.org/10.5281/zenodo.12528163, CC BY 4.0. Aggregated and filtered by BetterAutocorrect; publisher ITE labels inferred, not ground truth."
}

def download(url,path,size,digest,algorithm):
    if shutil.disk_usage(path.parent).free < size + 512*1024**2:
        raise ValueError("insufficient free disk")
    h=hashlib.new(algorithm)
    total=0
    with urlopen(Request(url,headers={"User-Agent":"BetterAutocorrect-research/1"}),timeout=120) as src,path.open("wb") as out:
        while chunk:=src.read(4*1024**2):
            total+=len(chunk)
            if total>size: raise ValueError("download exceeds publisher size")
            h.update(chunk); out.write(chunk)
    if total!=size or h.hexdigest()!=digest:
        path.unlink(missing_ok=True)
        raise ValueError("publisher checksum mismatch")

def archive_members(z):
    files=[m for m in z.infolist() if not m.is_dir()]
    if len(files)>250_000 or len({m.filename for m in files})!=len(files):
        raise ValueError("archive inventory exceeds bound or duplicate entries")
    return files

def validate_member(member,limit):
    if member.flag_bits&1 or not 0<=member.file_size<=limit:
        raise ValueError("encrypted or oversized selected archive entry: "+PurePosixPath(member.filename).name)

def single_member(files,name):
    matches=[m for m in files if PurePosixPath(m.filename).name==name]
    if len(matches)!=1: raise ValueError("expected exactly one "+name)
    return matches[0]

def table_member(files,role):
    # Prefer the documented exact name. Actual release archives may have
    # different separators, suffixes or English-language directory names.
    # Never substitute raw logs for labelled tables.
    exact={"sections":"test_sections_labeled_en.csv","ac":"ac_words_en.csv","pred":"pred_words_en.csv"}[role]
    direct=[m for m in files if PurePosixPath(m.filename).name.lower()==exact]
    if len(direct)==1: return direct[0]
    if len(direct)>1: raise ValueError("ambiguous exact ITE table: "+role)
    candidates=[]
    for m in files:
        path=m.filename.lower().replace("\\","/")
        base=PurePosixPath(path).name
        stem=re.sub(r"[^a-z0-9]+","_",base.removesuffix(".csv"))
        tokens=set(stem.split("_"))
        if not base.endswith(".csv") or "raw" in tokens or "/raw_data/" in path: continue
        english=bool(tokens & {"en","eng","english"}) or "/english/" in path or "/en/" in path
        if not english: continue
        if role=="sections":
            valid="section" in tokens or "sections" in tokens
            valid=valid and bool(tokens & {"labelled","labeled","processed"})
        else:
            valid=role in tokens and bool(tokens & {"word","words"})
        if valid: candidates.append(m)
    if len(candidates)!=1:
        # Print only table-like filenames, never row contents or participant IDs.
        hints=[PurePosixPath(m.filename).name for m in files
               if re.search(r"(test[_ -]?sections|ac[_ -]?words|pred[_ -]?words|\.zip$)",PurePosixPath(m.filename).name,re.I)]
        print(json.dumps({"ite_table_role":role,"matching_count":len(candidates),
                          "table_family_inventory":sorted(set(hints))[:80]}),flush=True)
        raise ValueError("missing or ambiguous ITE table: "+role)
    return candidates[0]

def rows(z,member,required):
    # Only selected labelled tables are opened. The enormous unused raw
    # keystroke members remain compressed and do not count against this cap.
    validate_member(member,limit=2*GIB)
    with z.open(member) as raw,io.TextIOWrapper(raw,encoding="utf-8-sig",newline="") as stream:
        reader=csv.DictReader(stream)
        # Publisher README uses spaces, while select_ite_words.py generates
        # underscore-separated field names. Normalize only header separators.
        headers=[name.strip().replace(" ","_") for name in (reader.fieldnames or [])]
        if len(headers)!=len(set(headers)) or not set(required).issubset(headers):
            raise ValueError("unexpected table schema: "+PurePosixPath(member.filename).name)
        reader.fieldnames=headers
        for row in reader:
            if None in row or any(row.get(key) is None for key in required):
                raise ValueError("malformed CSV row")
            yield row

def normalized(value):
    return (value or "").strip().lower().replace("’","'")

def split_for(value):
    return "holdout" if hashlib.sha256(("ite-v1:"+value).encode()).digest()[0]<51 else "train"

def kind(typed,expected):
    if typed==expected: return "identity"
    if typed.replace("'","")==expected.replace("'",""): return "apostrophe"
    if typed.replace(" ","")==expected.replace(" ",""): return "spacing"
    if len(typed)==len(expected):
        diff=[i for i,(a,b) in enumerate(zip(typed,expected)) if a!=b]
        if len(diff)==1: return "substitution"
        if len(diff)==2 and diff[1]==diff[0]+1 and typed[diff[0]]==expected[diff[1]] and typed[diff[1]]==expected[diff[0]]: return "transposition"
    if abs(len(typed)-len(expected))==1:
        longer,shorter=(typed,expected) if len(typed)>len(expected) else (expected,typed)
        if any(longer[:i]+longer[i+1:]==shorter for i in range(len(longer))):
            return "extra" if len(typed)>len(expected) else "missing"
    return "complex"

def training_fold(participant):
    return hashlib.sha256(("ite-confidence-v1:" + participant).encode()).digest()[0] % 5


def ite_report(z, observe=None, observe_grouped=None):
    files=archive_members(z)
    section_map={}
    fold_map={}
    selected={role:table_member(files,role) for role in ("sections","ac","pred")}
    print(json.dumps({"selected_tables":{k:PurePosixPath(m.filename).name for k,m in selected.items()}}),flush=True)
    for row in rows(z,selected["sections"],["TEST_SECTION_ID","PARTICIPANT_ID"]):
        section,participant=row["TEST_SECTION_ID"],row["PARTICIPANT_ID"]
        if not section or not participant or section in section_map: raise ValueError("invalid section grouping")
        if len(section_map)>=2_000_000: raise ValueError("section budget exceeded")
        section_map[section]=split_for(participant)
        if observe_grouped is not None and section_map[section] == "train":
            fold_map[section]=training_fold(participant)
    result={}
    for name,column in (("ac","AC_WORD"),("pred","PRED_WORD")):
        groups={s:Counter() for s in ("train","holdout")}
        unmatched=0
        for row in rows(z,selected[name],["TEST_SECTION_ID","TYPED_WORD",column,"ORIGINAL_WORD"]):
            split=section_map.get(row["TEST_SECTION_ID"])
            if split is None:
                unmatched+=1; continue
            c=groups[split]; c["rows"]+=1
            typed,output,expected=(normalized(row[k]) for k in ("TYPED_WORD",column,"ORIGINAL_WORD"))
            if not all(v and len(v)<=64 and all(TOKEN.fullmatch(w) for w in v.split(" ")) for v in (typed,output,expected)):
                c["unsupported"]+=1; continue
            c["eligible"]+=1
            if observe is not None: observe(name,split,typed,output,expected)
            if observe_grouped is not None and split == "train":
                observe_grouped(name,split,typed,output,expected,fold_map[row["TEST_SECTION_ID"]])
            c["input_correct"]+=typed==expected
            c["output_correct"]+=output==expected
            c["corrected_error"]+=typed!=expected and output==expected
            c["changed_correct_to_wrong"]+=typed==expected and output!=expected
            c["wrong_to_wrong"]+=typed!=expected and output!=expected
            c["category_"+kind(typed,expected)]+=1
            if typed!=expected and output==expected: c["corrected_"+kind(typed,expected)]+=1
        if not all(c["eligible"] for c in groups.values()): raise ValueError("empty eligible split")
        result[name]={"splits":groups,"unmatched_sections":unmatched}
    return {"sections":len(section_map),"tables":result,"attribution":ATTRIBUTION["ite"],
            "limitations":"Selected ITE events only; no clean opportunity denominator, no device-specific or user-rejection claim. Case normalized. No raw words or IDs exported."}

def corpus_report(z,out):
    files=archive_members(z)
    docs=[m for m in files if PurePosixPath(m.filename).suffix.lower()==".txt"
          and not any(k in PurePosixPath(m.filename).name.lower() for k in ("readme","license","copyright","manifest"))]
    if not docs or sum(m.file_size for m in docs)>512*1024**2 or any(m.file_size>16*1024**2 for m in docs):
        raise ValueError("unexpected text archive inventory")
    counts=Counter(); stats={k:Counter() for k in ("train","holdout")}; seen=set()
    for m in sorted(docs,key=lambda m:m.filename):
        validate_member(m,limit=16*1024**2)
        text=z.read(m).decode("utf-8-sig")
        digest=hashlib.sha256(" ".join(text.split()).encode()).digest()
        if digest in seen: continue
        seen.add(digest)
        split="holdout" if digest[0]<51 else "train"
        c=stats[split]; c["documents"]+=1
        for words in segments(text):
            c["tokens"]+=len(words); c["apostrophe_tokens"]+=sum("'" in w for w in words)
            if split=="train":
                for a,b in zip(words,words[1:]):
                    if len(a)<=32 and len(b)<=32 and TOKEN.fullmatch(a) and TOKEN.fullmatch(b):
                        counts[a,b]+=1
                if len(counts)>8_000_000: raise ValueError("distinct pair budget exceeded")
    if not all(c["documents"] for c in stats.values()): raise ValueError("empty corpus split")
    # Keep frequent pairs plus reviewed contraction pairs with >=2 observations.
    reviewed={(a,b) for a in PREVIOUS for b in CONTRACTIONS}
    frequent=sorted(((-n,a,b) for (a,b),n in counts.items() if n>=5))[:300_000]
    selected={(a,b):-n for n,a,b in frequent}
    for pair in reviewed:
        if counts[pair]>=2: selected[pair]=counts[pair]
    pack=out/"oanc-context.tsv"
    with pack.open("w",encoding="utf-8",newline="\n") as f:
        f.write("# better-autocorrect-context-v1 research-only oanc\n")
        for (a,b),n in sorted(selected.items()): f.write(f"{a}\t{b}\t{n}\n")
    binary=out/"oanc-context.bin"
    with binary.open("wb") as f:
        f.write(b"BACTX001")
        f.write(struct.pack("<I",len(selected)))
        for (a,b),n in sorted(selected.items()):
            key=(a+" "+b).encode("ascii")
            if not 3<=len(key)<=65 or not 1<=n<=0xffffffff:
                raise ValueError("invalid binary context row")
            f.write(bytes([len(key)]))
            f.write(key)
            f.write(struct.pack("<I",n))
    return {"binary_bytes":binary.stat().st_size,"binary_sha256":hashlib.sha256(binary.read_bytes()).hexdigest(),
            "splits":stats,"distinct_training_pairs":len(counts),"pack_pairs":len(selected),
            "reviewed_context_pairs":sum(p in selected for p in reviewed),
            "pack_bytes":pack.stat().st_size,"pack_sha256":hashlib.sha256(pack.read_bytes()).hexdigest(),
            "attribution":ATTRIBUTION["oanc"],"limitations":"Document-content split; MASC overlaps; no independent typing intent. Counts source-specific, not comparable to Google Books raw counts."}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("source",choices=["oanc","ite"])
    p.add_argument("--work",required=True,type=Path)
    p.add_argument("--output",required=True,type=Path)
    a=p.parse_args(); a.work.mkdir(parents=True,exist_ok=True); a.output.mkdir(parents=True,exist_ok=True)
    registry=json.loads(Path("data/public-telemetry.json").read_text())
    if a.source=="oanc":
        source=next(s for s in registry["sources"] if s["id"]=="oanc-full")
        url,size,digest,algorithm=source["url"],source["size"],source["sha256"],"sha256"
    else:
        source=next(s for s in registry["sources"] if s["id"]=="aalto-ite")
        pin=next(f for f in source["files"] if f["name"]=="ite_typing_dataset.zip")
        url,size,digest,algorithm="https://zenodo.org/records/12528163/files/ite_typing_dataset.zip?download=1",pin["size"],pin["md5"],"md5"
    path=a.work/(a.source+".zip")
    try:
        download(url,path,size,digest,algorithm)
        with ZipFile(path) as z:
            report=corpus_report(z,a.output) if a.source=="oanc" else ite_report(z)
        report.update(source=a.source,archive_bytes=size,publisher_checksum=digest,research_only=True)
        (a.output/"report.json").write_text(json.dumps(report,sort_keys=True,indent=2)+"\n")
        print(json.dumps(report,sort_keys=True,indent=2))
    finally:
        path.unlink(missing_ok=True)

if __name__=="__main__": main()
