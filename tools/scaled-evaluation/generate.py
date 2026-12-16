"""Deterministic model-derived stress fixtures, not independent human ground truth."""
import argparse
import hashlib
import json
from pathlib import Path
import random
import re

WORD = re.compile(r"[a-z]{3,24}\Z")
ROWS = ("qwertyuiop", "asdfghjkl", "zxcvbnm")

def lexical_words(path):
    lines = path.read_text().splitlines()
    if not lines or lines[0] != "# better-autocorrect-lexicon-v1 research-only":
        raise ValueError("unexpected lexical pack")
    return {line.split("\t")[0] for line in lines[1:]}

def auxiliary_rows(path, role):
    with path.open() as stream:
        header = json.loads(next(stream))
        if header.get("schema") != 1 or header.get("research_only") is not True or header.get("role") != role:
            raise ValueError("unexpected auxiliary pack")
        for line in stream:
            yield json.loads(line)

def stable_key(word):
    return hashlib.sha256(("scaled-v1:" + word).encode()).digest()

def distance(a, b):
    # Restricted Damerau / optimal string alignment.
    d = [list(range(len(b) + 1))]
    for i, x in enumerate(a, 1):
        row = [i]
        for j, y in enumerate(b, 1):
            cost = min(row[-1] + 1, d[-1][j] + 1, d[-1][j-1] + (x != y))
            if i > 1 and j > 1 and x == b[j-2] and a[i-2] == y:
                cost = min(cost, d[-2][j-2] + 1)
            row.append(cost)
        d.append(row)
    return d[-1][-1]

def mutate(word, kind, rng):
    i = rng.randrange(len(word))
    if kind == "deletion":
        return word[:i] + word[i+1:]
    if kind == "duplicate":
        return word[:i] + word[i] + word[i:]
    if kind == "transposition":
        i = min(i, len(word)-2)
        return word[:i] + word[i+1] + word[i] + word[i+2:]
    if kind == "adjacent":
        row = next(row for row in ROWS if word[i] in row)
        pos = row.index(word[i])
        nearby = row[max(0,pos-1):pos] + row[pos+1:pos+2]
        return word[:i] + rng.choice(nearby) + word[i+1:]
    raise ValueError(kind)

def make_fixtures(words, previous, excluded, groups):
    if groups < 1:
        raise ValueError("groups must be positive")
    candidates = sorted((w for w in words if WORD.fullmatch(w) and w not in excluded and w in previous), key=stable_key)
    # Reserve all eligible target forms so clean/typo inputs never collide.
    # Real-word collisions outside this selected pool remain possible.
    if len(candidates) < groups * 2:
        raise ValueError("insufficient target words")
    used = set(excluded) | set(candidates)
    results = {"calibration": [], "evaluation": []}
    kinds = ("deletion", "duplicate", "transposition", "adjacent", "two-edit")
    for word in candidates:
        split = "calibration" if stable_key(word)[0] < 128 else "evaluation"
        rows = results[split]
        index = len(rows) // 2
        if index >= groups:
            continue
        kind = kinds[index % len(kinds)]
        rng = random.Random(int.from_bytes(stable_key(word), "big"))
        typed = None
        for _ in range(32):
            if kind == "two-edit":
                first = mutate(word, rng.choice(kinds[:4]), rng)
                if len(first) < 2:
                    continue
                trial = mutate(first, rng.choice(kinds[:4]), rng)
                expected = 2
            else:
                trial = mutate(word, kind, rng)
                expected = 1
            if WORD.fullmatch(trial) and trial not in used and distance(word, trial) == expected:
                typed = trial
                break
        if typed is None:
            continue
        used.add(typed)
        prefix = previous[word]
        rows.extend([
            {"id":f"{split}-{index}-clean","category":"clean-model-word","prefix":prefix,"typed":word,"intended":word},
            {"id":f"{split}-{index}-typo","category":kind,"prefix":prefix,"typed":typed,"intended":word}
        ])
        if all(len(v) == groups * 2 for v in results.values()):
            break
    if any(len(v) != groups * 2 for v in results.values()):
        raise ValueError("insufficient mutation coverage")
    return results

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--packs", required=True, type=Path)
    parser.add_argument("--exclude", required=True, nargs="+", type=Path)
    parser.add_argument("--groups", type=int, default=2000)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    words = lexical_words(args.packs / "aosp-en.tsv") & lexical_words(args.packs / "aosp-en-us.tsv")
    freq = {key for key, surface, count in auxiliary_rows(args.packs / "symspell-unigram.jsonl", "frequency")
            if key == surface and count > 0}
    words &= freq
    previous, best = {}, {}
    for key, surface, count in auxiliary_rows(args.packs / "symspell-bigram.jsonl", "context"):
        if key != surface or count <= 0:
            continue
        parts = key.split(" ")
        if len(parts) != 2 or parts[1] not in words or not re.fullmatch(r"[a-z]{1,32}", parts[0]):
            continue
        p, w = parts
        if w not in best or (-count, p) < best[w]:
            best[w], previous[w] = (-count,p),p
    excluded = set()
    for path in args.exclude:
        for row in json.loads(path.read_text()):
            excluded.update((row["typed"].lower(), row["intended"].lower()))
    results = make_fixtures(words, previous, excluded, args.groups)
    args.output.mkdir(parents=True, exist_ok=False)
    for split, rows in results.items():
        data = (json.dumps(rows, ensure_ascii=False, sort_keys=True, separators=(",",":")) + "\n").encode()
        (args.output / f"{split}.json").write_bytes(data)
        print(json.dumps({"split":split,"cases":len(rows),"sha256":hashlib.sha256(data).hexdigest(),"synthetic":True}))

if __name__ == "__main__":
    main()
