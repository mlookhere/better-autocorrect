"""One-sided exact binomial bounds; descriptive only for synthetic fixtures."""
import argparse
import json
import math
from pathlib import Path

ALPHA = 0.05

def upper_bound(errors, total):
    if not 0 <= errors <= total or total <= 0:
        raise ValueError("invalid binomial counts")
    if errors == total:
        return 1.0
    if errors == 0:
        return -math.expm1(math.log(ALPHA) / total)
    # Solve P(X <= errors | p) = alpha via stable log-sum-exp.
    terms = [math.lgamma(total+1)-math.lgamma(k+1)-math.lgamma(total-k+1)
             for k in range(errors+1)]
    def cdf(p):
        a,b = math.log(p),math.log1p(-p)
        logs = [value+k*a+(total-k)*b for k,value in enumerate(terms)]
        maximum = max(logs)
        return math.exp(maximum)*sum(math.exp(v-maximum) for v in logs)
    lo,hi = 0.0,1.0
    for _ in range(56):
        mid = (lo+hi)/2
        if cdf(mid) > ALPHA:
            lo = mid
        else:
            hi = mid
    return hi

def summarize(counts):
    n,correct,clean,false = (counts[k] for k in
        ("replacements","correctReplacements","clean","falseCleanReplacements"))
    typos,wrong = counts["typos"],counts["wrongTypoReplacements"]
    if any(type(v) is not int or v < 0 for v in (n,correct,clean,false,typos,wrong)) or (
        n != correct+false+wrong or correct+wrong > typos or false > clean or
        counts["total"] != clean+typos):
        raise ValueError("inconsistent metrics")
    lower = 1-upper_bound(n-correct,n) if n else None
    upper = upper_bound(false,clean) if clean else None
    return {"automatic_precision":correct/n if n else None,
            "automatic_recall":correct/typos if typos else None,
            "precision_lower_95":lower,"false_clean_upper_95":upper,
            "observed_false_clean_rate":false/clean if clean else None,
            "statistical_thresholds_met":lower is not None and upper is not None and lower >= .98 and upper <= .002,
            "release_ready":False,"reason":"synthetic model-derived fixtures are not independent human validation"}

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("reports",nargs="+",type=Path)
    args=parser.parse_args()
    reports=[]
    for path in args.reports:
        data=json.loads(path.read_text())
        reports.append({"file":path.name,"pack":data["pack"],"fixtureCount":data["fixtureCount"],
                        "outcomes":[{"mode":x["mode"],**summarize(x["counts"])} for x in data["outcomes"]]})
    print(json.dumps({"schema":1,"one_sided_confidence":.95,"synthetic":True,"reports":reports},indent=2,sort_keys=True))

if __name__=="__main__":
    main()
