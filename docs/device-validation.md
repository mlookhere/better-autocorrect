# Native keyboard validation

## Build
On a Mac with Xcode 16+ and XcodeGen: run `xcodegen generate`, open BetterAutocorrect.xcodeproj, select the app target, choose a simulator and run. CI builds the unsigned simulator app and a separate unsigned Release iPhoneOS app. To install on iPhone, configure a valid development team/signing and install through Xcode or a signed TestFlight build. A Windows-only machine cannot directly compile/sign with Xcode.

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
- XCUITest runs the actual containing app on an available iOS 18+ iPhone simulator via Core CI's separate ios-practice-smoke job. It verifies literal practice input and the read-only comparison's disabled state, baseline result, unchanged typed token and reset. M10h (#98) adds the third host validation test for two ordinary fields, numeric input, dismissal and clear; require exactly three tests to pass, with no failures or skipped tests. See [host-trait-validation.md](host-trait-validation.md). Retain the result bundle and summary. Run locally with XcodeGen and `xcodebuild test -scheme BetterAutocorrect -destination 'platform=iOS Simulator,id=<UDID>' -only-testing:BetterAutocorrectUITests`.
- This does not activate or drive the third-party keyboard extension in Settings or another host. Simulator practice success cannot close #9 or prove document-proxy safety, device performance or release readiness. Existing core and extension build gates remain required.

## Unsigned device build handoff (M10j, #103)

Core CI retains its simulator build and separately builds the generic iOS device destination in Release configuration, with code signing disabled. The device app and embedded keyboard must have the expected bundle IDs, iPhoneOS platform metadata and arm64 binaries; the keyboard must still request no Full Access. The build prints Mach-O platform metadata for inspection. No team, certificate, provisioning profile, Apple login or device identifier is required for this compile check.

On push, download the `unsigned-iphoneos-handoff` artifact from the successful exact-commit Core CI run. It contains an app-bundle ZIP, `build-info.txt` (commit, Xcode/SDK, Release and signing-disabled status) and `SHA256SUMS`. Verify the SHA256 and expected commit before handing off the app to an authorized signing environment. This is not a signed IPA, cannot be installed as-is, and does not constitute a release or device validation. The upload contains only the built app and manifest/checksum; no research inputs, source archives or credentials. Artifact retention is seven days.

Use an authorized Mac/Xcode or an approved signing/distribution workflow to sign both the app and its nested keyboard extension with compatible identifiers and provisioning under the same team. Do not bypass signing or share Apple credentials in the repository. A signed build must be installed on a real iPhone and the synthetic #9 matrix executed; this compile gate cannot establish keyboard activation, host behavior or actual privacy. A Windows-only host can retrieve the artifact for handoff, but signing/installability is not guaranteed by the artifact.

## Physical feedback: input-mode recovery (#111)

With Better Autocorrect and the native Emoji keyboard enabled, test Notes and the ChatGPT composer using only synthetic text. Type `teh `, switch to Emoji, insert a single emoji, switch back, type a space and then `teh ` again. Repeat in an empty field and a field containing text. Record whether the suggestion bar shows a candidate, a context/host restriction status, or neither; whether correction actually occurs; and whether a newly typed word after a space recovers. Never infer the precise proxy values from a screenshot or record real messages. The new empty-field exception permits tracking the first literal letter when the previously empty host begins exposing known empty after-context; all replacement and undo verification stays unchanged.

Apple owns the native switcher below the keyboard on supported devices. Public extension APIs can advance to the next enabled input mode or show the system picker, not directly request Emoji. In Settings > General > Keyboard > Keyboards, keep Better Autocorrect and Emoji, optionally remove the ordinary Apple language keyboard if iOS permits it, and select Emoji through the system picker. The globe may remain, and secure/phone fields may still use the system keyboard. Do not remove a required switcher or add private API calls. Verify this two-keyboard setup physically before claiming native emoji behavior.
