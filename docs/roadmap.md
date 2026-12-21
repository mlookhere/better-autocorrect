# Living roadmap — Better Autocorrect

Control issue #6. This file describes durable priorities, not a claim that every item is implemented. Update it in milestone PRs; use GitHub issues as the source of current task state and CI as evidence.

## Operating model
- Read dev/main, control issue, active issues/PRs and exact-head CI before changes. Resume existing work; one issue / branch / PR into dev. Never merge red, pending or absent checks; keep main release-only.
- At milestone end record shipped scope, regression tests, metrics, decisions, remaining gaps and next highest-risk work. Reprioritize by severity: text corruption/privacy > install/build blockers > accuracy > responsiveness > parity > optional features.
- Automatic replacement is the primary product behavior; suggestions are the fallback for ambiguity and preserve remains the fallback for unsafe input. Evaluate experimental replacement offline first. No live automatic behavior expansion without independent held-out precision/recall and host-safety evidence. Scope changes and deferred work stay explicit.
- Native Swift/UIKit extension; SwiftUI containing app; pure Swift core. Offline baseline with no Full Access. No external runtime libraries unless evidence justifies them. XcodeGen is a build-time tool, not a runtime dependency. English QWERTY first; iOS 18 minimum provisional.

## Dependency-driven milestones
| ID | Deliverable | Exit criteria | State |
|---|---|---|---|
| M1 | Swift core, explicit typo map and intent protection | Exact-head core tests pass | Merged PR #3 |
| M1a | QWERTY weighted error cost | Cost tests and CI pass | Merged PR #5 |
| M2 | Native extension, practice app, safe text edits and undo | Core + simulator build; device smoke separately | Merged PR #7; device validation #9 pending |
| M3 | Evaluation harness and corpus governance | Versioned synthetic/clean/typo fixtures, disjoint train/calibration/test, metrics output and reproducible seeds | Merged PR #10; bootstrap fixture only |
| M4 | Licensed frequency lexicon and candidate index | Provenance/license manifest, bounded top-K retrieval; measure memory and p95; original always present | Acquisition merged PR #12; index/packs active |
| M5 | Probabilistic ranker | Weighted error cost + frequency + calibrated margin; protect clean words; held-out precision/recall gains | Planned |
| M6 | Context and segmentation | Compact n-grams, contractions, split/merge, real-word suggestions; test ambiguity and multilingual code-switch abstention | Planned |
| M7 | Android-style interaction and touch | Layout parity, shift/caps, long press/repeat delete, cursor, return traits, touch likelihood, accessible keyboard, device tests | Planned |
| M8 | Personal adaptation | Explicit positive/negative feedback, local protected vocabulary, bounded offsets/priors, reset/private controls; no raw history | Planned |
| M9 | Qwen offline teacher | Pinned model/license, synthetic or deliberately supplied examples, structured labels, human/held-out validation; compact data export | Planned |
| M10 | Performance and compatibility | Cold-start, memory, p95 latency, thermal/battery and host/device matrix; release regression gates | Planned |
| M11 | Optional research contribution | Separate consent, threat model, minimal non-text data or reviewed practice examples, retention/deletion and Apple review assessment; no automatic typed-message export | Optional, blocked on privacy design |
| M12 | Distribution and ongoing release | Signing, TestFlight, accessibility/privacy checks, store assets and rollback plan; measured comparison with Gboard and stock iOS | Planned |
| M13 | Multilingual/swipe | Language-specific corpora, layouts, segmentation and gesture decoding, separate per-language evaluation | Deferred until English baseline |

M3 and M4 may proceed independently of device signing after M2 CI. M7 can move earlier if device testing exposes blockers. M9 is a development pipeline, not a runtime dependency. See android-inspired-learning.md for the detailed privacy and AI architecture.

## Scorecard (targets, not measured)
- Maximize correct automatic replacement recall subject to precision >=98% and false replacement <=0.2 per 100 clean words. Report automatic coverage, wrong-typo replacements, unwanted clean suggestions, top-one/top-two/top-three assisted recall and abstentions. Two alternatives fit the current keyboard UI; do not treat top-three recall as displayed accuracy. Report sample size and uncertainty; a small fixture cannot establish release quality.
- Compare against prior release plus Gboard and stock iOS using identical controlled cases. Include fast taps, multiple typos, names, URLs, slang, punctuation and real-word errors.
- Report p50/p95 ranking latency; p95 <=20 ms on oldest supported physical device. Measure extension launch, peak memory, battery and thermal behavior separately; no fabricated budget.
- Zero automatic outbound typed text; no mandatory network/Full Access. Undo only when document and visible context still match.
- Every change has unit/fixture coverage; simulator builds must pass; device-only claims require recorded physical validation.
- Data/model packages versioned, bounded, licensed, validated and rollbackable; no downloaded executable code.

## Automatic-first audit priorities
- Full candidate set before ranking; bounded display results only afterward. Single-edit completeness is not completeness over all plausible corrections.
- Compare original and runner-up margins; use calibrated error/frequency/context evidence, dialect/explicit protection and correction rejection history. Never claim a raw score is a probability.
- Improve multi-edit retrieval, contractions and spacing, sentence context, and safe boundary commits. Evaluate rare valid terms, slang, identifiers, URLs, names, real-word errors, clean input and context truncation separately.
- Avoid auto replacement in unknown document state, mid-word edits or unsupported traits. Physical verification of nil/truncated proxy contexts and non-atomic deletion is required.

## Integrated research transition
- M6/M7 offline research components consolidated into dev through PR #52; phonetic PRs #48/#50 remain deferred. Contraction context gate rejected as an automatic default. M8a (#57) introduces a unified research facade and offline shadow comparison; no live expansion. Next: practice UI and host/device safety #9, independent calibration, bounded local adaptation and approved compact assets.

- M8b (#59): read-only containing-app comparison using authored artificial data; no acquired packs or live policy changes. Full research pack import and device validation remain separate.

- M8c (#61): stepwise verified host edits; non-atomic proxy limitation remains. M8d (#63): bounded, ephemeral negative feedback from verified Keep/Undo only. Persistent opt-in and UILexicon remain separate.

- M8e (#65): optional system supplementary lexicon, bounded input-only veto, session-scoped and no shortcut expansion. Native availability and lifecycle remain #9; persistent opt-in remains separate.

- M8f/M8g (#67/#69): deterministic ESDB protection candidate and native exact-membership loader; no production dictionary approval. M8h (#71): explicit local practice import, verified notice and hypothetical veto only; device verification and independent quality evidence still required.

## Current risks / decisions
- Apple proxy may return nil/truncated context; M2 abstains on unknown after-context. Check practical behavior on real devices before relaxing safeguards.
- Tiny hand-authored lexicon and heuristic weights do not establish production quality. No language model, touch adaptation or Qwen integration yet.
- Use the standard GitHub connector exclusively per owner request. Device signing requires owner-controlled Apple credentials; no signing secrets in repo.
- Main is not a release yet. Keep release scope narrow until metrics and device smoke pass.

## Update template
Date / issue / PR / head SHA; what changed; exact checks and measured metrics; regression evidence; decision or risk; next issue and rationale.
