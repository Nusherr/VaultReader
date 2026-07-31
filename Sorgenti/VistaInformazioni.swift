//  VistaInformazioni.swift — Vault Reader
//
//  Il pannello Informazioni, al posto di quello di sistema: icona, versione,
//  firma, il collegamento al progetto e lo stato degli aggiornamenti.

import AppKit
import SwiftUI

struct VistaInformazioni: View {

    @State private var aggiornamenti = Aggiornamenti.condiviso

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 112, height: 112)

                Text("Vault Reader")
                    .font(.system(size: 22, weight: .semibold))

                Text("Versione \(aggiornamenti.versione)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Text("di Lorenzo Pecorale")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Link(destination: Aggiornamenti.progetto) {
                    HStack(spacing: 6) {
                        MarchioGitHub()
                            .frame(width: 15, height: 15)
                        Text("Nusherr/VaultReader")
                    }
                }
                .buttonStyle(.link)
                .font(.callout)
                .padding(.top, 2)
            }
            .padding(.top, 26)
            .padding(.horizontal, 30)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity)

            Divider()

            sezioneAggiornamenti
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)

            Divider()

            Text("Lettore di manga per la cartella dove Vault scarica. "
                 + "Tutta interfaccia nativa, nessuna libreria esterna.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)
                .padding(.vertical, 14)
        }
        .frame(width: 420)
        .task {
            if case .fermo = aggiornamenti.stato {
                await aggiornamenti.controlla()
            }
        }
    }

    // MARK: - Aggiornamenti

    @ViewBuilder
    private var sezioneAggiornamenti: some View {
        switch aggiornamenti.stato {
        case .controllo:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Cerco aggiornamenti…").foregroundStyle(.secondary)
            }

        case .scarico:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sto scaricando la versione nuova…")
                    Text("L'app si chiuderà e si riaprirà da sola.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .disponibile(let rilascio):
            VStack(alignment: .leading, spacing: 10) {
                Label("Disponibile la versione \(rilascio.tag)", systemImage: "arrow.down.circle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)

                if !rilascio.note.isEmpty {
                    ScrollView {
                        Text(rilascio.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 96)
                }

                HStack(spacing: 8) {
                    if aggiornamenti.sostituibile, rilascio.pacchetto != nil {
                        Button("Aggiorna e riavvia") {
                            Task { await aggiornamenti.installa(rilascio) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button("Vedi le note") { NSWorkspace.shared.open(rilascio.pagina) }
                }

                if !aggiornamenti.sostituibile {
                    // Meglio dirlo prima che fallire a metà scambio.
                    Text("L'app sta in una cartella dove non posso scrivere: "
                         + "scarica l'aggiornamento a mano, o spostala altrove.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

        case .errore(let dettaglio):
            VStack(alignment: .leading, spacing: 6) {
                Label("Non sono riuscito a controllare", systemImage: "exclamationmark.triangle")
                Text(dettaglio)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Riprova") { Task { await aggiornamenti.controlla() } }
            }

        case .fermo, .aggiornato:
            HStack {
                Label("Sei alla versione più recente", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Controlla") { Task { await aggiornamenti.controlla() } }
            }
        }
    }
}

/// Il marchio GitHub, disegnato dal suo vettore: macOS legge gli SVG da sé,
/// quindi resta nitido a qualunque misura invece di essere un'immagine sgranata.
struct MarchioGitHub: View {

    var body: some View {
        if let marchio = Self.immagine {
            Image(nsImage: marchio)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            // Se la risorsa manca, meglio un simbolo di sistema che un buco.
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
    }

    private static let immagine: NSImage? = {
        guard let file = Bundle.main.url(forResource: "github", withExtension: "svg"),
              let marchio = NSImage(contentsOf: file) else { return nil }
        // Da modello prende il colore del testo, e segue chiaro e scuro.
        marchio.isTemplate = true
        return marchio
    }()
}
