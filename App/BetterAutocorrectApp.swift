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
                    Section("Privacy") {
                        Text("This preview processes input on-device. No network requests, accounts, or typing history.")
                    }
                    Section("Development preview") {
                        Text("English QWERTY and conservative spelling only. Context ranking is available only in the authored research demo; live keyboard behavior is unchanged.")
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
    }
}
