import UIKit
import AutocorrectCore

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let engine = EnglishBaseline.engine()
    private var expandedPreview: EnglishCorrectionPreview?
    private var sessionVocabulary = SessionVocabulary()
    private var supplementaryVocabulary = SupplementaryVocabulary()
    private var pending = PendingHostCorrection()
    private var word: TrackedWord? {
        get { pending.word }
        set { pending.word = newValue }
    }
    private var receipt: CorrectionReceipt? {
        get { pending.receipt }
        set { pending.receipt = newValue }
    }
    private var isApplyingEdit = false
    private var editInterrupted = false
    private var shifted = false
    private var symbols = false
    private var lastKeyboardType: UIKeyboardType?
    private var lastNeedsGlobe = false

    private let rows = UIStackView()
    private let suggestions = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = 5
        rows.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rows)
        let height = view.heightAnchor.constraint(equalToConstant: 250)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height,
            rows.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            rows.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -5),
            rows.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            rows.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4)
        ])
        suggestions.axis = .horizontal
        suggestions.distribution = .fillEqually
        suggestions.spacing = 4
        synchronizeLayout(force: true)
        refreshSuggestions()
        prepareExpandedPreview()
    }

    private func prepareExpandedPreview() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("live-english", isDirectory: true)
        else { return }
        Task { @MainActor [weak self] in
            let preview = await Task.detached(priority: .utility) {
                try? EnglishCorrectionPreview(assetDirectory: root)
            }.value
            guard let self, let preview else { return }
            expandedPreview = preview
            refreshSuggestions()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sessionVocabulary.reset()
        supplementaryVocabulary.reset()
        editInterrupted = false
        word = nil
        receipt = nil
        synchronizeLayout(force: true)
        refreshSuggestions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionVocabulary.reset()
        supplementaryVocabulary.reset()
        editInterrupted = false
        word = nil
        receipt = nil
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        guard isViewLoaded, !isApplyingEdit else { return }
        let current = snapshot()
        if word?.snapshot != current { word = nil }
        if receipt?.undo(at: current) == nil { receipt = nil }
        synchronizeLayout()
        refreshSuggestions()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        guard isViewLoaded, !isApplyingEdit else { return }
        let current = snapshot()
        if word?.snapshot != current { word = nil }
        if receipt?.undo(at: current) == nil { receipt = nil }
        refreshSuggestions()
    }

    private var allowsCorrection: Bool {
        (textDocumentProxy.keyboardType ?? .default) == .default &&
        textDocumentProxy.autocorrectionType != .no &&
        textDocumentProxy.isSecureTextEntry != true
    }

    private func snapshot() -> DocumentSnapshot {
        let proxy = textDocumentProxy
        return DocumentSnapshot(id: proxy.documentIdentifier,
                                before: proxy.documentContextBeforeInput,
                                after: proxy.documentContextAfterInput,
                                hasSelection: proxy.selectedText?.isEmpty == false,
                                hasText: proxy.hasText)
    }

    private func synchronizeLayout(force: Bool = false) {
        let type = textDocumentProxy.keyboardType ?? .default
        let globe = needsInputModeSwitchKey
        guard force || type != lastKeyboardType || globe != lastNeedsGlobe else { return }
        if type != lastKeyboardType {
            symbols = [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation].contains(type)
            shifted = false
            word = nil
            receipt = nil
        }
        lastKeyboardType = type
        lastNeedsGlobe = globe
        buildRows()
    }

    private func clear(_ stack: UIStackView) {
        for child in stack.arrangedSubviews {
            stack.removeArrangedSubview(child)
            child.removeFromSuperview()
        }
    }

    private func key(_ title: String, label: String? = nil, action: @escaping @MainActor () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 18)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.backgroundColor = .systemBackground
        button.layer.cornerRadius = 5
        button.accessibilityLabel = label ?? title
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func row(_ buttons: [UIButton]) {
        let stack = UIStackView(arrangedSubviews: buttons)
        stack.distribution = .fillEqually
        stack.spacing = 4
        rows.addArrangedSubview(stack)
    }

    private func buildRows() {
        clear(rows)
        rows.addArrangedSubview(suggestions)
        let layout = symbols ? ["1234567890", "@#$%&-+()", ".,?!'\"/:;"] : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        for (index, letters) in layout.enumerated() {
            var buttons = letters.map { character -> UIButton in
                let value = shifted && !symbols ? String(character).uppercased() : String(character)
                return key(value) { [weak self] in
                    if TrackedWord.isCommitSeparator(value) { self?.commitBoundary(value) }
                    else { self?.insert(value) }
                }
            }
            if index == 2 {
                if !symbols {
                    buttons.insert(key("⇧", label: "Shift") { [weak self] in
                        guard let self else { return }
                        shifted.toggle()
                        buildRows()
                        refreshSuggestions()
                    }, at: 0)
                }
                buttons.append(key("⌫", label: "Delete") { [weak self] in self?.delete() })
            }
            row(buttons)
        }
        var bottom = [key(symbols ? "ABC" : "123", label: "Switch letters and symbols") { [weak self] in
            guard let self else { return }
            symbols.toggle()
            shifted = false
            if word?.snapshot != snapshot() { word = nil }
            receipt = nil
            buildRows()
            refreshSuggestions()
        }]
        if needsInputModeSwitchKey {
            let globe = UIButton(type: .system)
            globe.setTitle("◎", for: .normal)
            globe.accessibilityLabel = "Next keyboard"
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            bottom.append(globe)
        }
        bottom.append(key("space", label: "Space") { [weak self] in self?.commitBoundary(" ") })
        bottom.append(key("return", label: "Return") { [weak self] in self?.insert("\n") })
        row(bottom)
    }

    private func insert(_ value: String) {
        editInterrupted = false
        let before = snapshot()
        synchronizeVocabulary(at: before)
        let previous = allowsCorrection ? word : nil
        receipt = nil
        isApplyingEdit = true
        textDocumentProxy.insertText(value)
        let after = snapshot()
        isApplyingEdit = false
        word = allowsCorrection ? TrackedWord.advance(previous: previous, letter: value, from: before, to: after) : nil
        if shifted {
            shifted = false
            buildRows()
        }
        refreshSuggestions()
    }

    private func delete() {
        synchronizeVocabulary(at: snapshot())
        editInterrupted = false
        word = nil
        receipt = nil
        isApplyingEdit = true
        textDocumentProxy.deleteBackward()
        isApplyingEdit = false
        refreshSuggestions()
    }

    private func synchronizeVocabulary(at current: DocumentSnapshot) {
        let allowed = allowsCorrection
        pending.synchronize(at: current, allowsCorrection: allowed)
        sessionVocabulary.synchronize(documentID: current.id, allowsCorrection: allowed)
        supplementaryVocabulary.synchronize(documentID: current.id, allowsCorrection: allowed)
    }

    private func correctionDecision(for token: String, at current: DocumentSnapshot) -> CorrectionDecision {
        synchronizeVocabulary(at: current)
        guard allowsCorrection else { return .preserve }
        let local = sessionVocabulary.decision(for: token, baseline: engine.decision(for: token))
        return supplementaryVocabulary.decision(for: token, baseline: local)
    }

    private func offeredDecision(for tracked: TrackedWord, at current: DocumentSnapshot) -> CorrectionDecision {
        synchronizeVocabulary(at: current)
        guard allowsCorrection, word == tracked, tracked.snapshot == current,
              current.atKnownWordEnd else { return .preserve }
        let token = tracked.token
        let baseline = correctionDecision(for: token, at: current)
        // Never let an expanded candidate become an automatic decision. Existing
        // reviewed replacements retain their original authorization and feedback.
        if case .replace = baseline { return baseline }
        let protected = engine.recognizes(token) || engine.protects(token) ||
            expandedPreview?.protects(token) == true
        let previous = current.before.flatMap { text -> String? in
            guard text.hasSuffix(token) else { return nil }
            return text.dropLast(token.count).split(whereSeparator: \.isWhitespace).last.map(String.init)
        }
        let expanded = protected ? [] : (expandedPreview?.suggestions(for: token, previous: previous) ?? [])
        let combined = LiveSuggestionPolicy.decision(baseline: baseline, expanded: expanded,
            token: token, protected: protected)
        let local = sessionVocabulary.decision(for: token, baseline: combined)
        return supplementaryVocabulary.decision(for: token, baseline: local)
    }

    private func toggleSupplementaryVocabulary() {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        guard allowsCorrection else { refreshSuggestions(); return }
        if supplementaryVocabulary.state != .disabled {
            supplementaryVocabulary.reset()
            refreshSuggestions()
            return
        }
        guard let request = supplementaryVocabulary.begin(documentID: current.id, allowsCorrection: true)
        else { return }
        refreshSuggestions()
        Task { @MainActor [weak self] in
            guard let self, self.supplementaryVocabulary.state == .loading else { return }
            let lexicon = await self.requestSupplementaryLexicon()
            let current = self.snapshot()
            self.synchronizeVocabulary(at: current)
            if self.supplementaryVocabulary.complete(request: request, documentID: current.id,
                allowsCorrection: self.allowsCorrection, inputs: lexicon.entries.lazy.map { $0.userInput }) {
                self.refreshSuggestions()
            }
        }
    }

    private func commitBoundary(_ separator: String) {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        if let word, case .replace(let candidate) = correctionDecision(for: word.token, at: current),
           apply(candidate, separator: separator) { return }
        insert(separator)
    }

    private func keepOriginal(_ tracked: TrackedWord) {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        guard allowsCorrection, word == tracked, current == tracked.snapshot,
              current.atKnownWordEnd else { refreshSuggestions(); return }
        let offered = offeredDecision(for: tracked, at: current)
        insert(" ")
        sessionVocabulary.recordKeep(tracked, offered: offered, after: snapshot(),
                                     allowsCorrection: allowsCorrection)
    }

    private func selectCandidate(_ candidate: String, for tracked: TrackedWord) {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        guard word == tracked, current == tracked.snapshot else { refreshSuggestions(); return }
        _ = apply(candidate, explicit: true)
    }

    @discardableResult
    private func apply(_ candidate: String, separator: String = " ", explicit: Bool = false) -> Bool {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        guard allowsCorrection, let word,
              (explicit ? LiveSuggestionPolicy.alternatives(offeredDecision(for: word, at: current)).contains(candidate) :
               correctionDecision(for: word.token, at: current) == .replace(candidate)),
              let edit = word.replacement(with: candidate, separator: separator, at: current)
        else { return false }
        self.word = nil
        receipt = nil
        let outcome = perform(edit, at: word.snapshot)
        if case .completed(let after) = outcome {
            receipt = CorrectionReceipt(word: word, edit: edit, after: after)
        }
        refreshSuggestions()
        // Never insert a fallback separator after an attempted host mutation.
        return outcome != .notStarted
    }

    private func perform(_ edit: TextEdit, at initial: DocumentSnapshot) -> VerifiedHostEdit.Outcome {
        isApplyingEdit = true
        defer { isApplyingEdit = false }
        let outcome = VerifiedHostEdit.perform(edit, at: initial,
            snapshot: snapshot, allowsCorrection: { self.allowsCorrection },
            deleteBackward: { self.textDocumentProxy.deleteBackward() },
            insertText: { self.textDocumentProxy.insertText($0) })
        editInterrupted = outcome == .interrupted
        return outcome
    }

    private func undo() {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        guard allowsCorrection, let receipt, let edit = receipt.undo(at: current) else {
            self.receipt = nil
            refreshSuggestions()
            return
        }
        self.receipt = nil
        word = nil
        let outcome = perform(edit, at: current)
        sessionVocabulary.recordUndo(receipt, at: current, outcome: outcome,
                                     allowsCorrection: allowsCorrection)
        refreshSuggestions()
    }

    private func nextWords(at current: DocumentSnapshot) -> [String] {
        guard allowsCorrection, let previous = NextWordInsertion.previousToken(at: current)
        else { return [] }
        return expandedPreview?.nextWords(after: previous) ?? []
    }

    private func selectNextWord(_ candidate: String, at initial: DocumentSnapshot) {
        let current = snapshot()
        synchronizeVocabulary(at: current)
        guard current == initial, word == nil, receipt == nil, !editInterrupted
        else { refreshSuggestions(); return }
        let offered = nextWords(at: current)
        isApplyingEdit = true
        let outcome = NextWordInsertion.perform(candidate, offered: offered, at: current,
            snapshot: snapshot, allowsCorrection: { self.allowsCorrection },
            insertText: { self.textDocumentProxy.insertText($0) })
        isApplyingEdit = false
        editInterrupted = outcome == .interrupted
        refreshSuggestions()
    }

    private func refreshSuggestions() {
        clear(suggestions)
        let current = snapshot()
        synchronizeVocabulary(at: current)
        if editInterrupted {
            let warning = UILabel()
            warning.text = "Correction interrupted — check text"
            warning.font = .preferredFont(forTextStyle: .caption1)
            warning.numberOfLines = 2
            warning.textAlignment = .center
            suggestions.addArrangedSubview(warning)
            return
        }
        if allowsCorrection, let receipt, receipt.undo(at: current) != nil {
            suggestions.addArrangedSubview(key("Undo correction") { [weak self] in self?.undo() })
            return
        }
        guard allowsCorrection else {
            suggestions.addArrangedSubview(UILabel())
            return
        }
        guard let word, word.snapshot == current, current.atKnownWordEnd else {
            let title: String
            switch supplementaryVocabulary.state {
            case .disabled: title = "Use iOS vocabulary"
            case .loading: title = "Cancel iOS vocabulary"
            case .enabled: title = "Clear iOS vocabulary"
            }
            suggestions.addArrangedSubview(key(title) { [weak self] in self?.toggleSupplementaryVocabulary() })
            for candidate in nextWords(at: current).prefix(2) {
                suggestions.addArrangedSubview(key(candidate) { [weak self] in
                    self?.selectNextWord(candidate, at: current)
                })
            }
            return
        }
        let candidates = LiveSuggestionPolicy.alternatives(offeredDecision(for: word, at: current))
        let keepLabel = "Keep " + word.token + (candidates.isEmpty ? "" : " for this keyboard session")
        suggestions.addArrangedSubview(key(word.token, label: keepLabel) { [weak self] in self?.keepOriginal(word) })
        for candidate in candidates.prefix(2) {
            suggestions.addArrangedSubview(key(candidate) { [weak self] in self?.selectCandidate(candidate, for: word) })
        }
    }
}
