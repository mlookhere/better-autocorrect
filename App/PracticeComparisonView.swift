import AutocorrectCore
import SwiftUI

struct PracticeComparisonView: View {
    @Environment(\.scenePhase) private var scenePhase
    private enum Field: Hashable { case token, previous }
    @FocusState private var focusedField: Field?
    @State private var token = ""
    @State private var previous = ""
    @State private var keep = false
    @State private var facade: UnifiedCandidateFacade?
    @State private var result: UnifiedCandidateFacade.Assessment?
    @State private var unavailable = false

    var body: some View {
        Section("Research comparison · demo") {
            Text("Read-only experiment using a small authored vocabulary and artificial counts. It does not change what the keyboard types.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Exact token (e.g. teh, dont, thankyou)", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Token to compare")
                .accessibilityIdentifier("comparison.token")
                .focused($focusedField, equals: .token)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
            TextField("Previous word (optional)", text: $previous)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("Previous word")
                .focused($focusedField, equals: .previous)
                .submitLabel(.done)
                .onSubmit { focusedField = nil }
            Toggle("Keep original in research", isOn: $keep)
            Button("Compare decisions", action: compare)
                .accessibilityIdentifier("comparison.run")
                .disabled(token.isEmpty || token.utf8.count > 32 || previous.utf8.count > 32)
            if token.utf8.count > 32 || previous.utf8.count > 32 {
                Text("Use at most 32 UTF-8 bytes per field.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if unavailable {
                Text("Demo unavailable. No correction was applied.")
                    .foregroundStyle(.secondary)
            }
            if let result {
                decisionRow("Baseline", result.baseline)
                    .accessibilityIdentifier("comparison.baseline")
                decisionRow("Hypothetical research", result.research)
                    .accessibilityIdentifier("comparison.research")
                LabeledContent("Research candidates", value: String(result.candidateTexts.count))
                if !result.spellingSearchComplete {
                    Text("Search incomplete. Automatic research replacement is blocked.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Button("Clear comparison", role: .destructive, action: clear)
                .accessibilityIdentifier("comparison.clear")
        }
        .onChange(of: token) { invalidate() }
        .onChange(of: previous) { invalidate() }
        .onChange(of: keep) { invalidate() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { clear() }
        }
    }

    private func decisionRow(_ label: String, _ decision: CorrectionDecision) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(description(decision))
        }
        .accessibilityElement(children: .combine)
    }

    private func description(_ decision: CorrectionDecision) -> String {
        switch decision {
        case .preserve: "Preserve original"
        case .suggest(let values): "Suggest: " + values.joined(separator: " · ")
        case .replace(let value): "Would replace: " + value
        }
    }

    private func compare() {
        invalidate()
        guard !token.isEmpty, token.utf8.count <= 32, previous.utf8.count <= 32 else { return }
        do {
            let engine = try facade ?? PracticeComparison.makeFacade()
            facade = engine
            result = engine.assess(token, previous: previous.isEmpty ? nil : previous, keep: keep)
        } catch {
            unavailable = true
        }
    }

    private func invalidate() {
        result = nil
        unavailable = false
    }

    private func clear() {
        focusedField = nil
        token = ""
        previous = ""
        keep = false
        invalidate()
    }
}
