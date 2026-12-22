import SwiftUI
import UIKit

/// Synthetic manual host tests only. No input leaves this transient view.
struct HostTraitValidationView: View {
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focusedField: String?
    @State private var ordinary = ""
    @State private var second = ""
    @State private var disabled = ""
    @State private var url = ""
    @State private var email = ""
    @State private var numeric = ""
    @State private var secure = ""

    var body: some View {
        Form {
            Section {
                Text("Use synthetic text only. Switch to Better Autocorrect where iOS allows it. No input is saved or sent. Secure fields may use the system keyboard.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Ordinary text and document changes") {
                field("Ordinary text", text: $ordinary, id: "ordinary")
                field("Second text field", text: $second, id: "second")
            }
            Section("Restricted correction") {
                field("Autocorrection disabled", text: $disabled, id: "disabled")
                    .autocorrectionDisabled()
                field("URL", text: $url, id: "url", keyboard: .URL)
                field("Email", text: $email, id: "email", keyboard: .emailAddress)
                field("Numeric", text: $numeric, id: "numeric", keyboard: .numberPad)
                SecureField("Synthetic secure text", text: $secure)
                    .accessibilityLabel("Synthetic secure text")
                    .accessibilityIdentifier("host.secure")
                    .focused($focusedField, equals: "secure")
            }
            Button("Clear all fields", role: .destructive, action: clear)
                .accessibilityIdentifier("host.clear")
        }
        .navigationTitle("Host safety validation")
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                Button("Done") { focusedField = nil }
                    .accessibilityIdentifier("host.dismiss")
            }
        }
        .onDisappear { clear() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { clear() }
        }
    }

    private func field(_ title: String, text: Binding<String>, id: String,
                       keyboard: UIKeyboardType = .default) -> some View {
        TextField(title, text: text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .accessibilityLabel(title)
            .accessibilityIdentifier("host." + id)
            .focused($focusedField, equals: id)
    }

    private func clear() {
        focusedField = nil
        ordinary = ""
        second = ""
        disabled = ""
        url = ""
        email = ""
        numeric = ""
        secure = ""
    }
}
