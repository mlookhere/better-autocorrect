"""Bounded public-source acquisition and aggregate-only reports."""
import argparse
from collections import Counter
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import re
from time import sleep
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
from urllib.parse import urlparse
from zipfile import ZipFile

TOKEN = re.compile(r"(?<![\w'])\b[a-z]+(?:'[a-z]+)?\b(?![\w'])")
BOUNDARY = re.compile(r"[.!?;:\r\n]+")
MAX_MEMBER = 16 * 1024 * 1024
MAX_TOTAL = 128 * 1024 * 1024
CONTRACTIONS = ("don't","doesn't","didn't","can't","couldn't","wouldn't","shouldn't","won't",
                "isn't","aren't","wasn't","weren't","haven't","hasn't","hadn't","you're",
                "they're","we're","it's","i'm","i've","you've","we've","you'll","they'll")
PREVIOUS = ("i","you","we","they","he","she","it","think","know","now","sure","if")
def fetch(url, limit):
    # Retry transient transport failures only; size and integrity errors fail closed.
    for attempt in range(3):
        try:
            with urlopen(Request(url,headers={"User-Agent":"BetterAutocorrect-research/1"}),timeout=60) as stream:
                data=stream.read(limit+1)
            if len(data)>limit: raise ValueError("download exceeds bound")
            return data
        except HTTPError as error:
            if error.code not in {408, 429, 500, 502, 503, 504} or attempt == 2:
                raise
        except URLError as error:
            if not isinstance(error.reason, (TimeoutError, ConnectionError)) or attempt == 2:
                raise
        except (TimeoutError, ConnectionError):
            if attempt == 2:
                raise
        sleep(2**attempt)
    raise AssertionError("unreachable retry state")

def verified(source):
    data=fetch(source["url"],source["size"])
    if len(data)!=source["size"] or hashlib.sha256(data).hexdigest()!=source["sha256"]:
        raise ValueError("publisher archive integrity mismatch")
    return data

def members(z, max_member=MAX_MEMBER, max_total=MAX_TOTAL):
    files=[m for m in z.infolist() if not m.is_dir()]
    if len(files)>20_000 or sum(m.file_size for m in files)>max_total:
        raise ValueError("archive expansion exceeds bound")
    if any(m.file_size>max_member or m.flag_bits & 1 for m in files):
        raise ValueError("oversized or encrypted member")
    if len({m.filename for m in files})!=len(files):
        raise ValueError("duplicate member")
    return files

def segments(text):
    text=text.lower().replace("’","'").replace("‘","'")
    for line in BOUNDARY.split(text):
        # Never bridge across punctuation, digits or unsupported character spans.
        group=[]; end=0
        for m in TOKEN.finditer(line):
            if line[end:m.start()].strip():
                if group: yield group
                group=[]
            group.append(m.group()); end=m.end()
        if group: yield group

def summarize_text(data):
    result={name:{"documents":0,"tokens":0,"apostrophe_tokens":0,"contractions":Counter(),
                  "pairs":Counter(),"pair_types":set()} for name in ("train","holdout")}
    seen=set(); duplicates=0
    with ZipFile(io.BytesIO(data)) as z:
        for m in members(z):
            if PurePosixPath(m.filename).suffix.lower()!=".txt": continue
            name=PurePosixPath(m.filename).name.lower()
            if any(k in name for k in ("readme","license","copyright","manifest")): continue
            text=z.read(m).decode("utf-8-sig")
            digest=hashlib.sha256(" ".join(text.split()).encode()).digest()
            if digest in seen: duplicates+=1; continue
            seen.add(digest)
            split="holdout" if digest[0]<51 else "train"
            out=result[split]; out["documents"]+=1
            for words in segments(text):
                out["tokens"]+=len(words)
                out["apostrophe_tokens"]+=sum("'" in w for w in words)
                out["contractions"].update(w for w in words if w in CONTRACTIONS)
                for a,b in zip(words,words[1:]):
                    out["pair_types"].add((a,b))
                    if a in PREVIOUS and b in CONTRACTIONS: out["pairs"][a+" "+b]+=1
    if not all(v["documents"] and v["tokens"] for v in result.values()):
        raise ValueError("no usable text in both partitions")
    return {"duplicates":duplicates,"splits":{k:{**v,"pair_types":len(v["pair_types"]),
          "observed_reviewed_context_pairs":len(v["pairs"])} for k,v in result.items()},
          "possible_reviewed_context_pairs":len(PREVIOUS)*len(CONTRACTIONS)}

