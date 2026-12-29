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
    private var switchKey: UIButton?
    private var keyboardHeight: NSLayoutConstraint?
    private var sessionVocabulary = SessionVocabulary()
    private var livePreview = LiveTypingPreview()
    private var receipt: PrefixReceipt?
    private var isApplyingEdit = false
    private var editInterrupted = false
    private var shifted = false
    private enum Page: Equatable { case letters, numbers, symbols }
    private var page = Page.letters
    private var lastKeyboardType: UIKeyboardType?
    private var lastNeedsGlobe = false

    private let rows = UIStackView()
    private let suggestions = UIStackView()
    private let utility = UIStackView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { traits in
            UIColor(white: traits.userInterfaceStyle == .dark ? 0.12 : 0.84, alpha: 1)
        }
        for stack in [rows, suggestions, utility] {
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
        }
        rows.axis = .vertical
        rows.distribution = .fillEqually
        rows.spacing = 0
        suggestions.axis = .horizontal
        suggestions.distribution = .fillEqually
        suggestions.accessibilityIdentifier = "better.suggestions"
        utility.axis = .horizontal
        let height = view.heightAnchor.constraint(equalToConstant: 302)
        height.priority = .defaultHigh
        keyboardHeight = height
        NSLayoutConstraint.activate([
            height,
            suggestions.topAnchor.constraint(equalTo: view.topAnchor),
            suggestions.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            suggestions.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            suggestions.heightAnchor.constraint(equalToConstant: 42),
            rows.topAnchor.constraint(equalTo: suggestions.bottomAnchor),
            rows.bottomAnchor.constraint(equalTo: utility.topAnchor),
            rows.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            rows.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            utility.leadingAnchor.constraint(equalTo: rows.leadingAnchor),
            utility.trailingAnchor.constraint(equalTo: rows.trailingAnchor),
            utility.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            utility.heightAnchor.constraint(equalToConstant: 40)
        ])
        synchronizeLayout(force: true)
        refreshSuggestions()
        prepareExpandedPreview()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let compact = traitCollection.verticalSizeClass == .compact ||
            (traitCollection.userInterfaceIdiom == .phone && view.bounds.width > 600)
        let height: CGFloat = compact ? 236 : (view.bounds.width >= 600 ? 320 : 302)
        if keyboardHeight?.constant != height { keyboardHeight?.constant = height }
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
            page = [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation].contains(type) ? .numbers : .letters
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

    private enum KeyStyle: Sendable { case letter, function, suggestion, utility }

    private func key(_ title: String, label: String? = nil, image: String? = nil,
                     style: KeyStyle = .letter, action: @escaping @MainActor () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        let normal = UIColor { traits in
            if style == .suggestion || style == .utility { return .clear }
            return UIColor(white: traits.userInterfaceStyle == .dark ? 0.25 : (style == .function ? 0.72 : 1), alpha: 1)
        }
        var configuration = UIButton.Configuration.plain()
        configuration.title = image == nil ? title : nil
        configuration.image = image.flatMap { UIImage(systemName: $0) }
        configuration.baseForegroundColor = .label
        configuration.contentInsets = .zero
        configuration.background.backgroundColor = normal
        configuration.background.cornerRadius = 7
        // Draw inset keycaps while the entire cell accepts touches.
        configuration.background.backgroundInsets = NSDirectionalEdgeInsets(top: 4, leading: 2.5, bottom: 4, trailing: 2.5)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.font = .systemFont(ofSize: style == .letter ? 23 : (style == .suggestion ? 17 : 16))
            return result
        }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 20)
        button.configuration = configuration
        button.configurationUpdateHandler = { button in
            guard var value = button.configuration else { return }
            value.background.backgroundColor = button.isHighlighted ? .systemGray3 : normal
            button.configuration = value
        }
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.accessibilityLabel = label ?? title
        button.accessibilityIdentifier = "better.key." + (label ?? title)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func weightedRow(_ cells: [(UIView, CGFloat)]) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: cells.map { $0.0 })
        stack.axis = .horizontal
        stack.distribution = .fill
        stack.spacing = 0
        guard let first = cells.first else { return stack }
        for (view, weight) in cells.dropFirst() {
            view.widthAnchor.constraint(equalTo: first.0.widthAnchor, multiplier: weight / first.1).isActive = true
        }
        return stack
    }

    private func changePage(_ value: Page) {
        page = value
        shifted = false
        livePreview.reset()
        receipt = nil
        buildRows()
        refreshSuggestions()
    }

    private func buildRows() {
        clear(rows)
        clear(utility)
        let layout: [String]
        switch page {
        case .letters: layout = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        case .numbers: layout = ["1234567890", "-/:;()$&@\"", ".,?!'"]
        case .symbols: layout = ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
        }
        for (index, letters) in layout.enumerated() {
            var cells: [(UIView, CGFloat)] = letters.map { character in
                let value = shifted && page == .letters ? String(character).uppercased() : String(character)
                let button = key(value) { [weak self] in
                    if TrackedWord.isCommitSeparator(value) { self?.commitBoundary(value) }
                    else { self?.insert(value) }
                }
                return (button, index == 2 && page != .letters ? 1.5 : 1)
            }
            if index == 1 && page == .letters {
                cells.insert((UIView(), 0.5), at: 0)
                cells.append((UIView(), 0.5))
            }
            if index == 2 {
                let first: UIButton
                if page == .letters {
                    first = key("", label: "Shift", image: shifted ? "shift.fill" : "shift", style: .function) { [weak self] in
                        guard let self else { return }
                        shifted.toggle()
                        buildRows()
                        refreshSuggestions()
                    }
                } else {
                    first = key(page == .numbers ? "#+=" : "123", label: "Switch symbol page", style: .function) { [weak self] in
                        guard let self else { return }
                        changePage(page == .numbers ? .symbols : .numbers)
                    }
                }
                cells.insert((first, page == .letters ? 1.5 : 1.25), at: 0)
                cells.append((key("", label: "Delete", image: "delete.left", style: .function) { [weak self] in self?.delete() },
                              page == .letters ? 1.5 : 1.25))
            }
            rows.addArrangedSubview(weightedRow(cells))
        }
        let mode = key(page == .letters ? "123" : "ABC", label: "Switch letters and symbols", style: .function) { [weak self] in
            guard let self else { return }
            changePage(page == .letters ? .numbers : .letters)
        }
        let space = key("", label: "Space") { [weak self] in self?.commitBoundary(" ") }
        let enter = key("", label: "Return", image: "return", style: .function) { [weak self] in self?.insert("\n") }
        rows.addArrangedSubview(weightedRow([(mode, 2.4), (space, 5.2), (enter, 2.4)]))
        // The switcher is below the typing rows. The system owns dictation.
        let globe = key("", label: "Next keyboard", image: needsInputModeSwitchKey ? "globe" : "face.smiling", style: .utility) { [weak self] in
            guard let self, !needsInputModeSwitchKey else { return }
            advanceToNextInputMode()
        }
        if needsInputModeSwitchKey {
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        }
        switchKey = globe
        utility.addArrangedSubview(globe)
        utility.addArrangedSubview(UIView())
        globe.widthAnchor.constraint(equalToConstant: 54).isActive = true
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
    }

    private func correctionDecision(for token: String, at current: DocumentSnapshot) -> CorrectionDecision {
        synchronizeVocabulary(at: current)
        guard allowsCorrection else { return .preserve }
        guard !sessionVocabulary.protects(token) else {
            return .preserve
        }
        let baseline = engine.decision(for: token)
        if case .replace = baseline { return baseline }
        guard !engine.recognizes(token), !engine.protects(token),
              let target = expandedPreview?.experimentalReplacement(for: token,
                  previous: PrefixWord(at: current)?.previousToken, enabled: experimentalAutomatic)
        else { return baseline }
        return .replace(target)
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
              !engine.protects(token), !sessionVocabulary.protects(token) else { return [] }
        let baseline = correctionDecision(for: token, at: current)
        let known = engine.recognizes(token) || expandedPreview?.protects(token) == true
        let previous = PrefixWord(at: current)?.previousToken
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
        guard allowsCorrection, PrefixEdit.allowsBoundary(current) else { return [] }
        if !current.hasText && (current.before ?? "").isEmpty && (current.after ?? "").isEmpty {
            return ["I", "the", "you"]
        }
        guard let before = current.before, let previous = NextWordInsertion.previousToken(before: before)
        else { return [] }
        let expanded = expandedPreview?.nextWords(after: previous) ?? []
        return expanded.isEmpty ? BasicNextWords.after(previous) : expanded
    }

    private func selectNextWord(_ candidate: String, at initial: DocumentSnapshot) {
        guard let current = snapshot() else { refreshSuggestions(); return }
        synchronizeVocabulary(at: current)
        if !initial.hasText, current == initial, receipt == nil, !editInterrupted,
           nextWords(at: current).contains(candidate) {
            insert(candidate + " ")
            return
        }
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
        showStatus(values.isEmpty ? token : values.joined(separator: "   ·   "))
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
        // Diagnostics remain accessible without consuming a typing row.
        switchKey?.accessibilityValue = (hasFullAccess ? "Full Access" : "No Full Access") +
            " · Better " + version + " (" + build + ")" + mode + " · " + permission + " · " + dictionaryState + " · " + context
        defer {
            if receipt == nil && !editInterrupted {
                while suggestions.arrangedSubviews.count < 3 { suggestions.addArrangedSubview(UIView()) }
            }
        }
        if editInterrupted {
            let warning = UILabel()
            warning.text = "Correction interrupted — check text"
            warning.font = .preferredFont(forTextStyle: .caption1)
            warning.numberOfLines = 2
            warning.textAlignment = .center
            suggestions.addArrangedSubview(warning)
            return
        }
        guard let current else { return }
        if allowsCorrection, let receipt, receipt.undo(at: current) != nil {
            suggestions.addArrangedSubview(key("Undo", label: "Undo correction", style: .suggestion) { [weak self] in self?.undo() })
            return
        }
        guard allowsCorrection, !current.hasSelection else { return }
        guard let word = PrefixWord(at: current) else {
            if current.before == nil, current.hasText {
                _ = showReadOnlyPreview(at: current)
                return
            }
            for candidate in nextWords(at: current).prefix(3) {
                suggestions.addArrangedSubview(key(candidate, label: "Prediction " + candidate, style: .suggestion) { [weak self] in
                    self?.selectNextWord(candidate, at: current)
                })
            }
            return
        }
        if !word.canReplace {
            let values = previewCandidates(for: word.token, at: current)
            showStatus(values.isEmpty ? word.token : values.joined(separator: "   ·   "))
            return
        }
        let candidates = previewCandidates(for: word.token, at: current)
        let keepLabel = "Keep " + word.token + (candidates.isEmpty ? "" : " for this keyboard session")
        suggestions.addArrangedSubview(key(word.token, label: keepLabel, style: .suggestion) { [weak self] in self?.keepOriginal(word) })
        for candidate in candidates.prefix(2) {
            suggestions.addArrangedSubview(key(candidate, label: "Suggestion " + candidate, style: .suggestion) { [weak self] in
                _ = self?.apply(candidate, for: word, explicit: true)
            })
        }
    }
}
