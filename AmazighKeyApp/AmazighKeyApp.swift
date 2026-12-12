import SwiftUI

@main
struct AmazighKeyApp: App {
    var body: some Scene {
        WindowGroup {
            ActivationView()
        }
    }
}

private struct ActivationView: View {
    @State private var sample = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("AZERTY · FR, EN, KAB", systemImage: "keyboard.fill")
                        .font(.headline)
                    Text("Les trois langues sont actives dans le même clavier. Aucune langue à sélectionner.")
                }
                Section("Activer une seule fois") {
                    Text("Réglages → Général → Clavier → Claviers → Ajouter un clavier → AmazighKey.")
                    Text("Dans Messages, Notes ou toute autre app, maintenez le globe et choisissez AmazighKey. L’accès complet n’est pas requis pour taper ou obtenir les suggestions de base.")
                        .foregroundStyle(.secondary)
                }
                Section("Essayer le clavier") {
                    TextField("Bonjour, hello, azul…", text: $sample, axis: .vertical)
                        .lineLimit(2...4)
                    Text("Maintenez E ou G pour choisir ɛ ou ɣ. La rangée de chiffres est toujours visible sur l’AZERTY.")
                        .foregroundStyle(.secondary)
                }
                Section("Dictionnaire") {
                    Text("Suggestions kabyles : mots et comptes adaptés de KabLex (AƔBALU), d’après boffire/kabyle-g2p-training-data.")
                        .font(.footnote)
                    if let source = URL(string: "https://huggingface.co/datasets/agbalu/KabLex"),
                       let license = URL(string: "https://creativecommons.org/licenses/by/4.0/") {
                        Link("KabLex (source)", destination: source)
                        Link("Licence CC BY 4.0", destination: license)
                    }
                }
            }
            .navigationTitle("AmazighKey")
        }
    }
}
