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
                    Section("Privacy") {
                        Text("This preview processes input on-device. No network requests, accounts, or typing history.")
                    }
                    Section("Development preview") {
                        Text("English QWERTY and conservative spelling only. Context ranking and learning are not yet enabled.")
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
