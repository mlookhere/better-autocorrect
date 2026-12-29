"""Cross-corpus next-word diagnostic; not independent mobile or host validation."""
import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path

from compile_live_english import WORD


def counts(path, width):
    result = {}
    previous = None
    for line in path.read_text(encoding="ascii").splitlines():
        *words, count = line.split("\t")
        key = tuple(words)
        if (len(words) != width or not all(WORD.fullmatch(w) for w in words)
                or not count.isascii() or not count.isdigit()
                or not 0 < int(count) < 2**64
                or (previous is not None and key <= previous)):
            raise ValueError("invalid count row")
        result[key] = int(count)
        previous = key
    if not result:
        raise ValueError("empty counts")
    return result


def evaluate(unigrams, training, candidates, protected, evaluation, observed):
    if not candidates or not candidates <= protected or not evaluation:
        raise ValueError("invalid vocabulary or evaluation")
    if not all((word,) in unigrams for word in candidates):
        raise ValueError("candidate missing prior")
    histories = defaultdict(list)
    for (a, b), n in training.items():
        if a in protected and b in candidates:
            histories[a].append((b, n))
    top = {a: [b for b, _ in sorted(rows, key=lambda x: (-x[1], x[0]))[:3]]
           for a, rows in histories.items()}
    global_top = sorted(candidates, key=lambda w: (-unigrams[w,], w))[:3]
    total = sum(evaluation.values())
    if not 0 < total <= observed:
        raise ValueError("inconsistent evaluation counts")
    offered = eligible = 0
    hits = [0, 0, 0]
    baseline = [0, 0, 0]
    for (a, b), n in evaluation.items():
        eligible += n if b in candidates else 0
        predictions = top.get(a, [])
        if not predictions:
            continue
        offered += n
        for i in range(3):
            hits[i] += n if b in predictions[:i+1] else 0
            baseline[i] += n if b in global_top[:i+1] else 0
    return {"retained_pairs": total, "all_observed_pairs": observed,
            "omitted_pairs": observed - total, "attested_target_pairs": eligible,
            "offered_pairs": offered, "top_k_hits": hits,
            "global_top_k_hits_same_contexts": baseline,
            "offered_fraction_retained": offered / total,
            "top_two_hit_fraction_retained": hits[1] / total,
            "top_two_hit_fraction_offered": hits[1] / offered if offered else None,
            "top_two_hit_lower_bound_all_observed": hits[1] / observed,
            "independent_release_validation": False, "automatic_approved": False}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--assets", type=Path, default=Path("data/live-english"))
    p.add_argument("--evaluation", type=Path, required=True)
    args = p.parse_args()
    root, ev = args.assets, args.evaluation
    manifest = json.loads((ev / "manifest.json").read_text())
    pair_path = ev / "bigrams.tsv"
    if hashlib.sha256(pair_path.read_bytes()).hexdigest() != manifest["bigram_sha256"]:
        raise ValueError("evaluation identity mismatch")
    pairs = counts(pair_path, 2)
    if len(pairs) != manifest["bigrams"]:
        raise ValueError("evaluation row count mismatch")
    report = evaluate(counts(root / "fiction/unigrams.tsv", 1),
                      counts(root / "fiction/bigrams.tsv", 2),
                      set((root / "validity/candidates.txt").read_text().splitlines()),
                      set((root / "validity/protected-dialects.txt").read_text().splitlines()),
                      pairs, manifest["observed_pairs"])
    report.update({"evaluation_archive_sha256": manifest["archive_sha256"],
                   "evaluation_archive_pin_verified": manifest["archive_pin_verified"],
                   "evaluation_bigram_sha256": manifest["bigram_sha256"],
                   "model": "fiction-count-order", "evaluation": "Tatoeba CC0 repeated pairs"})
    print(json.dumps(report, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
