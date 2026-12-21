import AutocorrectCore
import SwiftUI
import UniformTypeIdentifiers

struct CompactProtectionPracticeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var practice: CompactProtectionPractice?
    @State private var importing = false
    @State private var invalidImport = false
    @State private var token = ""
    @State private var result: CompactProtectionPractice.Assessment?

    var body: some View {
        Section("English vocabulary · protection only") {
            Text("Import a verified compiler output folder from Files. This read-only comparison never changes the keyboard or downloads a dictionary.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Import verified folder") {
                clear()
                importing = true
            }
            if invalidImport {
                Text("Import failed. Select the original compiler folder containing protection.txt and Copyright.")
                    .foregroundStyle(.secondary)
            }
            if let practice {
                LabeledContent("Verified words", value: practice.count.formatted())
                Text("English Speller Database (ESDB/SCOWL), US English")
                Text("Copyright 2000–2026 by Kevin Atkinson")
                Text("UK Advanced Cryptics Dictionary: Copyright (c) J Ross Beresford 1993-1999. All Rights Reserved.")
                DisclosureGroup("Full verified copyright notice") {
                    Text(verbatim: practice.copyrightNotice)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
                TextField("Exact token", text: $token)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Vocabulary comparison token")
                Button("Compare protection") {
                    result = practice.assess(token)
                }
                .disabled(token.isEmpty || token.utf8.count > 32)
                if let result {
                    LabeledContent("Exact vocabulary match", value: result.exactMatch ? "Yes" : "No")
                    decisionRow("Baseline", result.baseline)
                    decisionRow("With protection (hypothetical)", result.protected)
                }
                Button("Clear imported vocabulary", role: .destructive, action: clear)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder], onCompletion: load)
        .onChange(of: token) { result = nil }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                token = ""
                result = nil
            }
            if phase == .background { clear() }
        }
    }

    private func load(_ selection: Result<URL, any Error>) {
        clear()
        guard scenePhase != .background else { return }
        do {
            let folder = try selection.get()
            guard folder.startAccessingSecurityScopedResource() else {
                invalidImport = true
                return
            }
            defer { folder.stopAccessingSecurityScopedResource() }
            practice = try CompactProtectionPractice(directory: folder)
        } catch {
            invalidImport = true
        }
    }

    private func decisionRow(_ label: String, _ decision: CorrectionDecision) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            switch decision {
            case .preserve: Text("Preserve original")
            case .suggest(let alternatives): Text("Suggest: " + alternatives.joined(separator: " · "))
            case .replace(let replacement): Text("Would replace: " + replacement)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func clear() {
        practice = nil
        token = ""
        result = nil
        invalidImport = false
    }
}
