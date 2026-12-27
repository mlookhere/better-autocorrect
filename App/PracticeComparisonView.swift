import AutocorrectCore
import Foundation
import SwiftUI

struct PracticeComparisonView: View {
    @Environment(\.scenePhase) private var scenePhase
    private enum Field: Hashable { case token, previous }
    @FocusState private var focusedField: Field?
    @State private var token = ""
    @State private var previous = ""
    @State private var keep = false
    @State private var preview: EnglishCorrectionPreview?
    @State private var baselineResult: CorrectionDecision?
    @State private var result: Result?
    @State private var request: UUID?
    @State private var loading = false
    @State private var unavailable = false
    private let baseline = EnglishBaseline.engine()

    private struct Result {
        let draft: CorrectionDecision
        let protected: Bool
        let nextWords: [String]
    }

    var body: some View {
        Section("Offline keyboard comparison") {
            Text("Compare the reviewed baseline with the draft keyboard's combined word-only policy. Expanded alternatives are tap-only. This screen never edits your input or simulates host restrictions or native vocabulary.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            TextField("Exact token (e.g. teh, definately)", text: $token)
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
            Toggle("Keep original in preview", isOn: $keep)
            Button("Compare decisions", action: compare)
                .accessibilityIdentifier("comparison.run")
                .disabled(!validInput || loading)
            if token.utf8.count > 32 || previous.utf8.count > 32 {
                Text("Use at most 32 UTF-8 bytes per field.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let baselineResult {
                decisionRow("Baseline", description(baselineResult))
                    .accessibilityIdentifier("comparison.baseline")
            }
            if loading {
                ProgressView("Verifying dictionary")
                    .accessibilityIdentifier("comparison.loading")
            }
            if unavailable {
                Text("Bundled dictionary unavailable. No correction was applied.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("comparison.unavailable")
            }
            if let result {
                decisionRow("Draft keyboard decision", description(result.draft))
                    .accessibilityIdentifier("comparison.research")
                LabeledContent("Dictionary protection", value: result.protected ? "Protected" : "Not listed")
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("comparison.protection")
                if !result.nextWords.isEmpty {
                    LabeledContent("Next words (tap only)", value: result.nextWords.joined(separator: " · "))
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

    private var validInput: Bool {
        !token.isEmpty && token.utf8.count <= 32 && previous.utf8.count <= 32
    }

    private func decisionRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value)
        }
        .accessibilityElement(children: .combine)
    }

    private func description(_ decision: CorrectionDecision) -> String {
        switch decision {
        case .preserve: "Preserve original"
        case .suggest(let values): "Tap-only: " + values.joined(separator: " · ")
        case .replace(let value): "Would replace: " + value
        }
    }

    private func compare() {
        invalidate()
        guard validInput, !loading else { return }
        baselineResult = baseline.decision(for: token)
        if let preview {
            show(preview)
            return
        }
        // Reuse the exact extension resources; do not duplicate the corpus in the app.
        guard let root = Bundle.main.builtInPlugInsURL?
            .appendingPathComponent("BetterKeyboard.appex", isDirectory: true)
            .appendingPathComponent("live-english", isDirectory: true)
        else { unavailable = true; return }
        let id = UUID()
        request = id
        loading = true
        Task { @MainActor in
            let loaded = await Task.detached(priority: .userInitiated) {
                try? EnglishCorrectionPreview(assetDirectory: root)
            }.value
            loading = false
            preview = loaded
            guard request == id else { return }
            request = nil
            guard let loaded else { unavailable = true; return }
            show(loaded)
        }
    }

    private func show(_ engine: EnglishCorrectionPreview) {
        let reviewed = baseline.decision(for: token)
        let protected = baseline.recognizes(token) || baseline.protects(token) || engine.protects(token)
        let draft = LiveSuggestionPolicy.draftDecision(baseline: reviewed,
            expanded: engine.suggestions(for: token, previous: previous.isEmpty ? nil : previous),
            token: token, protected: protected, keep: keep)
        result = Result(draft: draft, protected: protected,
                        nextWords: Array(engine.nextWords(after: token).prefix(2)))
    }

    private func invalidate() {
        request = nil
        baselineResult = nil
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
