import UIKit
import UniformTypeIdentifiers

@MainActor
final class KeyboardViewController: UIInputViewController {
    private struct RewriteTarget: Equatable {
        let document: UUID
        let before: String?
        let after: String?
        let selection: String?
        let text: String
    }

    private struct PendingRewrite {
        let request: RewriteRequest
        let target: RewriteTarget
    }

    private enum Page { case letters, kabyle, symbols, clipboard }

    private static let alternates: [String: [String]] = [
        "a": ["à", "â", "æ", "ä"], "e": ["é", "è", "ê", "ë", "ɛ"], "g": ["ǧ", "ɣ"],
        "c": ["ç", "č"], "d": ["ḍ"], "h": ["ḥ"], "r": ["ṛ"], "s": ["ṣ"], "t": ["ṭ"],
        "z": ["ẓ"], "u": ["ù", "û", "ü"], "i": ["î", "ï"], "o": ["ô", "œ", "ö"]
    ]

    private let lexicon = Lexicon(bundledURL: Bundle.main.url(forResource: "lexicon", withExtension: "sqlite"))
    private let rootStack = UIStackView()
    private let toolbar = UIStackView()
    private let suggestionStrip = UIStackView()
    private let keyRows = UIStackView()
    private let clips = ClipboardGrid()
    private let toast = UILabel()
    private var toastTask: Task<Void, Never>?
    private var suggestionTask: Task<Void, Never>?
    private var popup: AccentPopup?
    private var pending: PendingRewrite?
    private var readyResponse: RewriteResponse?
    private var page: Page = .letters
    private var shift = false

