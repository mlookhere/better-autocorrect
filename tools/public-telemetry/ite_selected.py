"""Fetch only selected labelled ITE tables through verified HTTP ranges.

ZIP CRC checks and publisher-size validation apply. This is not a fresh
whole-archive MD5 check; a separate full-acquisition job verifies that hash.
Only aggregate results are exported.
"""
import argparse
import json
import random
from pathlib import Path
from zipfile import ZipFile
from ite_layout import DirectoryReader, SIZE, RangeUnavailable
from full_corpora import ite_report, WORD, kind

class SelectedReader(DirectoryReader):
    BLOCK=4*1024*1024
    LIMIT=256*1024*1024
    transfer_limit=LIMIT
    def __init__(self):
        super().__init__()
        self.block_start=-1
        self.block=b""
        self.network_bytes=0

    def read(self,size=-1):
        remaining=max(0,SIZE-self.position)
        size=remaining if size<0 else min(size,remaining)
        if size>16*1024*1024:
            raise RangeUnavailable("single read exceeds selected-table budget")
        result=bytearray()
        while size:
            if not self.block_start<=self.position<self.block_start+len(self.block):
                start=self.position//self.BLOCK*self.BLOCK
                length=min(self.BLOCK,SIZE-start)
                if self.network_bytes+length>self.LIMIT:
                    raise RangeUnavailable("selected-table transfer budget exceeded")
                position=self.position
                self.position=start
                # Reuse the strict exact-range validation in DirectoryReader.
                self.transferred=0
                try:
                    block=super().read(length)
                finally:
                    self.position=position
                self.block=block
                self.block_start=start
                self.network_bytes+=len(self.block)
            offset=self.position-self.block_start
            count=min(size,len(self.block)-offset)
            result.extend(self.block[offset:offset+count])
            self.position+=count
            size-=count
        return bytes(result)

class TrainingSample:
    """Uniform deterministic reservoir over eligible train rows, not holdout or labels."""
    def __init__(self, limit=32768, seed=115):
        if not 1 <= limit <= 32768:
            raise ValueError("invalid training sample limit")
        self.limit = limit
        self.random = random.Random(seed)
        self.seen = 0
        self.rows = []

    def observe(self, role, split, typed, output, expected, fold):
        if role != "ac" or split != "train" or len(typed) < 3 or not WORD.fullmatch(typed) or not WORD.fullmatch(expected):
            return
        if not 0 <= fold < 5:
            raise ValueError("invalid participant fold")
        self.seen += 1
        if len(self.rows) < self.limit:
            index = len(self.rows)
        else:
            index = self.random.randrange(self.seen)
            if index >= self.limit:
                return
        row = {"split": "train", "fold": fold, "typed": typed, "intended": expected,
               "commercialCorrect": output == expected, "category": kind(typed, expected)}
        if index == len(self.rows):
            self.rows.append(row)
        else:
            self.rows[index] = row


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--output",required=True,type=Path)
    p.add_argument("--benchmark",type=Path,help="Transient held-out word-only JSONL; never upload")
    p.add_argument("--training", type=Path, help="Transient train-only sample; never upload")
    a=p.parse_args()
    if a.training is not None and (a.benchmark is None or a.training.resolve() == a.benchmark.resolve()):
        p.error("--training requires a separate --benchmark path")
    training = TrainingSample() if a.training is not None else None
    reader=SelectedReader()
    count=0
    with ZipFile(reader) as archive:
        if a.benchmark is None:
            report=ite_report(archive)
        else:
            with a.benchmark.open("w",encoding="utf-8") as out:
                def observe(role,split,typed,output,expected):
                    nonlocal count
                    if role!="ac" or split!="holdout" or len(typed)<3 or not WORD.fullmatch(typed) or not WORD.fullmatch(expected):
                        return
                    count+=1
                    if count>100_000: raise ValueError("benchmark fixture budget exceeded")
                    out.write(json.dumps({"typed":typed,"intended":expected,
                        "commercialCorrect":output==expected,"category":kind(typed,expected)},separators=(",",":"))+"\n")
                report=ite_report(archive,observe=observe,
                    observe_grouped=training.observe if training is not None else None)
            if not count: raise ValueError("empty benchmark")
            report["heldout_single_token_benchmark_cases"]=count
    if training is not None:
        if not training.rows:
            raise ValueError("empty training sample")
        with a.training.open("x", encoding="utf-8") as out:
            for row in training.rows:
                out.write(json.dumps(row, separators=(",", ":")) + "\n")
        report["train_single_token_eligible"] = training.seen
        report["train_single_token_sample"] = len(training.rows)
    report.update(source="aalto-ite",research_only=True,
                  publisher_archive_bytes=SIZE,transferred_bytes=reader.network_bytes,
                  requested_range_bytes=reader.requested,
                  full_archive_checksum_verified_this_run=False,
                  member_crc_verified=True,acquisition="selected HTTP ranges")
    a.output.write_text(json.dumps(report,sort_keys=True,indent=2)+"\n")
    print(json.dumps(report,sort_keys=True,indent=2))

if __name__=="__main__": main()
