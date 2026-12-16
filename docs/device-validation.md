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
