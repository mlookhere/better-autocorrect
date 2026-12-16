# Better Autocorrect: engineering direction

## Source and boundaries
The supplied Apple HTML snapshot is a JavaScript shell pointing to the complete [Markdown article](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard.md). Apple's [text interactions](https://developer.apple.com/documentation/uikit/handling-text-interactions-in-custom-keyboards), [interface configuration](https://developer.apple.com/documentation/uikit/configuring-a-custom-keyboard-interface), and [open access](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard) documentation define the extension boundary.

Native UIKit UIInputViewController, UITextDocumentProxy, a containing app and keyboard extension target. RequestsOpenAccess=false by default. No network, keystroke telemetry, or server dependency. Secure fields and hosts that disallow extensions use the system keyboard. Context is limited to what the proxy exposes.

## Delivery order
1. Pure Swift decision engine, conservative reviewed typo table, bounded edit suggestions, fixtures and CI. English ASCII only; iOS 18+ provisional compatibility floor.
2. Containing app and keyboard extension: adaptive QWERTY, shift, symbols, space, backspace, return, globe using handleInputModeList and needsInputModeSwitchKey, input traits and accessible controls. Guard replacement against stale context, selection, midword edits, non-prose fields and missing context. Explicit undo must only reverse a verified latest correction.
3. Licensed and versioned dictionary/frequency corpus; indexed candidate retrieval, weighted keyboard-adjacency and transpositions, apostrophes and Unicode tokenization. Separate language-specific components only when needed.
4. Contextual ranking using local n-grams, calibrated abstention, real-word errors as suggestions initially. No large model until benchmark shows benefit within extension resource budgets.
5. User-controlled protected terms, opt-in local learning and reset, rejection feedback. Investigate sandbox persistence before enabling shared app settings.
6. Interaction parity and quality: key hit testing, repeat deletion, capitalization, punctuation, cursor gestures, accessibility, landscape/iPad. Validate across host apps and devices.
7. Offline benchmark and release: false-positive rate on clean text, correction precision/recall, undo rate in opt-in controlled testing, top-three recall, p50/p95 latency, cold start and peak memory. Compare on a held-out corpus against the initial engine and stock iOS keyboard where reproducible.

## Current limitations
The bootstrap dictionary is tiny, manually authored and not a representative English lexicon. Unknown tokens may get suggestions; only explicitly reviewed lowercase typo pairs can auto-replace. No contextual model or learning yet. Linear lookup is intentionally temporary. The package is not a working iOS keyboard extension until integrated. No full-access, cloud AI, accounts, or translation in scope.
