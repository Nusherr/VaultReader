//  App.swift — Vault Reader
//
//  Una finestra sola: libreria, scheda del manga e lettura si susseguono
//  dentro la stessa pila di navigazione, come chiesto.

import AppKit
import SwiftUI

@main
struct VaultReaderApp: App {

    @State private var libreria = Libreria()
    @Environment(\.openWindow) private var apriFinestra

    var body: some Scene {
        WindowGroup {
            VistaPrincipale()
                .environment(libreria)
                .frame(minWidth: 860, minHeight: 580)
                // Un controllo al giorno, in sottofondo: se non trova niente
                // non si fa sentire.
                .task { await Aggiornamenti.condiviso.controllaSePassatoUnGiorno() }
        }
        .defaultSize(width: 1160, height: 800)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("Informazioni su Vault Reader") { apriFinestra(id: "informazioni") }
            }
            // "Nuovo documento" non ha senso: qui non si crea niente.
            CommandGroup(replacing: .newItem) {
                Button("Aggiungi cartella…") { libreria.aggiungi(Pannelli.cartelle()) }
                    .keyboardShortcut("o")
                Button("Aggiorna libreria") { libreria.aggiorna() }
                    .keyboardShortcut("r")
            }
            CommandGroup(replacing: .help) {
                Button("Vault Reader su GitHub") {
                    NSWorkspace.shared.open(Aggiornamenti.progetto)
                }
                Button("Cerca aggiornamenti…") {
                    apriFinestra(id: "informazioni")
                    Task { await Aggiornamenti.condiviso.controlla() }
                }
            }
        }

        Window("Informazioni su Vault Reader", id: "informazioni") {
            VistaInformazioni()
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)

        Settings {
            VistaImpostazioni()
                .environment(libreria)
        }
    }

}

struct VistaImpostazioni: View {

    @Environment(Libreria.self) private var libreria
    @AppStorage("sensoPredefinito") private var senso = SensoLettura.destraSinistra.rawValue
    @AppStorage("doppiaPagina") private var doppia = true
    @State private var scelte: Set<URL> = []

    var body: some View {
        Form {
            Section("Cartelle della libreria") {
                // Elenco con più e meno sotto: lo schema che macOS usa ovunque
                // si gestisca una lista di cartelle.
                List(selection: $scelte) {
                    ForEach(libreria.radici, id: \.self) { cartella in
                        HStack(spacing: 8) {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(cartella.lastPathComponent)
                                Text(cartella.deletingLastPathComponent()
                                        .path(percentEncoded: false))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                            }
                        }
                        .tag(cartella)
                    }
                }
                .frame(minHeight: 128)
                .overlay {
                    if libreria.radici.isEmpty {
                        Text("Nessuna cartella")
                            .foregroundStyle(.tertiary)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        libreria.aggiungi(Pannelli.cartelle())
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("Aggiungi una cartella")

                    Button {
                        scelte.forEach(libreria.togli)
                        scelte = []
                    } label: {
                        Image(systemName: "minus")
                    }
                    .disabled(scelte.isEmpty)
                    .help("Toglie dalla libreria le cartelle scelte. I file restano dove sono.")

                    Spacer()
                    Text("\(Frasi.manga(libreria.manga.count)) trovati")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Lettura") {
                Picker("Senso predefinito", selection: $senso) {
                    ForEach(SensoLettura.allCases) { verso in
                        Text(verso.descrizione).tag(verso.rawValue)
                    }
                }
                Toggle("Due pagine affiancate", isOn: $doppia)
                Text("Vale per i manga che apri d'ora in poi: quelli già letti si ricordano la scelta fatta su di loro.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 470)
    }
}