def inventory_log(source):
    data=verified(source)
    with ZipFile(io.BytesIO(data)) as z:
        files=members(z)
        extensions=Counter(PurePosixPath(m.filename).suffix.lower() for m in files)
        return {"sha256":hashlib.sha256(data).hexdigest(),"bytes":len(data),"members":len(files),
                "uncompressed_bytes":sum(m.file_size for m in files),"extensions":dict(extensions),
                "quarantined":True,"reason":"observed SHA256 pinned, exact dataset terms and schema pending; not parsed into training events"}

def ite_metadata(source):
    record=json.loads(fetch(source["url"],2*1024*1024))
    metadata=record["metadata"]
    if str(record["id"])!="12528163" or metadata["doi"]!=source["doi"]:
        raise ValueError("unexpected ITE record")
    license=metadata.get("license",{})
    if license.get("id")!="cc-by-4.0" or metadata.get("access_right")!="open":
        raise ValueError("unexpected dataset rights")
    files={f["key"]:f for f in record["files"]}
    expected={f["name"]:f for f in source["files"]}
    if set(files)!=set(expected):
        raise ValueError("dataset file manifest changed")
    resources={}
    for name,pin in expected.items():
        entry=files[name]
        if entry["size"]!=pin["size"] or entry.get("checksum")!="md5:"+pin["md5"]:
            raise ValueError("publisher file metadata changed")
        if name=="ite_typing_dataset.zip":
            continue
        url=entry["links"]["self"]
        parsed=urlparse(url)
        if parsed.scheme!="https" or parsed.hostname!="zenodo.org":
            raise ValueError("unexpected download origin")
        data=fetch(url,pin["size"])
        if len(data)!=pin["size"] or hashlib.md5(data).hexdigest()!=pin["md5"]:
            raise ValueError("publisher file checksum mismatch")
        summary={"bytes":len(data),"sha256":hashlib.sha256(data).hexdigest(),"publisher_md5_verified":True}
        if name.endswith(".zip"):
            with ZipFile(io.BytesIO(data)) as z:
                entries=members(z, max_member=128*1024*1024, max_total=256*1024*1024)
                summary.update(members=len(entries),uncompressed_bytes=sum(m.file_size for m in entries),
                               extensions=dict(Counter(PurePosixPath(m.filename).suffix.lower() for m in entries)))
        else:
            summary["documentation_lines"]=len(data.decode("utf-8-sig").splitlines())
        resources[name]=summary
    return {"doi":metadata["doi"],"license":license,"access_right":metadata.get("access_right"),
            "acquired_resources":resources,
            "files":[{"name":f["key"],"size":f["size"],"checksum":f.get("checksum")} for f in record["files"]],
            "archive_downloaded":False,"research_only":True}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("source",choices=["masc-text","how-we-type-mobile-log","aalto-ite"])
    p.add_argument("--output",required=True,type=Path)
    a=p.parse_args()
    registry=json.loads(Path("data/public-telemetry.json").read_text())
    source=next(x for x in registry["sources"] if x["id"]==a.source)
    if a.source=="masc-text":
        data=verified(source)
        report={"sha256":source["sha256"],"bytes":len(data),**summarize_text(data)}
    elif a.source=="how-we-type-mobile-log":
        report=inventory_log(source)
    else:
        report=ite_metadata(source)
    report={"source":a.source,"research_only":True,**report}
    a.output.write_text(json.dumps(report,sort_keys=True,indent=2)+"\n")
    print(json.dumps(report,sort_keys=True,indent=2))

if __name__=="__main__": main()
