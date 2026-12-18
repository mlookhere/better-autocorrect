"""Build a small transient attestation/guard snapshot from pinned research packs."""
import argparse
import json
from pathlib import Path
import re

CONTRACTION = re.compile(r"[a-z]+\'[a-z]+\Z")
DIALECTS = ("en_US", "en_GB-ise", "en_CA", "en_AU")

def auxiliary(path, role, source):
    with path.open(encoding="utf-8") as stream:
        header = json.loads(next(stream))
        if (header.get("schema") != 1 or header.get("research_only") is not True
                or header.get("role") != role or header.get("source") != source):
            raise ValueError("unexpected auxiliary pack")
        yield from (json.loads(line) for line in stream)

def prepare(packs, lexical, domain, fixtures, reviewed):
    wanted = {r["typed"].lower() for r in fixtures} | {s.replace("'", "") for s in reviewed}
    if not all(CONTRACTION.fullmatch(s) for s in reviewed):
        raise ValueError("invalid reviewed targets")
    attested = set()
    protected = wanted.intersection(domain.read_text().split())
    known = set()
    with lexical.open(encoding="utf-8") as stream:
        if next(stream).strip() != "# better-autocorrect-lexicon-v1 research-only":
            raise ValueError("unexpected lexical pack")
        for line in stream:
            word = line.split("\t", 1)[0]
            if word in wanted:
                known.add(word)
    for key, surface, variant, phones in auxiliary(packs/"cmudict.jsonl", "phonetics", "cmudict"):
        if key == surface.lower() and key in reviewed:
            attested.add(key)
    for locale in DIALECTS:
        name = "scowl-"+locale
        for key, surface, valid in auxiliary(packs/(name+".jsonl"), "spelling", name):
            if not valid:
                continue
            if key == surface.lower() and key in reviewed:
                attested.add(key)
            # Exact lowercase spelling forms protect originals, not case-folded names.
            if key == surface and key in wanted:
                protected.add(key)
    # Extract only exact lowercase pairs for reviewed forms and their targets.
    # No fabricated counts, no backoff from a different preceding word.
    pairs = set()
    by_original = {target.replace("'", ""): target for target in reviewed}
    for fixture in fixtures:
        previous = fixture.get("previous")
        original = fixture["typed"].lower()
        if isinstance(previous, str) and re.fullmatch(r"[a-z]{1,32}", previous) and original in by_original:
            pairs.update((previous + " " + original, previous + " " + by_original[original]))
    counts = {}
    if pairs:
        for key, surface, count in auxiliary(packs/"symspell-bigram.jsonl", "context", "symspell-bigram"):
            if key == surface and key in pairs:
                if type(count) is not int or not 0 <= count <= 2**64-1 or key in counts:
                    raise ValueError("invalid or duplicate context count")
                counts[key] = count
    return {"attested":sorted(attested),"known":sorted(known),"protected":sorted(protected),"fixtures":fixtures,
            "contextCounts":counts,"requestedContextPairs":len(pairs)}

def main():
    p = argparse.ArgumentParser()
    for name in ("packs","lexical","domain","fixtures","reviewed","output"):
        p.add_argument("--"+name, required=True, type=Path)
    a = p.parse_args()
    fixtures = json.loads(a.fixtures.read_text())
    reviewed = set(json.loads(a.reviewed.read_text()))
    result = prepare(a.packs,a.lexical,a.domain,fixtures,reviewed)
    a.output.write_text(json.dumps(result,sort_keys=True)+"\n")

if __name__ == "__main__":
    main()
