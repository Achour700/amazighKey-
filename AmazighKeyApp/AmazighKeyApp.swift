import AVFoundation
import SwiftUI
import UIKit

@main
struct AmazighKeyApp: App {
    var body: some Scene {
        WindowGroup { HomeView() }
    }
}

private struct HomeView: View {
    private enum Screen: Hashable { case keyboard, rewrite, clipboard, dictation }

    @Environment(\.scenePhase) private var phase
    @State private var screen: Screen = .keyboard
    @State private var rewrite = RewriteService()
    @State private var clipboard = PasteboardMonitor()
    @State private var speech = SpeechDictation()
    @State private var input = ""
    @State private var sample = ""
    @State private var operation = RewriteOperation.correct
    @State private var monitorEnabled = false
    @State private var speechLocale = "fr-FR"

    var body: some View {
        TabView(selection: $screen) {
            NavigationStack { setupPage }
                .tabItem { Label("Clavier", systemImage: "keyboard") }.tag(Screen.keyboard)
            NavigationStack { rewritePage }
                .tabItem { Label("Texte", systemImage: "text.badge.checkmark") }.tag(Screen.rewrite)
            NavigationStack { clipboardPage }
                .tabItem { Label("Presse-papiers", systemImage: "clipboard") }.tag(Screen.clipboard)
            NavigationStack { dictationPage }
                .tabItem { Label("Dictée", systemImage: "waveform") }.tag(Screen.dictation)
        }
        .onAppear {
            RewriteMailbox.registerDarwinBridge()
            clipboard.refresh()
            Task { await rewrite.processPending() }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: Notification.Name(RewriteMailbox.requestSignal)
        )) { _ in
            Task { @MainActor in
                if phase == .active { await rewrite.processPending() }
            }
        }
        .onOpenURL { url in
            guard url.scheme == "amazighkey", url.host == "llm" else { return }
            screen = .rewrite
            Task { await rewrite.processPending() }
        }
        .onChange(of: phase) { _, value in
            if value == .active {
                clipboard.refresh()
                Task { await rewrite.processPending() }
            }
            if value == .background { speech.stop() }
        }
        .onChange(of: screen) { _, value in
            if value != .dictation { speech.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            speech.stop()
        }
        .task(id: phase == .active && monitorEnabled) {
            if phase == .active && monitorEnabled { await clipboard.monitorForeground() }
        }
    }

    private var setupPage: some View {
        Form {
            Section("Installer le clavier") {
                Text("Réglages → Général → Clavier → Claviers → Ajouter un clavier → AmazighKey.")
                Text("Autorisez l’accès complet pour partager les corrections, le presse-papiers et l’apprentissage avec l’app.")
                Button("Ouvrir les réglages de l’app") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            Section("Essayer AmazighKey") {
                TextField("Azul, bonjour, hello…", text: $sample, axis: .vertical)
                    .lineLimit(2...5)
                Text("Utilisez la touche globe pour choisir AmazighKey.")
            }
        }
        .navigationTitle("AmazighKey")
    }

    private var rewritePage: some View {
        Form {
            Section("Votre texte") {
                TextEditor(text: $input).frame(minHeight: 110).accessibilityLabel("Texte source")
                    .onChange(of: input) { _, value in
                        if value.count > RewriteMailbox.maximumLength {
                            input = String(value.prefix(RewriteMailbox.maximumLength))
                        }
                    }
                Picker("Action", selection: $operation) {
                    ForEach(RewriteOperation.allCases) { Text($0.title).tag($0) }
                }
                Button("Traiter le texte") { Task { await rewrite.run(text: input, operation: operation) } }
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || rewrite.isProcessing)
                if rewrite.isProcessing { ProgressView("Traitement…") }
            }
            if let result = rewrite.latest {
                Section("Résultat") {
                    Text(result.text).textSelection(.enabled)
                    if let notice = result.notice { Text(notice).foregroundStyle(.secondary) }
                    Button("Copier le résultat") { UIPasteboard.general.string = result.text }
                }
            }
        }
        .navigationTitle("Correction")
    }

    private var clipboardPage: some View {
        Form {
            Section("Import") {
                Button("Importer le presse-papiers actuel") { clipboard.importCurrent() }
                Toggle("Surveiller quand l’app est ouverte", isOn: $monitorEnabled)
                    .onChange(of: monitorEnabled) { _, enabled in clipboard.setMonitoring(enabled) }
                Text("Les 30 entrées les plus récentes sont enregistrées sur cet appareil. iOS peut demander une autorisation de collage.")
                    .foregroundStyle(.secondary)
                if let notice = clipboard.notice { Text(notice).foregroundStyle(.secondary) }
            }
            Section("Historique") {
                Text("\(clipboard.count) élément(s)")
                Button("Effacer l’historique", role: .destructive) { clipboard.clear() }
                    .disabled(clipboard.count == 0)
            }
        }
        .navigationTitle("Presse-papiers")
    }

    private var dictationPage: some View {
        Form {
            Section("Reconnaissance locale") {
                Picker("Langue", selection: $speechLocale) {
                    Text("Français").tag("fr-FR")
                    Text("English").tag("en-US")
                }
                .disabled(speech.active || speech.preparing)
                if speech.active {
                    Button("Arrêter", role: .destructive) { speech.finish() }
                } else {
                    Button("Commencer la dictée") { Task { await speech.start(locale: speechLocale) } }
                        .disabled(speech.preparing)
                }
                if let notice = speech.notice { Text(notice).foregroundStyle(.secondary) }
            }
            if !speech.text.isEmpty {
                Section("Transcription") {
                    Text(speech.text).textSelection(.enabled)
                    Button("Envoyer au clavier") { speech.sendToKeyboard() }.disabled(speech.active)
                }
            }
        }
        .navigationTitle("Dictée")
    }
}
