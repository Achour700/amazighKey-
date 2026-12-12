import UIKit

@MainActor
final class KeyboardViewController: UIInputViewController {
    private enum Page: Equatable { case letters, numbers, symbols, emoji }
    private enum Shift: Equatable { case lower, upper, locked }
    private enum KeyKind: Equatable { case text, modifier, enter }

    private static let accents: [String: [String]] = [
        "a": ["à", "â", "ä", "æ", "á"], "e": ["é", "è", "ê", "ë", "ɛ"],
        "g": ["ɣ", "ǧ"], "c": ["ç", "č"], "d": ["ḍ"], "h": ["ḥ"],
        "r": ["ṛ"], "s": ["ṣ"], "t": ["ṭ"], "z": ["ẓ"],
        "u": ["ù", "û", "ü", "ú"], "i": ["î", "ï", "í"], "o": ["ô", "ö", "œ", "ó"],
        "y": ["ÿ"], "'": ["’", "‘", "ʼ"], ".": ["…", "!", "?", ":", ";"],
        "-": ["–", "—", "‑"], "\"": ["«", "»", "“", "”"], "€": ["$", "£", "¥"]
    ]
    private static let emojiRows = [
        ["😀", "😂", "🙂", "😉", "😊", "😍", "🥰", "😎", "🤔", "😭"],
        ["👍", "👏", "🙏", "🤝", "💪", "👌", "🙌", "🤞", "👋", "✌️"],
        ["❤️", "💙", "✨", "🔥", "🎉", "✅", "💬", "⭐", "🌍", "⛰️"]
    ]
    private static let background = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.09, green: 0.07, blue: 0.16, alpha: 1)
            : UIColor(red: 0.90, green: 0.88, blue: 0.98, alpha: 1)
    }
    private static let keyFace = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.20, green: 0.17, blue: 0.30, alpha: 1) : .white
    }
    private static let modifierFace = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.31, green: 0.25, blue: 0.47, alpha: 1)
            : UIColor(red: 0.79, green: 0.75, blue: 0.92, alpha: 1)
    }
    private static let actionFace = UIColor(red: 0.32, green: 0.20, blue: 0.66, alpha: 1)
    private let lexicon = Lexicon(bundledURL: Bundle.main.url(forResource: "lexicon", withExtension: "sqlite"))
    private let spellChecker = UITextChecker()
    private let stack = UIStackView()
    private let suggestions = UIStackView()
    private let rows = UIStackView()
    private var page: Page = .letters
    private var shift: Shift = .lower
    private var manualCaseContext: String?
    private var shiftTap: TimeInterval?
    private var suggestionTask: Task<Void, Never>?
    private var deleteTask: Task<Void, Never>?
    private var popup: AccentPopup?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Self.background
        view.isOpaque = true
        stack.axis = .vertical
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        suggestions.axis = .horizontal
        suggestions.spacing = 4
        suggestions.distribution = .fillEqually
        rows.axis = .vertical
        rows.spacing = 5
        rows.distribution = .fillEqually
        view.addSubview(stack)
        stack.addArrangedSubview(suggestions)
        stack.addArrangedSubview(rows)
        let height = view.heightAnchor.constraint(equalToConstant: 288)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            height,
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -5),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -5),
            suggestions.heightAnchor.constraint(equalToConstant: 37)
        ])
        syncShift()
        buildRows()
        refreshSuggestions()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        syncShift()
        buildRows()
        refreshSuggestions()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        dismissAccent()
        stopDeleting()
        suggestionTask?.cancel()
        Task { await lexicon.releaseMemory() }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        dismissAccent()
        Task { await lexicon.releaseMemory() }
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        if isViewLoaded { refreshAfterInput() }
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        if isViewLoaded { refreshAfterInput() }
    }

    private func refreshAfterInput() {
        if syncShift(), page == .letters { buildRows() }
        refreshSuggestions()
    }

    @discardableResult
    private func syncShift() -> Bool {
        guard shift != .locked else { return false }
        guard deleteTask == nil else { return false }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        guard manualCaseContext != before else { return false }
        manualCaseContext = nil
        let auto: Bool
        switch textDocumentProxy.autocapitalizationType ?? .sentences {
        case .none: auto = false
        case .allCharacters: auto = true
        case .words: auto = before.last?.isWhitespace ?? true
        case .sentences:
            let last = before.last
            let lastNonSpace = before.last(where: { !$0.isWhitespace })
            auto = before.isEmpty || last?.isNewline == true ||
                (last?.isWhitespace == true && (lastNonSpace.map { ".!?".contains($0) } ?? true))
        @unknown default: auto = false
        }
        let desired: Shift = auto ? .upper : .lower
        guard shift != desired else { return false }
        shift = desired
        return true
    }

    private func switchPage(_ destination: Page) {
        dismissAccent()
        stopDeleting()
        page = destination
        buildRows()
        refreshSuggestions()
    }

    private func buildRows() {
        clear(rows)
        if page == .letters {
            addRow(Array("1234567890").map { character(String($0), small: true) })
            addRow(Array("azertyuiop").map { character(String($0)) })
            addRow(Array("qsdfghjklm").map { character(String($0)) })
            let title = shift == .locked ? "⇪" : shift == .upper ? "⬆︎" : "⇧"
            addRow([key(title, label: shift == .locked ? "Majuscules verrouillées" : "Majuscule",
                        kind: .modifier) { [weak self] in self?.toggleShift() }]
                + Array("wxcvbn").map { character(String($0)) } + [character("'"), backspace()])
        } else if page == .numbers {
            addRow(Array("1234567890").map { character(String($0)) })
            addRow(["@", "#", "€", "$", "%", "&", "-", "+", "(", ")"].map { character($0) })
            addRow([key("=\\<", label: "Autres symboles", kind: .modifier) { [weak self] in self?.switchPage(.symbols) }]
                + ["/", "*", "\"", ":", ";", "!", "?"].map { character($0) } + [backspace()])
            addRow(["[", "]", "{", "}", "=", "_", "\\", "|", "~", "^"].map { character($0) })
        } else if page == .symbols {
            addRow(["[", "]", "{", "}", "<", ">", "≤", "≥", "≠", "≈"].map { character($0) })
            addRow(["£", "¥", "¢", "§", "©", "®", "™", "°", "•", "…"].map { character($0) })
            addRow(["«", "»", "“", "”", "‘", "’", "–", "—", "¿", "¡"].map { character($0) })
            addRow([key("123", label: "Chiffres", kind: .modifier) { [weak self] in self?.switchPage(.numbers) }]
                + ["÷", "×", "±", "√", "∞", "✓", "→"].map { character($0) } + [backspace()])
        } else {
            for row in Self.emojiRows { addRow(row.map { character($0) }) }
        }
        let letters = page == .letters
        let mode = key(letters ? "123" : "ABC", label: letters ? "Chiffres et symboles" : "AZERTY",
                       kind: .modifier) { [weak self] in self?.switchPage(letters ? .numbers : .letters) }
        let emoji = key(page == .emoji ? "ABC" : "☺", label: "Émojis", kind: .modifier) { [weak self] in
            guard let self else { return }
            self.switchPage(self.page == .emoji ? .letters : .emoji)
        }
        var bottom = [mode]
        if needsInputModeSwitchKey {
            let globe = key("🌐", label: "Changer de clavier", kind: .modifier)
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            bottom.append(globe)
        }
        if page != .emoji { bottom.append(emoji) }
        bottom.append(character(","))
        let space = key("FR · EN · KAB", label: "Espace", kind: .modifier) { [weak self] in self?.insert(" ") }
        space.titleLabel?.adjustsFontSizeToFitWidth = true
        bottom += [space, character("."), key("↵", label: "Retour", kind: .enter) { [weak self] in self?.insert("\n") }]
        if page == .emoji { bottom.append(backspace()) }
        addRow(bottom, wide: space)
    }

    private func toggleShift() {
        let now = ProcessInfo.processInfo.systemUptime
        if let shiftTap, now - shiftTap < 0.33, shift != .locked {
            shift = .locked
            self.shiftTap = nil
        } else {
            shift = shift == .lower ? .upper : .lower
            shiftTap = now
        }
        manualCaseContext = textDocumentProxy.documentContextBeforeInput ?? ""
        buildRows()
    }

    private func character(_ value: String, small: Bool = false) -> UIButton {
        let display = page == .letters && shift != .lower ? value.uppercased() : value
        let button = key(display, size: small ? 15 : 21) { [weak self] in self?.insert(display) }
        guard let variants = Self.accents[value] else { return button }
        let options = display == value ? variants : variants.map { $0.uppercased() }
        button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(showAccents(_:))))
        button.accessibilityCustomActions = options.map { option in
            UIAccessibilityCustomAction(name: option) { [weak self] _ in
                self?.insert(option)
                return true
            }
        }
        if page == .letters, let marker = options.first(where: { option in
            option.first.map { "ɛɣčǧḍḥṛṣṭẓƐƔČǦḌḤṚṢṬẒ".contains($0) } ?? false
        }) {
            let hint = UILabel()
            hint.text = marker
            hint.textColor = .secondaryLabel
            hint.font = .systemFont(ofSize: 8, weight: .semibold)
            hint.isUserInteractionEnabled = false
            hint.isAccessibilityElement = false
            hint.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(hint)
            NSLayoutConstraint.activate([hint.topAnchor.constraint(equalTo: button.topAnchor, constant: 1),
                                         hint.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -2)])
        }
        return button
    }

    private func key(_ title: String, label: String? = nil, kind: KeyKind = .text,
                     size: CGFloat? = nil, action: (() -> Void)? = nil) -> UIButton {
        var config = UIButton.Configuration.filled()
        let font = UIFont.systemFont(ofSize: size ?? (kind == .text ? 18 : 14), weight: .semibold)
        var attributes = AttributeContainer()
        attributes.font = font
        config.attributedTitle = AttributedString(title, attributes: attributes)
        config.baseBackgroundColor = kind == .enter ? Self.actionFace : kind == .modifier ? Self.modifierFace : Self.keyFace
        config.baseForegroundColor = kind == .enter ? .white : .label
        config.background.cornerRadius = 7
        config.cornerStyle = .fixed
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 1, bottom: 0, trailing: 1)
        let button = UIButton(configuration: config)
        button.accessibilityLabel = label ?? title
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.55
        if let action { button.addAction(UIAction { _ in action() }, for: .touchUpInside) }
        return button
    }

    private func addRow(_ keys: [UIButton], wide: UIButton? = nil) {
        let row = UIStackView(arrangedSubviews: keys)
        row.spacing = 4
        if let wide, let first = keys.first, first !== wide {
            for key in keys where key !== wide && key !== first {
                key.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true
            }
            wide.widthAnchor.constraint(equalTo: first.widthAnchor, multiplier: 3.8).isActive = true
        } else {
            row.distribution = .fillEqually
        }
        rows.addArrangedSubview(row)
    }

    private func clear(_ stack: UIStackView) {
        for child in stack.arrangedSubviews { child.removeFromSuperview() }
    }

    private func backspace() -> UIButton {
        let button = key("⌫", label: "Effacer", kind: .modifier) { [weak self] in self?.deleteOnce() }
        button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(repeatDelete(_:))))
        return button
    }

    private func deleteOnce() {
        shiftTap = nil
        manualCaseContext = nil
        textDocumentProxy.deleteBackward()
        refreshAfterInput()
    }

    @objc private func repeatDelete(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            stopDeleting()
            deleteTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self else { return }
                    self.textDocumentProxy.deleteBackward()
                    self.refreshSuggestions()
                    try? await Task.sleep(for: .milliseconds(90))
                }
            }
        case .ended, .cancelled, .failed:
            stopDeleting()
            refreshAfterInput()
        default: break
        }
    }

    private func stopDeleting() {
        deleteTask?.cancel()
        deleteTask = nil
    }

    @objc private func showAccents(_ gesture: UILongPressGestureRecognizer) {
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            guard let key = gesture.view as? UIButton, let title = key.accessibilityLabel,
                  let variants = Self.accents[title.lowercased()] else { return }
            let options = title == title.lowercased() ? variants : variants.map { $0.uppercased() }
            let accent = AccentPopup(letters: options, source: key.convert(key.bounds, to: view), bounds: view.bounds)
            popup = accent
            view.addSubview(accent)
            accent.track(location, initial: true)
        case .changed:
            popup?.track(location)
        case .ended:
            let choice = popup?.choice
            dismissAccent()
            if let choice { insert(choice) }
        case .cancelled, .failed: dismissAccent()
        default: break
        }
    }

    private func dismissAccent() {
        popup?.removeFromSuperview()
        popup = nil
    }

    private func insert(_ text: String) {
        let proxy = textDocumentProxy
        if hasFullAccess, text.count == 1, let character = text.first,
           !character.isLetter, !character.isNumber, !"'’".contains(character),
           proxy.selectedText == nil, proxy.documentContextAfterInput?.first?.isLetter != true {
            let context = WordContext(proxy.documentContextBeforeInput)
            if !context.prefix.isEmpty { Task { await lexicon.learn(context.prefix, after: context.previous) } }
        }
        shiftTap = nil
        manualCaseContext = nil
        proxy.insertText(text)
        refreshAfterInput()
    }

    private func showLanguages() {
        clear(suggestions)
        let label = UILabel()
        label.text = "FRANÇAIS   ·   ENGLISH   ·   TAQBAYLIT"
        label.font = .systemFont(ofSize: 10, weight: .bold)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.accessibilityLabel = "Français, anglais et kabyle actifs"
        suggestions.addArrangedSubview(label)
    }

    private func refreshSuggestions() {
        suggestionTask?.cancel()
        let proxy = textDocumentProxy
        let document = proxy.documentIdentifier
        let context = WordContext(proxy.documentContextBeforeInput)
        let openAccess = hasFullAccess
        let suggest = page == .letters && proxy.selectedText == nil &&
            proxy.documentContextAfterInput?.first?.isLetter != true &&
            proxy.autocorrectionType != .no && proxy.keyboardType != .emailAddress &&
            proxy.keyboardType != .URL && proxy.keyboardType != .asciiCapableNumberPad
        guard suggest else { showLanguages(); return }
        if suggestions.arrangedSubviews.isEmpty { showLanguages() }
        suggestionTask = Task { [weak self] in
            guard let self else { return }
            let dictionary = await self.lexicon.suggestions(for: context, fullAccess: openAccess)
            guard !Task.isCancelled, self.page == .letters, self.textDocumentProxy.documentIdentifier == document,
                  self.textDocumentProxy.selectedText == nil,
                  self.textDocumentProxy.documentContextAfterInput?.first?.isLetter != true,
                  WordContext(self.textDocumentProxy.documentContextBeforeInput) == context else { return }
            let words = self.mergedSuggestions(dictionary, context: context)
            self.clear(self.suggestions)
            if words.isEmpty { self.showLanguages(); return }
            for word in words {
                let key = self.key(word, label: "Suggestion : " + word, size: 15) { [weak self] in
                    self?.accept(word, context: context, document: document)
                }
                self.suggestions.addArrangedSubview(key)
            }
        }
    }

    private func mergedSuggestions(_ words: [String], context: WordContext) -> [String] {
        let prefix = context.prefix
        guard (2...24).contains(prefix.count) else { return words }
        let range = NSRange(prefix.startIndex..<prefix.endIndex, in: prefix)
        let available = UITextChecker.availableLanguages
        // Alternate the order using the preceding word, without locking the keyboard to one language.
        let previous = WordContext.key(context.previous)
        let englishFirst = ["the", "a", "i", "you", "we", "with", "and", "my", "is"].contains(previous)
        let order = englishFirst ? ["en", "fr"] : ["fr", "en"]
        var standard: [[String]] = []
        for language in order {
            guard let locale = available.first(where: { $0 == language || $0.hasPrefix(language + "_") || $0.hasPrefix(language + "-") }) else { continue }
            let results = spellChecker.completions(forPartialWordRange: range, in: prefix, language: locale) ?? []
            standard.append(Array(results.prefix(4)))
        }
        var output: [String] = []
        var seen = Set([WordContext.key(prefix)])
        func add(_ word: String) {
            guard output.count < 3, seen.insert(WordContext.key(word)).inserted else { return }
            output.append(word)
        }
        // Keep local dictionary suggestions (including Kabyle) eligible before generic completions.
        for word in words.prefix(2) { add(word) }
        for index in 0..<4 {
            for candidates in standard where candidates.indices.contains(index) { add(candidates[index]) }
        }
        for word in words { add(word) }
        if output.count < 3 && !output.isEmpty { output.insert(prefix, at: 0) }
        return output
    }

    private func accept(_ word: String, context: WordContext, document: UUID) {
        let proxy = textDocumentProxy
        guard proxy.documentIdentifier == document, proxy.selectedText == nil,
              proxy.documentContextAfterInput?.first?.isLetter != true,
              WordContext(proxy.documentContextBeforeInput) == context else { return }
        for _ in context.prefix { proxy.deleteBackward() }
        if hasFullAccess { Task { await lexicon.learn(word, after: context.previous) } }
        shiftTap = nil
        manualCaseContext = nil
        proxy.insertText(word + " ")
        refreshAfterInput()
    }
}
