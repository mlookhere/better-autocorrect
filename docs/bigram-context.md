# M6a — Bounded bigram evidence

Issue #21. Pure Swift research primitive for the separately compiled SymSpell bigram pack. Exact lowercase ASCII pair keys, strict source/version and row validation, duplicate rejection, bounded input, deterministic totals and UInt64 counts. Neither raw AOSP ordinals nor other frequency scales are mixed in.

For an observed positive-count pair, estimate conditional evidence with count c, observed outgoing count sum C and a compatible unigram prior p: (c + 100p)/(C + 100). Return the positive log-lift relative to p, capped at 4. The source is pruned, not a complete conditional distribution. Missing/unknown/invalid context and absent pairs contribute zero; do not penalize a candidate solely for absence. The backoff weight and cap are experimental hypotheses. No inference of user intent from private data.

No keyboard integration, no automatic correction, no data bundled. Next: load actual pack in the existing research evaluator after dependencies merge, report accepted pairs, memory, latency and context gains on a new versioned independent sentence corpus. Compare context and no-context variants, including valid real-word errors, dialects, protected terms, truncated context and false suggestions. Preserve original candidates and do not use these scores to authorize automatic replacements without calibration.
