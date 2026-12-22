# Native keyboard validation

## Build
On a Mac with Xcode 16+ and XcodeGen: run `xcodegen generate`, open BetterAutocorrect.xcodeproj, select the app target, choose a simulator and run. CI builds the unsigned simulator app. To install on iPhone, configure a valid development team/signing and install through Xcode or a signed TestFlight build. A Windows-only machine cannot directly compile/sign with Xcode.

## Manual smoke checklist (not executed by CI)
- Enable keyboard in Settings > General > Keyboard > Keyboards; switch using globe; verify long-press picker and no Full Access.
- Type letters, shift, symbols, space, delete and return in the practice field, Notes, Messages, Safari, and third-party apps.
- Confirm correction of reviewed typos where the host provides known context; confirm original button inserts literal text; undo restores exact original.
- Verify nil/truncated context, selected text, cursor moved, document switch, midword, URL/email/numeric fields, host autocorrection disabled, and secure fields do not trigger unsafe replacements.
- Check landscape/iPad, dark mode, large text, VoiceOver, layout and extension cold start.
- Record failures with host/OS version and synthetic repro only. Never capture real messages.
- Known preview limitations: nil after-context deliberately blocks replacement; device testing must determine practical impact. No long-press delete, smart caps, swipe, touch-offset model, accent picker, contextual ranker, persistence or telemetry. Numeric/symbol layout is provisional; host return-key labels and sizing need parity.

## Non-atomic edit interruption (M8c, #61)
- Correction and undo revalidate the exact visible document before each mutation and verify the expected prefix after each deletion and final insertion. If the host changes identity, selection, traits or context, or does not perform the expected edit, stop. No subsequent correction insertion, fallback separator or speculative rollback after an attempted edit. No receipt for an unverified correction. The suggestion bar warns the user to check text until the next literal input or keyboard appearance.
- Reproduce at the beginning of an empty field, with suffix text after the cursor, in long/truncated contexts, with smart punctuation, and during host changes. Record whether an interrupted operation leaves partial text and whether the warning appears. The proxy has no atomic replacement or guaranteed rollback; partial loss is possible before interruption is detected. Exact snapshots reduce further mutations but cannot prove invisible state or prevent a race inside a proxy call. Do not relax guards or close #9 based on simulated tests.

## Session vocabulary (M8d, #63)
- Execute the synthetic Keep/Undo and reset matrix in docs/session-vocabulary.md. Verify protection is limited to the current document and keyboard appearance; no learning from ordinary typing, failed mutations or disallowed traits. Confirm no stored vocabulary after extension restart. Physical validation remains open.

## Optional iOS vocabulary (M8e, #65)
- Follow docs/supplementary-vocabulary.md using synthetic shortcut triggers only. Verify explicit opt-in, veto-only behavior, clear and document/lifecycle resets, late-response rejection, no Full Access and unchanged unrelated decisions. Do not record real system vocabulary. Device gate #9 remains open.

## Compact vocabulary practice import (M8h, #71)
- Follow docs/compact-practice-import.md using the exact generated compiler folder. Validate picker, full notice, invalid/tampered files, reset and scene lifecycle, read-only comparison and unchanged keyboard. Record memory and latency on the device without real messages. #9 remains open.

## Automated containing-app smoke (M10g, #96)
- XCUITest runs the actual containing app on an available iOS 18+ iPhone simulator via Core CI's separate ios-practice-smoke job. It verifies literal practice input and the read-only comparison's disabled state, baseline result, unchanged typed token and reset. Require both tests to pass, with no skipped tests; retain the result bundle and summary. Run locally with XcodeGen and `xcodebuild test -scheme BetterAutocorrect -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:BetterAutocorrectUITests`.
- This does not activate or drive the third-party keyboard extension in Settings or another host. Simulator practice success cannot close #9 or prove document-proxy safety, device performance or release readiness. Existing core and extension build gates remain required.