    override func viewDidLoad() {
        super.viewDidLoad()
        RewriteMailbox.registerDarwinBridge()
        NotificationCenter.default.addObserver(
            self, selector: #selector(checkResponse),
            name: Notification.Name(RewriteMailbox.responseSignal), object: nil
        )
        configureLayout()
        render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        render()
        checkResponse()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        dismissAccent()
        suggestionTask?.cancel()
        clips.purge()
        Task { await lexicon.releaseMemory() }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        dismissAccent()
        clips.purge()
        Task { await lexicon.releaseMemory() }
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        if isViewLoaded { refreshSuggestions() }
    }

    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        if isViewLoaded { refreshSuggestions() }
    }

    private func configureLayout() {
        view.backgroundColor = .systemGroupedBackground
        rootStack.axis = .vertical
        rootStack.spacing = 5
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(rootStack)
        let height = view.heightAnchor.constraint(equalToConstant: 267)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            height,
            rootStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 5),
            rootStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -5),
            rootStack.topAnchor.constraint(equalTo: view.topAnchor, constant: 5),
            rootStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -5),
            toolbar.heightAnchor.constraint(equalToConstant: 32),
            suggestionStrip.heightAnchor.constraint(equalToConstant: 31)
        ])
        for strip in [toolbar, suggestionStrip] {
            strip.spacing = 4
            strip.distribution = .fillEqually
            rootStack.addArrangedSubview(strip)
        }
        keyRows.axis = .vertical
        keyRows.distribution = .fillEqually
        keyRows.spacing = 5
        rootStack.addArrangedSubview(keyRows)
        rootStack.addArrangedSubview(clips)
        clips.onClip = { [weak self] in self?.useClip($0) }
        clips.onTranscript = { [weak self] in self?.insert($0) }
        toast.font = .systemFont(ofSize: 13, weight: .semibold)
        toast.textColor = .white
        toast.backgroundColor = .systemIndigo
        toast.textAlignment = .center
        toast.numberOfLines = 2
        toast.layer.cornerRadius = 10
        toast.clipsToBounds = true
        toast.translatesAutoresizingMaskIntoConstraints = false
        toast.isHidden = true
        toast.isUserInteractionEnabled = false
        view.addSubview(toast)
        NSLayoutConstraint.activate([
            toast.leadingAnchor.constraint(equalTo: rootStack.leadingAnchor, constant: 12),
            toast.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor, constant: -12),
            toast.bottomAnchor.constraint(equalTo: rootStack.bottomAnchor, constant: -4),
            toast.heightAnchor.constraint(greaterThanOrEqualToConstant: 37)
        ])
    }

    private func render() {
        clear(toolbar)
        if needsInputModeSwitchKey {
            let globe = button("🌐", label: "Changer de clavier", action: nil)
            globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
            toolbar.addArrangedSubview(globe)
        }
        toolbar.addArrangedSubview(button(page == .kabyle ? "ABC" : "Ɛɣ", label: "Caractères kabyles") { [weak self] in
            guard let self else { return }
            self.setPage(self.page == .kabyle ? .letters : .kabyle)
        })
        toolbar.addArrangedSubview(button(page == .clipboard ? "ABC" : "Collages", label: "Historique et dictée") { [weak self] in
            guard let self else { return }
            self.setPage(self.page == .clipboard ? .letters : .clipboard)
        })
        let rewrite = button(readyResponse == nil ? "Texte" : "Insérer", action: nil)
        let actions = RewriteOperation.allCases.map { operation in
            UIAction(title: operation.title) { [weak self] _ in self?.requestRewrite(operation) }
        }
        let openHost = UIAction(title: "Ouvrir AmazighKey") { [weak self] _ in self?.openHostApp() }
        var entries: [UIMenuElement] = actions
        if readyResponse != nil {
            entries.insert(UIAction(title: "Appliquer au texte") { [weak self] _ in self?.applyRewrite() }, at: 0)
        }
        entries.append(openHost)
        rewrite.menu = UIMenu(children: entries)
        rewrite.showsMenuAsPrimaryAction = true
        toolbar.addArrangedSubview(rewrite)

        keyRows.isHidden = page == .clipboard
        clips.isHidden = page != .clipboard
        if page == .clipboard {
            suggestionStrip.isHidden = true
            if hasFullAccess { clips.refresh() }
            else {
                clips.purge()
                showToast("Autorisez l’accès complet pour ouvrir l’historique.")
            }
        } else {
            clips.purge()
            suggestionStrip.isHidden = false
            renderRows()
            refreshSuggestions()
        }
    }

    private func setPage(_ destination: Page) {
        dismissAccent()
        page = destination
        render()
    }

    private func renderRows() {
        clear(keyRows)
        switch page {
        case .letters:
            addRow(Array("azertyuiop").map { letter(String($0)) })
            addRow(Array("qsdfghjklm").map { letter(String($0)) })
            addRow([
                button(shift ? "⬆︎" : "⇧", label: "Majuscule") { [weak self] in self?.toggleShift() }
            ] + Array("wxcvbn").map { letter(String($0)) } + [letter("'"), backspace()])
        case .kabyle:
            addRow(["ɛ", "ɣ", "č", "ǧ", "ḍ"].map(letter))
            addRow(["ḥ", "ṛ", "ṣ", "ṭ", "ẓ"].map(letter))
            addRow([
                button("⇧", label: "Majuscule") { [weak self] in self?.toggleShift() },
                letter("'"), letter("-"), backspace()
            ])
        case .symbols:
            addRow(Array("1234567890").map { letter(String($0)) })
            addRow(Array("@#€$%&*+-=").map { letter(String($0)) })
            addRow(Array("!?;:\"()").map { letter(String($0)) } + [backspace()])
        case .clipboard:
            return
        }
        let switcher = button(page == .symbols ? "ABC" : "123", label: "Lettres ou chiffres") { [weak self] in
            guard let self else { return }
            self.setPage(self.page == .symbols ? .letters : .symbols)
        }
        let space = button("espace") { [weak self] in self?.insert(" ") }
        addRow([switcher, letter(","), space, letter("."), button("↵", label: "Retour") { [weak self] in
            self?.insert("\n")
        }], space: space)
    }

    private func toggleShift() {
        shift.toggle()
        renderRows()
    }

    private func letter(_ value: String) -> UIButton {
        let display = shift ? value.uppercased() : value
        let key = button(display) { [weak self] in self?.insert(display, consumesShift: true) }
        if let options = Self.alternates[value] {
            key.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:))))
            key.accessibilityCustomActions = options.map { option in
                let choice = shift ? option.uppercased() : option
                return UIAccessibilityCustomAction(name: choice) { [weak self] _ in
                    self?.insert(choice, consumesShift: true)
                    return true
                }
            }
        }
        return key
    }

    private func button(_ title: String, label: String? = nil, action: (() -> Void)?) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.title = title
        config.baseBackgroundColor = .secondarySystemGroupedBackground
        config.baseForegroundColor = .label
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 1, bottom: 0, trailing: 1)
        let key = UIButton(configuration: config)
        key.accessibilityLabel = label ?? title
        if let action { key.addAction(UIAction { _ in action() }, for: .touchUpInside) }
        return key
    }

    private func backspace() -> UIButton {
        button("⌫", label: "Effacer") { [weak self] in
            self?.textDocumentProxy.deleteBackward()
            self?.refreshSuggestions()
        }
    }

    private func addRow(_ keys: [UIButton], space: UIButton? = nil) {
        let row = UIStackView(arrangedSubviews: keys)
        row.spacing = 4
        if let space, let first = keys.first {
            for key in keys where key !== space && key !== first {
                key.widthAnchor.constraint(equalTo: first.widthAnchor).isActive = true
            }
            space.widthAnchor.constraint(equalTo: first.widthAnchor, multiplier: 4).isActive = true
        } else {
            row.distribution = .fillEqually
        }
        keyRows.addArrangedSubview(row)
    }

    private func clear(_ stack: UIStackView) {
        for child in stack.arrangedSubviews { child.removeFromSuperview() }
    }

    @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
        let location = gesture.location(in: view)
        switch gesture.state {
        case .began:
            guard let key = gesture.view as? UIButton,
                  let letter = key.configuration?.title?.lowercased(),
                  let options = Self.alternates[letter] else { return }
            let accent = AccentPopup(
                letters: shift ? options.map { $0.uppercased() } : options,
                source: key.convert(key.bounds, to: view), bounds: view.bounds
            )
            popup = accent
            view.addSubview(accent)
            accent.track(location, initial: true)
        case .changed:
            popup?.track(location)
        case .ended:
            let choice = popup?.choice
            dismissAccent()
            if let choice { insert(choice, consumesShift: true) }
        case .cancelled, .failed:
            dismissAccent()
        default:
            break
        }
    }

    private func dismissAccent() {
        popup?.removeFromSuperview()
        popup = nil
    }

    private func insert(_ text: String, consumesShift: Bool = false) {
        if hasFullAccess, text.count == 1, let character = text.first,
           !character.isLetter, !character.isNumber, !"'’".contains(character),
           textDocumentProxy.selectedText == nil,
           textDocumentProxy.documentContextAfterInput?.first?.isLetter != true {
            let context = WordContext(textDocumentProxy.documentContextBeforeInput)
            if !context.prefix.isEmpty {
                Task { await lexicon.learn(context.prefix, after: context.previous) }
            }
        }
        textDocumentProxy.insertText(text)
        if consumesShift && shift {
            shift = false
            renderRows()
        }
        refreshSuggestions()
    }

    private func refreshSuggestions() {
        suggestionTask?.cancel()
        guard page != .clipboard else { return }
        let proxy = textDocumentProxy
        let document = proxy.documentIdentifier
        let context = WordContext(proxy.documentContextBeforeInput)
        let fullAccess = hasFullAccess
        clear(suggestionStrip)
        guard proxy.selectedText == nil, proxy.documentContextAfterInput?.first?.isLetter != true else { return }
        suggestionTask = Task { [weak self] in
            guard let self else { return }
            let words = await self.lexicon.suggestions(for: context, fullAccess: fullAccess)
            guard !Task.isCancelled, self.page != .clipboard,
                  self.textDocumentProxy.documentIdentifier == document,
                  WordContext(self.textDocumentProxy.documentContextBeforeInput) == context else { return }
            for word in words {
                let key = self.button(word) { [weak self] in
                    self?.accept(word, context: context, document: document)
                }
                self.suggestionStrip.addArrangedSubview(key)
            }
        }
    }

    private func accept(_ word: String, context: WordContext, document: UUID) {
        let proxy = textDocumentProxy
        guard proxy.documentIdentifier == document, proxy.selectedText == nil,
              proxy.documentContextAfterInput?.first?.isLetter != true,
              WordContext(proxy.documentContextBeforeInput) == context else { return }
        for _ in context.prefix { proxy.deleteBackward() }
        proxy.insertText(word + " ")
        if hasFullAccess { Task { await lexicon.learn(word, after: context.previous) } }
        if shift {
            shift = false
            renderRows()
        }
        refreshSuggestions()
    }

    private func requestRewrite(_ operation: RewriteOperation) {
        guard hasFullAccess else { showToast("Autorisez l’accès complet pour traiter le texte."); return }
        let proxy = textDocumentProxy
        let selection = proxy.selectedText
        let before = proxy.documentContextBeforeInput
        let text: String
        if let selection, !selection.isEmpty {
            text = selection
        } else {
            let line = before?.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
            let trimmed = line.dropLast(line.reversed().prefix(while: { $0.isWhitespace }).count)
            if let boundary = trimmed.dropLast().lastIndex(where: { ".!?".contains($0) }) {
                let tail = trimmed[trimmed.index(after: boundary)...]
                text = String(tail.drop(while: { $0.isWhitespace }))
            } else {
                text = String(trimmed)
            }
        }
        guard !text.isEmpty, text.count <= RewriteMailbox.maximumLength else {
            showToast("Sélectionnez entre 1 et 600 caractères.")
            return
        }
        let request = RewriteRequest(operation: operation, text: text)
        let target = RewriteTarget(document: proxy.documentIdentifier, before: before,
                                   after: proxy.documentContextAfterInput, selection: selection, text: text)
        do {
            try RewriteMailbox.send(request)
            pending = PendingRewrite(request: request, target: target)
            readyResponse = nil
            render()
            showToast("Demande envoyée. Ouvrez AmazighKey si nécessaire.")
        } catch {
            showToast("Conteneur partagé inaccessible.")
        }
    }

    private func openHostApp() {
        guard let url = URL(string: "amazighkey://llm"), let extensionContext else {
            showToast("Ouvrez AmazighKey depuis l’écran d’accueil.")
            return
        }
        extensionContext.open(url) { [weak self] success in
            if !success {
                Task { @MainActor [weak self] in
                    self?.showToast("Ouvrez AmazighKey depuis l’écran d’accueil.")
                }
            }
        }
    }

    @objc nonisolated private func checkResponse() {
        Task { @MainActor [weak self] in self?.receiveResponse() }
    }

    private func receiveResponse() {
        guard hasFullAccess, let pending,
              let reply = RewriteMailbox.takeResponse(id: pending.request.id) else { return }
        readyResponse = reply
        render()
        showToast(reply.notice ?? "Texte prêt. Touchez Insérer.")
    }

    private func applyRewrite() {
        guard let pending, let response = readyResponse else { return }
        let proxy = textDocumentProxy
        let target = pending.target
        guard proxy.documentIdentifier == target.document,
              proxy.documentContextBeforeInput == target.before,
              proxy.documentContextAfterInput == target.after,
              proxy.selectedText == target.selection else {
            UIPasteboard.general.string = response.text
            showToast("Champ modifié. Résultat copié — touchez Coller.")
            self.pending = nil
            readyResponse = nil
            render()
            return
        }
        var trailing = ""
        if target.selection == nil, let before = target.before {
            trailing = String(before.reversed().prefix { $0.isWhitespace && !$0.isNewline }.reversed())
            guard before.dropLast(trailing.count).hasSuffix(target.text) else {
                showToast("Sélectionnez le texte à remplacer.")
                return
            }
            for _ in 0..<(target.text.count + trailing.count) { proxy.deleteBackward() }
        }
        proxy.insertText(response.text + trailing)
        self.pending = nil
        readyResponse = nil
        render()
    }

    private func useClip(_ item: ClipItem) {
        if let text = item.text {
            insert(text)
            return
        }
        guard let type = item.type, [UTType.png.identifier, UTType.jpeg.identifier].contains(type) else { return }
        do {
            let original = try ClipboardStore.original(for: item)
            UIPasteboard.general.setItems([[type: original]], options: [.localOnly: true])
            showToast("Copié — touchez Coller")
        } catch {
            showToast("Cette image n’est plus disponible.")
            clips.refresh()
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        toast.text = message
        toast.isHidden = false
        view.bringSubviewToFront(toast)
        UIAccessibility.post(notification: .announcement, argument: message)
        toastTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) }
            catch { return }
            self?.toast.isHidden = true
        }
    }
}
