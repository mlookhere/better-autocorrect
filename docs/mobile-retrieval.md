# Train-only mobile candidate retrieval (M11a)

Research issue #106; no production policy or new runtime dependency.

## Question

Does the existing bounded two-edit trie recover additional intended words on
eligible mobile typing events relative to the complete one-edit index? This is
a candidate-coverage study, not an automatic correction accuracy study.

## Fixed protocol

- Reuse the previously verified selective ITE acquisition and participant split.
  The existing held-out benchmark remains unchanged. Only eligible lowercase
  ASCII AC train events enter the new sample: typed length 3–32, intended
  length 1–32. Deterministic SHA-256 eligible ordinal priority selects at most
  4,096 events, retaining duplicates and clean/guarded events.
- Both searches use identical AOSP EN or EN-US entries with SymSpell counts.
  The existing known-original and four SCOWL/domain protection guards apply
  before either search. Compare complete one-edit lookup with the bounded
  OSA two-edit trie (50,000 visited nodes, 1,024 matches).
- Partition all sampled events into clean, guarded error, absent intended word,
  outside OSA radius, or within radius. Within radius, distinguish complete
  both/two-only and four incomplete observed-hit combinations. Incomplete
  no-hit is unknown, not evidence of absence. Complete hits and candidate
  subset invariants are checked against an independent OSA reference.
- Report aggregate category partitions, completion, build latency, p50/p95
  search latency, candidate counts and probes/nodes. Category is retrospective
  and never conditions retrieval. Timings are runner-dependent, not iPhone
  performance measurements. All category and global totals reconcile.

## Evidence and limits

Synthetic sampler/accounting/comparator tests plus an end-to-end CLI fixture
exercise real pack parsers, both guards, invalid input, cap and redacted errors.
The smoke test also runs two synthetic lexicons on the same eight events and
passes the actual Swift JSON reports to the Python summary, checking different
hit totals with identical category composition. A second paired fixture compares
a dense 244,904-entry synthetic dictionary with a sparse four-entry dictionary
on nine identical events. It verifies that a real exhausted match budget leaves
one unresolved within-radius target, not a confirmed miss, and that the upper
bound agrees with the complete sparse search. Neither fixture estimates accuracy.
An exhaustive synthetic oracle additionally compares complete candidate sets
for 355 queries against 363 dictionary entries (128,865 query/word pairs),
and verifies visit and match budget behavior. This does not measure real
lexicon completeness under the production-sized bounded search.
The selective workflow requires both English reports to match the sample count
and retrospective category composition. This is an aggregate consistency check,
not proof of individual event identity. The summary gives observed one-edit and
two-edit hits, additional and lost observed hits, and the within-radius upper
bound (observed two-edit hits plus unresolved within-radius events). These are
counts, not automatic-correction accuracy or statistical confidence intervals;
use all error events as the common denominator, with no rate for zero errors.

Only aggregate reports are retained, transient word fixtures are removed even
on failure. Existing ranker/compact-veto evaluation and source verification
remain required. No raw data redistribution or live correction changes.

No result from this reused training cohort establishes independent accuracy,
release readiness, calibrated automatic replacement, or superiority to Gboard.
Do not select thresholds on the existing held-out cohort. Independent human
evidence and physical host-safety validation remain release prerequisites.
