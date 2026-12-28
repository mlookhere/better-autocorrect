import UIKit
import AutocorrectCore

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let engine = EnglishBaseline.engine()
    #if BETTER_EXPERIMENTAL_AUTOCORRECT
    private let experimentalAutomatic = true
    #else
    private let experimentalAutomatic = false
    #endif
    private var expandedPreview: EnglishCorrectionPreview?
    private var dictionaryState = "Starting"
    private let status = UILabel()
    private var sessionVocabulary = SessionVocabulary()
    private var supplementaryVocabulary = SupplementaryVocabulary()
    private var livePreview = LiveTypingPreview()
    private var receipt: PrefixReceipt?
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
        status.translatesAutoresizingMaskIntoConstraints = false
        status.font = .systemFont(ofSize: 10)
        status.textColor = .secondaryLabel
        status.textAlignment = .center
        status.adjustsFontSizeToFitWidth = true
        status.minimumScaleFactor = 0.7
        status.accessibilityIdentifier = "better.status"
        view.addSubview(status)
        let height = view.heightAnchor.constraint(equalToConstant: 250)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            height,
            status.topAnchor.constraint(equalTo: view.topAnchor, constant: 2),
            status.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            status.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            status.heightAnchor.constraint(equalToConstant: 15),
            rows.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 2),
            rows.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -5),
            rows.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            rows.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4)
        ])
        suggestions.axis = .horizontal
        suggestions.distribution = .fillEqually
        suggestions.spacing = 4
        suggestions.accessibilityIdentifier = "better.suggestions"
        synchronizeLayout(force: true)
        refreshSuggestions()
        prepareExpandedPreview()
    }

    private func prepareExpandedPreview() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("live-english", isDirectory: true)
        else { dictionaryState = "Basic only"; refreshSuggestions(); return }
        Task { @MainActor [weak self] in
            let preview = await Task.detached(priority: .userInitiated) {
                try? EnglishCorrectionPreview(assetDirectory: root)
            }.value
            guard let self else { return }
            expandedPreview = preview
            dictionaryState = preview == nil ? "Basic only" : "Bundled"
            refreshSuggestions()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        discardDocumentState()
        editInterrupted = false
        synchronizeLayout(force: true)
        refreshSuggestions()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        synchronizeLayout()
        refreshSuggestions()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        discardDocumentState()
        editInterrupted = false
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        guard isViewLoaded, !isApplyingEdit else { return }
        synchronizeLayout()
        refreshSuggestions()
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        guard isViewLoaded, !isApplyingEdit else { return }
        if snapshot()?.hasSelection == true { livePreview.reset() }
        synchronizeLayout()
        refreshSuggestions()
    }

    private var allowsCorrection: Bool {
        let type = textDocumentProxy.keyboardType ?? .default
        return (type == .default || type == .asciiCapable) &&
            textDocumentProxy.autocorrectionType != .no &&
            textDocumentProxy.isSecureTextEntry != true
    }

    private func discardDocumentState() {
        sessionVocabulary.reset()
        supplementaryVocabulary.reset()
        livePreview.reset()
        receipt = nil
    }

    private func snapshot() -> DocumentSnapshot? {
        let proxy = textDocumentProxy
        // UIKit declares a nonoptional UUID, but the Build 11 crash reports
        // show its Objective-C bridge trapping before a document is connected.
        // Read the public getter as an object before bridging it to Swift.
        let selector = #selector(getter: UITextDocumentProxy.documentIdentifier)
        guard let identifier = proxy.perform(selector)?.takeUnretainedValue() as? NSUUID else {
            discardDocumentState()
            return nil
        }
        return DocumentSnapshot(id: identifier as UUID,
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
            livePreview.reset()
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
        button.accessibilityIdentifier = "better.key." + (label ?? title)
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
            livePreview.reset()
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
        } else {
            bottom.append(key("☺", label: "Next keyboard") { [weak self] in
                self?.advanceToNextInputMode()
            })
        }
        bottom.append(key("space", label: "Space") { [weak self] in self?.commitBoundary(" ") })
        bottom.append(key("return", label: "Return") { [weak self] in self?.insert("\n") })
        row(bottom)
    }

    private func insert(_ value: String) {
        editInterrupted = false
        if let current = snapshot() {
            synchronizeVocabulary(at: current)
            if allowsCorrection { livePreview.record(value, at: current) }
            else { livePreview.reset() }
        }
        receipt = nil
        isApplyingEdit = true
        textDocumentProxy.insertText(value)
        isApplyingEdit = false
        if shifted {
            shifted = false
            buildRows()
        }
        refreshSuggestions()
    }

    private func delete() {
        if let current = snapshot() { synchronizeVocabulary(at: current) }
        editInterrupted = false
        livePreview.reset()
        receipt = nil
        isApplyingEdit = true
        textDocumentProxy.deleteBackward()
        isApplyingEdit = false
        refreshSuggestions()
    }

    private func synchronizeVocabulary(at current: DocumentSnapshot) {
        let allowed = allowsCorrection
        if !allowed || current.hasSelection { livePreview.reset() }
        if !allowed || receipt?.undo(at: current) == nil { receipt = nil }
        sessionVocabulary.synchronize(documentID: current.id, allowsCorrection: allowed)
        supplementaryVocabulary.synchronize(documentID: current.id, allowsCorrection: allowed)
    }

    private func correctionDecision(for token: String, at current: DocumentSnapshot) -> CorrectionDecision {
        synchronizeVocabulary(at: current)
        guard allowsCorrection else { return .preserve }
        guard !sessionVocabulary.protects(token), !supplementaryVocabulary.protects(token) else {
            return .preserve
        }
        let baseline = engine.decision(for: token)
        if case .replace = baseline { return baseline }
        guard !engine.recognizes(token), !engine.protects(token),
              let target = expandedPreview?.experimentalReplacement(for: token, enabled: experimentalAutomatic)
        else { return baseline }
        return .replace(target)
    }

    private func toggleSupplementaryVocabulary() {
        guard let current = snapshot() else { refreshSuggestions(); return }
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
            guard let current = self.snapshot() else { self.refreshSuggestions(); return }
            self.synchronizeVocabulary(at: current)
            if self.supplementaryVocabulary.complete(request: request, documentID: current.id,
                allowsCorrection: self.allowsCorrection, inputs: lexicon.entries.lazy.map { $0.userInput }) {
                self.refreshSuggestions()
            }
        }
    }

    private func commitBoundary(_ separator: String) {
        guard let current = snapshot() else { insert(separator); return }
        synchronizeVocabulary(at: current)
        if let word = PrefixWord(at: current),
           case .replace(let candidate) = correctionDecision(for: word.token, at: current),
           apply(candidate, for: word, separator: separator) { return }
        insert(separator)
    }

    private func keepOriginal(_ word: PrefixWord) {
        guard let current = snapshot() else { refreshSuggestions(); return }
        synchronizeVocabulary(at: current)
        guard allowsCorrection, let before = word.snapshot.before,
              PrefixEdit.matches(current, reference: word.snapshot, prefix: before)
        else { refreshSuggestions(); return }
        let alternatives = previewCandidates(for: word.token, at: current)
        insert(" ")
        if let after = snapshot() {
            sessionVocabulary.recordPrefixKeep(word, offered: alternatives, after: after,
                                               allowsCorrection: allowsCorrection)
        }
    }

    private func previewCandidates(for token: String, at current: DocumentSnapshot) -> [String] {
        guard allowsCorrection, !current.hasSelection,
              TypingAssistance.eligible(token),
              !engine.protects(token), !sessionVocabulary.protects(token),
              !supplementaryVocabulary.protects(token) else { return [] }
        let baseline = correctionDecision(for: token, at: current)
        let known = engine.recognizes(token) || expandedPreview?.protects(token) == true
        let previous = current.before.flatMap { text -> String? in
            guard text.hasSuffix(token) else { return nil }
            return NextWordInsertion.previousToken(before: String(text.dropLast(token.count)))
        }
        let combined = LiveSuggestionPolicy.draftDecision(baseline: baseline,
            expanded: expandedPreview?.suggestions(for: token, previous: previous) ?? [],
            token: token, protected: known)
        return TypingAssistance.candidates(for: token, baseline: combined,
            guesses: [],
            completions: engine.prefixCompletions(for: token) + (expandedPreview?.completions(for: token) ?? []),
            originalKnown: known, originalProtected: false, preferCompletions: true)
    }

    @discardableResult
    private func apply(_ candidate: String, for word: PrefixWord,
                       separator: String = " ", explicit: Bool = false) -> Bool {
        guard let current = snapshot() else { refreshSuggestions(); return false }
        synchronizeVocabulary(at: current)
        guard allowsCorrection, let before = word.snapshot.before,
              PrefixEdit.matches(current, reference: word.snapshot, prefix: before),
              let currentWord = PrefixWord(at: current), currentWord.token == word.token,
              (explicit ? previewCandidates(for: word.token, at: current).contains(candidate) :
               correctionDecision(for: word.token, at: current) == .replace(candidate)),
              let edit = currentWord.replacement(with: candidate, separator: separator)
        else { refreshSuggestions(); return false }
        livePreview.reset()
        receipt = nil
        let outcome = perform(edit, at: current)
        if case .completed(let after) = outcome {
            receipt = PrefixReceipt(word: currentWord, candidate: candidate, separator: separator, after: after)
        }
        refreshSuggestions()
        return outcome != .notStarted
    }

    private func perform(_ edit: TextEdit, at initial: DocumentSnapshot) -> VerifiedHostEdit.Outcome {
        isApplyingEdit = true
        defer { isApplyingEdit = false }
        let outcome = PrefixEdit.perform(edit, at: initial, snapshot: snapshot,
            allowsCorrection: { self.allowsCorrection },
            deleteBackward: { self.textDocumentProxy.deleteBackward() },
            insertText: { self.textDocumentProxy.insertText($0) })
        editInterrupted = outcome == .interrupted
        return outcome
    }

    private func undo() {
        guard let current = snapshot() else { refreshSuggestions(); return }
        synchronizeVocabulary(at: current)
        guard allowsCorrection, let receipt, let edit = receipt.undo(at: current) else {
            self.receipt = nil
            refreshSuggestions()
            return
        }
        self.receipt = nil
        livePreview.reset()
        let outcome = perform(edit, at: current)
        sessionVocabulary.recordPrefixUndo(receipt, at: current, outcome: outcome,
                                           allowsCorrection: allowsCorrection)
        refreshSuggestions()
    }

    private func nextWords(at current: DocumentSnapshot) -> [String] {
        guard allowsCorrection, PrefixEdit.allowsBoundary(current), let before = current.before,
              let previous = NextWordInsertion.previousToken(before: before)
        else { return [] }
        let expanded = expandedPreview?.nextWords(after: previous) ?? []
        return expanded.isEmpty ? BasicNextWords.after(previous) : expanded
    }

    private func selectNextWord(_ candidate: String, at initial: DocumentSnapshot) {
        guard let current = snapshot() else { refreshSuggestions(); return }
        synchronizeVocabulary(at: current)
        guard let before = initial.before, PrefixEdit.matches(current, reference: initial, prefix: before),
              receipt == nil, !editInterrupted, allowsCorrection,
              let edit = PrefixEdit.nextWord(candidate, offered: nextWords(at: current), at: current)
        else { refreshSuggestions(); return }
        livePreview.reset()
        _ = perform(edit, at: current)
        refreshSuggestions()
    }

    private func showStatus(_ title: String) {
        let label = UILabel()
        label.text = title
        label.font = .preferredFont(forTextStyle: .caption1)
        label.textColor = .secondaryLabel
        label.numberOfLines = 2
        label.textAlignment = .center
        suggestions.addArrangedSubview(label)
    }

    @discardableResult
    private func showReadOnlyPreview(at current: DocumentSnapshot) -> Bool {
        guard let token = livePreview.token(at: current), TypingAssistance.eligible(token) else { return false }
        let values = previewCandidates(for: token, at: current)
        showStatus(values.isEmpty ? "Typing: " + token : "Preview: " + values.joined(separator: " · "))
        return true
    }

    private func refreshSuggestions() {
        clear(suggestions)
        let current = snapshot()
        if let current { synchronizeVocabulary(at: current) }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let permission = current != nil && allowsCorrection ? "Auto allowed" : "Auto blocked"
        let context = current == nil ? "Waiting for document" : (current?.before == nil ? "Prefix unavailable" : "Prefix visible")
        let mode = experimentalAutomatic ? " · Trial auto" : ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        status.text = "Better " + version + " (" + build + ")" + mode + " · " + permission + " · " + dictionaryState + " · " + context
        // Expose the runtime permission without adding another crowded visual label.
        status.accessibilityValue = hasFullAccess ? "Full Access" : "No Full Access"
        if editInterrupted {
            let warning = UILabel()
            warning.text = "Correction interrupted — check text"
            warning.font = .preferredFont(forTextStyle: .caption1)
            warning.numberOfLines = 2
            warning.textAlignment = .center
            suggestions.addArrangedSubview(warning)
            return
        }
        guard let current else { showStatus("Waiting for document"); return }
        if allowsCorrection, let receipt, receipt.undo(at: current) != nil {
            suggestions.addArrangedSubview(key("Undo correction") { [weak self] in self?.undo() })
            return
        }
        guard allowsCorrection else {
            let proxy = textDocumentProxy
            if proxy.isSecureTextEntry == true {
                suggestions.addArrangedSubview(UILabel())
            } else if proxy.autocorrectionType == .no {
                showStatus("Host disabled autocorrection")
            } else {
                showStatus("Correction unavailable for this field type")
            }
            return
        }
        if current.hasSelection {
            showStatus("Text selected; correction paused")
            return
        }
        guard let word = PrefixWord(at: current) else {
            if current.before == nil, current.hasText {
                if !showReadOnlyPreview(at: current) { showStatus("Text before cursor unavailable") }
                return
            }
            let title: String
            switch supplementaryVocabulary.state {
            case .disabled: title = "Use iOS vocabulary"
            case .loading: title = "Cancel iOS vocabulary"
            case .enabled: title = "Clear iOS vocabulary"
            }
            let predictions = nextWords(at: current)
            if predictions.isEmpty {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
                showStatus("Better Autocorrect " + version)
            }
            for candidate in predictions.prefix(2) {
                suggestions.addArrangedSubview(key(candidate, label: "Prediction " + candidate) { [weak self] in
                    self?.selectNextWord(candidate, at: current)
                })
            }
            suggestions.addArrangedSubview(key(title) { [weak self] in self?.toggleSupplementaryVocabulary() })
            return
        }
        if !word.canReplace {
            let values = previewCandidates(for: word.token, at: current)
            showStatus(values.isEmpty ? word.token : "Preview: " + values.joined(separator: " · "))
            return
        }
        let candidates = previewCandidates(for: word.token, at: current)
        let keepLabel = "Keep " + word.token + (candidates.isEmpty ? "" : " for this keyboard session")
        suggestions.addArrangedSubview(key(word.token, label: keepLabel) { [weak self] in self?.keepOriginal(word) })
        for candidate in candidates.prefix(2) {
            suggestions.addArrangedSubview(key(candidate, label: "Suggestion " + candidate) { [weak self] in
                _ = self?.apply(candidate, for: word, explicit: true)
            })
        }
    }
}
