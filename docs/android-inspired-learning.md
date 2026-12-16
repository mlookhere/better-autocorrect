# RFC: Android-inspired keyboard intelligence

Status: proposed architecture; only the bounded keyboard error cost primitive is implemented in this change. Gboard is the behavioral benchmark, not an available source implementation.

## References
- AOSP LatinIME source: https://android.googlesource.com/platform/packages/inputmethods/LatinIME/
- AOSP autocorrection threshold: https://android.googlesource.com/platform/packages/inputmethods/LatinIME/+/refs/heads/main/java/src/com/android/inputmethod/latin/utils/AutoCorrectionUtils.java
- Google Research: https://research.google/blog/improving-gboard-language-models-via-private-federated-analytics/
- Apple custom keyboard: https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard
- Apple open access: https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard
- Apple review guidelines 4.4.1, 2.5.14, 5.1: https://developer.apple.com/app-store/review/guidelines/
- Qwen models: https://github.com/QwenLM/Qwen3.8

## Runtime
1. Capture transient key position in normalized keyboard coordinates; model likely keys, not just the nearest key. No raw touch traces retained by default.
2. Retrieve bounded candidates from a licensed indexed lexicon with word frequencies, weighted edits, split/merge and contractions. Include original text and protected words. This PR adds a restricted Damerau-Levenshtein/OSA cost primitive with provisional costs, not a full decoder.
3. Score candidate likelihood with log P(touch/input | candidate), log P(candidate | context), and a bounded personal prior. Avoid double-counting correlated features; learn weights from held-out examples. Start with compact n-grams, consider a tiny distilled model only if it wins benchmarks.
4. Compare top candidate with original and runner-up; abstain on weak confidence, valid-word ambiguity, uncertain context, sensitive traits, names, identifiers and protected terms. Preserve case and punctuation. Space/return/punctuation commit must check live document context; do not overwrite a changed cursor or selected text.
5. Explicit suggestion selection or immediate undo is stronger feedback than an unobserved correction; silence is not ground truth. Reversible correction, visible original, adjustable aggressiveness and no forced profanity censorship.

## Personal adaptation and optional AI
- Default: offline keyboard; no outbound connections, accounts, telemetry or full access. Explicit user-controlled learning in the extension sandbox, with reset; avoid recording typed sentences or raw touch sequences. Respect host input traits, private/incognito control and unsupported contexts. Persistent learning needs clear disclosure/consent; do not assume every host exposes private-field state.
- Learn bounded per-key offset/variance and correction preferences from strong feedback, with minimum counts, shrinkage to population baseline and decay. Keep protected vocabulary local. Cap storage and validate resets, private mode and revocation.
- Qwen is a teacher, not a per-keystroke dependency. Start with synthetic errors, licensed corpora and examples explicitly entered in the containing app's practice/feedback UI. On a developer-owned offline machine, run a pinned local model (candidate Qwen3.5 0.8B/2B/4B, compare quality and runtime); output a strict candidate-label schema, not arbitrary executable rules. No remote ingestion of keyboard messages or background keystroke logging. Teacher guesses are not ground truth.
- Optional research export: separate opt-in in containing app, preview exactly what is exported, only user-entered examples explicitly selected for export or coarse non-text metrics from the practice UI. No automatic upload from keyboard, identifiers, host app names, typed text history, raw timestamps or touch logs. Do not call simple aggregation anonymous. No telemetry implementation until threat model, retention, deletion, consent, review and tests are complete.
- Future population learning is a separate review-gated research item: consider clipped/noised updates, secure aggregation and measured differential privacy; never treat hashing or an opt-in switch as sufficient privacy. No central training on private messages. Confirm App Review compatibility before shipping.
- Containing app may distribute validated read-only assets through app group where supported; keyboard without Full Access has read-only shared-container access per current Apple docs, not a write channel back to the app. Verify on physical device. No requirement to grant Full Access for normal operation.
- Train or tune compact ranker and typo priors offline. Validate schema, bounds, versions, licensing and held-out results, package signed data (not downloaded executable code), staged rollout, local fallback and rollback. Only ship when better than previous version on quality, safety and performance.

## Evaluation (proposed gates, not results)
Use separate training/calibration/held-out sets and compare identical test cases to baseline and Gboard on Android via controlled manual/device trials. Include clean prose, conversational slang, names, accents, real-word errors, fast typing, missing spaces, punctuation, URLs and code. Measure correction precision and recall, false corrections per 100 clean words, top-3 recall, undo rate (consented practice), word/character error rate, per-language results, p95 latency and peak memory. Initial targets: >=98% precision for automatic replacements on held-out typo corpus, <=0.2 false corrections/100 clean words, improve recall over baseline without degrading precision, p95 <=20 ms for candidate ranking on oldest supported physical device. Calibrate against representative data; do not claim superiority until measured. Memory cap determined by device tests; no Qwen inside extension by default.

## Order
- M2 native keyboard safe input integration continues in issue #2.
- Weighted candidate search and licensed indexed frequency lexicon; benchmark harness.
- Touch model and context ranker; calibrated decisions and split/merge.
- Local personalization and explicit feedback.
- Qwen synthetic teacher prototype, compact model export and evaluation.
- Optional privacy-preserving learning review only after core quality is proven.
