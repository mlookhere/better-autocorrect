import SwiftUI

@main
struct BetterAutocorrectApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Form {
                    Section("Enable the keyboard") {
                        Text("Settings → General → Keyboard → Keyboards → Add New Keyboard → Better Autocorrect.")
                        Text("Use the globe key to switch keyboards. Full Access is not required.")
                    }
                    Section("Practice") {
                        PracticeField()
                    }
                    PracticeComparisonView()
                    CompactProtectionPracticeView()
                    Section("Privacy") {
                        Text("This preview processes input on-device. No network requests, accounts, or typing history.")
                        Text("Optional iOS vocabulary protection uses system-supplied input words, which may include names and shortcut triggers. It only prevents corrections, never expands shortcuts. Enable or clear it in the idle suggestion bar; it resets when the document or keyboard session changes.")
                    }
                    Section("Development preview") {
                        #if BETTER_EXPERIMENTAL_AUTOCORRECT
                        Text("Private test build. Expanded offline automatic correction, spelling suggestions and next-word predictions. Corrections may be incorrect; use Undo or Keep to preserve your original word.")
                        Text("Test with Apple English (US) removed and Full Access off. The keyboard status should show Trial auto and Bundled.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        #else
                        Text("English QWERTY with offline spelling and next-word suggestions. Automatic replacements remain limited to the reviewed baseline.")
                        #endif
                        NavigationLink("Host safety validation") { HostTraitValidationView() }
                            .accessibilityIdentifier("host.open")
                    }
                }
                .navigationTitle("Better Autocorrect")
            }
        }
    }
}

private struct PracticeField: View {
    @State private var text = ""
    var body: some View {
        TextEditor(text: $text)
            .frame(minHeight: 130)
            .accessibilityLabel("Practice typing")
            .accessibilityIdentifier("practice.editor")
    }
}
