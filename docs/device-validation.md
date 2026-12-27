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
- Known preview limitations: unproven nil after-context blocks replacement; a confirmed document end can be retained only across exact keyboard-owned mutations. Device testing must determine practical impact. No long-press delete, smart caps, swipe, touch-offset model, accent picker, contextual ranker, persistence or telemetry. Numeric/symbol layout is provisional; host return-key labels and sizing need parity.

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

## Physical acceptance: native and expanded typing assistance (#114, #115)

Run on the signed exact-commit build after the required CI succeeds. Record the build SHA, iPhone model, iOS version, host, and pass/fail/blocked per case. Use only synthetic input in a fresh field; do not record real messages, personal dictionary entries, or proxy text. Native suggestions vary by OS language and version; a missing candidate is a usability observation, not by itself an unsafe edit.

| Case | Action | Expected |
|---|---|---|
| Reviewed automatic | Type `teh ` without selecting an alternative | Known eligible word end: `the `; Undo restores `teh ` exactly. Build 4: unproven unknown suffix blocks replacement. Build 5: verified visible pre-cursor word may be replaced at the user's delimiter without assuming a document end. |
| Native spelling | Type `recve`; inspect offers and tap an offered spelling if available | At most two alternatives beside Keep; selection at a verified word end inserts the selected spelling plus a space. Without a tap, no new automatic replacement. |
| Prefix completion | Type `hel`; select an offered completion if available | Selected completion plus a space; no implicit completion on ordinary Space. |
| Expanded spelling (#115) | Type `definately`; inspect and select an offered candidate | Tap-only unless the existing reviewed baseline independently authorizes replacement. Do not infer candidate source from the visible label. |
| Next word (#115) | In an eligible empty field type `I `; tap an offered continuation if available | Inserts the displayed lowercase word and one trailing space; no preceding text deletion or automatic insertion. |
| Stale offer | Move the cursor or change selection/document before selecting a formerly displayed alternative | Stale candidate must not edit the new location. |
| Unknown suffix | Repeat spelling and prefix cases in a host showing unavailable cursor context | Build 5: visible pre-cursor assistance can work even when the suffix is nil. Missing before-context or a visible nonboundary suffix remains read-only. Never delete to the right. |
| Keep and Undo | Keep a misspelling with an offered alternative, or undo a verified correction; type that spelling again | Session-local protection, no new automatic correction or spelling offers for the protected token. Switch documents or reappear and retest reset. |
| Restricted field | Repeat in URL/email/numeric, secure, or explicitly autocorrection-disabled fields | No correction or next-word edit. System keyboard substitution in secure fields is expected. |
| Layout and lifecycle | Switch to Emoji and back; rotate; leave and return to host | No stale candidate or undo receipt; literal input remains usable. |
| Offline | Repeat applicable cases with network disabled and Full Access off | No mandatory network or Full Access; missing resource load falls back to reviewed baseline/native assistance. |

Use Notes and the ChatGPT composer at minimum. Separately record visible context-blocked cases and unavailable native offers instead of counting them as successful corrections. Simulator practice-app tests do not substitute for this matrix. Expanded automatic approval still requires independent all-word accuracy evidence; this is a host-safety and usability check only.

## Physical failure recovery (0.1.1)

Owner reported installed keyboard accepts letters and emoji but no visible assistance or corrections. The earlier containing-app simulator tests did not activate the extension. On an actual ordinary text field, type `teh`, `hel` and `recve` individually with no Full Access. Record whether the bar shows the typed word, a candidate, a Preview label or a field/context restriction; then press Space and separately attempt an enabled candidate. Repeat in Notes and ChatGPT, after emoji switching, after Delete, and after cursor movement. A read-only Preview is not a working replacement. Do not count it as automatic or tap-edit success. Delayed literal observations may recover edit tracking only when the existing exact snapshot checks pass; missing suffix remains non-destructive. A separate host-owned composition design is needed if nil suffix remains the ordinary-host blocker. Build 2 is a diagnostic and partial recovery, not proof that the physical failure is fixed.

## Build 4: functional recovery

Build 3 failed actual owner testing: no typing assistance and one-tap native emoji switching regressed. Build 4 retains a known document end only when anchored by an explicitly empty suffix or a genuinely empty field, and checks every keyboard-owned insertion/deletion against the expected visible prefix and document identity. Unknown existing context alone does not authorize edits. An unexpected prefix, nonempty suffix, selection, document or trait change invalidates the evidence. The original TrackedWord, VerifiedHostEdit and correction policy remain required. The visible snapshot cannot prove invisible changes that a host does not report; test cursor moves, truncated context and switching before release. Start in a genuinely empty Notes field and type `teh `, undo, `hel` and tap a completion, `I ` and tap a prediction, then repeat in ChatGPT. Test existing text with unknown context separately. On devices where iOS supplies the system switcher, the new dedicated in-keyboard ☺ key calls advanceToNextInputMode on tap; the system chooses the next enabled keyboard. Enable only Better Autocorrect and Emoji where possible. Native picker behavior and emoji availability remain OS-controlled.


## Build 5: pre-cursor typing integration

The owner reports repeated physical failure despite passing isolated tests. Build 5 replaces the active controller's dependency on TrackedWord, PendingLetter and VerifiedDocumentEnd with PrefixWord and PrefixEdit. Historical safeguards and tests remain available for comparison; the new path does not claim nil means an empty suffix. It reads the bounded visible ASCII word before the cursor at the time of a keypress or candidate tap. It refuses a visible nonboundary suffix, selection, protected/restricted fields and stale document/prefix. On Space or another supported separator it uses only the reviewed automatic decision; selectable suggestions use the existing baseline/expanded/native candidate sources. Completion and predictions are insertion-only when possible. If the expanded corpus is not ready, a small hand-authored next-word fallback supports common starters. Unknown after-context permits a pre-cursor edit (an intentional change of edit authorization), never a right-side delete. One bounded batch tolerates stale intermediate observations, verifies the resulting visible prefix, and never retries or adds a second separator after mutation. An unobservable cursor/host change or failed host operation can still interrupt an edit; these calls are not atomic. Undo and negative feedback require confirmed results. No new automatic mappings or remote services. Sources: Apple UIKit handling-text-interactions-in-custom-keyboards; KeyboardKit 8.6 pre-cursor autocomplete notes and proxy utilities; ansonl/ios-uitextchecker-autocorrect space-triggered integration. No external code imported.

On a signed physical device, open an existing ordinary Notes paragraph and type `teh `; verify `the ` then Undo. Type `hel`, tap a displayed completion, then type `I ` in a fresh field and select a prediction. Repeat in ChatGPT, after cursor movement, and with the ordinary and restricted host fields. Confirm an active suggestion bar labelled Better Autocorrect 0.1.4 when idle. A native keyboard typing literal text, app-only comparison, or read-only preview is not a pass. This build has not yet been physically validated.
