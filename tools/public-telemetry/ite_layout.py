"""Inspect only the public ITE ZIP directory using bounded HTTP Range reads.

This is a layout diagnostic, not whole-archive checksum verification.
No participant tables, log rows, or archive members are opened.
"""
import io
import json
from pathlib import PurePosixPath
import re
from urllib.error import URLError
from urllib.request import Request, urlopen
from zipfile import ZipFile

URL="https://zenodo.org/records/12528163/files/ite_typing_dataset.zip?download=1"
SIZE=7309673578
BUDGET=4*1024*1024

class RangeUnavailable(Exception): pass

class DirectoryReader(io.RawIOBase):
    transfer_limit=BUDGET
    attempts_per_range=3
    def __init__(self):
        self.position=0
        self.transferred=0
        self.requested=0  # Charge even timed-out requests conservatively.
    def readable(self): return True
    def seekable(self): return True
    def tell(self): return self.position
    def seek(self,offset,whence=0):
        origin={0:0,1:self.position,2:SIZE}[whence]
        self.position=origin+offset
        if self.position<0: raise OSError("negative archive position")
        return self.position
    def read(self,size=-1):
        start=self.position
        remaining=max(0,SIZE-start)
        size=remaining if size<0 else min(size,remaining)
        if size==0: return b""
        if self.transferred+size>BUDGET: raise RangeUnavailable("directory read budget exceeded")
        end=start+size-1
        request=Request(URL,headers={"Range":f"bytes={start}-{end}","Accept-Encoding":"identity","User-Agent":"BetterAutocorrect-research/1"})
        for attempt in range(self.attempts_per_range):
            if self.requested+size>self.transfer_limit:
                raise RangeUnavailable("attempted range transfer budget exceeded")
            self.requested+=size
            try:
                with urlopen(request,timeout=30) as response:
                    if response.status!=206 or response.headers.get("Content-Range")!=f"bytes {start}-{end}/{SIZE}":
                        raise RangeUnavailable("publisher did not honor exact range")
                    data=response.read(size+1)
                if len(data)!=size: raise RangeUnavailable("partial range mismatch")
                break
            except (TimeoutError, URLError) as error:
                if isinstance(error,URLError) and not isinstance(error.reason,TimeoutError):
                    raise
                if attempt+1==self.attempts_per_range:
                    raise
                # Retry exactly the same range; do not advance the cursor or accept partial data.
        self.transferred+=size
        self.position+=size
        return data

def main():
    try:
        source=DirectoryReader()
        with ZipFile(source) as archive:
            files=archive.infolist()
            if len(files)>250_000: raise RangeUnavailable("directory entry budget exceeded")
            # Only known publisher table/pack families; never open file contents.
            matches=[]
            for member in files:
                name=PurePosixPath(member.filename).name
                if re.search(r"(test[_ -]?sections|ac[_ -]?words|pred[_ -]?words|\.zip$)",name,re.I):
                    matches.append({"name":name,"parent":PurePosixPath(member.filename).parent.name,
                                    "bytes":member.file_size})
            print(json.dumps({"status":"directory-inspected","entries":len(files),"transferred":source.transferred,
                              "table_families":matches[:100],"full_archive_verified":False},sort_keys=True))
    except RangeUnavailable as error:
        print(json.dumps({"status":"range-unavailable","reason":str(error),"full_archive_verified":False}))

if __name__=="__main__": main()
