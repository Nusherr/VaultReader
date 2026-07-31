//  VistaManga.swift — Vault Reader
//
//  La scheda di una serie: copertina, dove eri arrivato e l'elenco dei
//  capitoli con lo stato di ciascuno.

import AppKit
import SwiftUI

struct VistaManga: View {

    let manga: Manga

    @Environment(Navigazione.self) private var navigazione
    @State private var copertina: CGImage?

    private var avanzamento: Avanzamento { .condiviso }

    var body: some View {
        // L'intestazione sta fuori dalla lista di proposito: dentro, la riga
        // che contiene il collegamento «Riprendi» diventa una riga di
        // navigazione e si accende tutta di blu al clic.
        VStack(spacing: 0) {
            intestazione
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 20)

            Divider()

            List {
                Section("Capitoli") {
                    ForEach(manga.capitoli) { capitolo in
                        RigaCapitolo(manga: manga, capitolo: capitolo)
                    }
                }
            }
            .listStyle(.inset)
        }
        .navigationTitle(manga.nome)
        .navigationSubtitle(sottotitolo)
        .toolbar {
            ToolbarItem {
                Menu {
                    Picker("Senso di lettura", selection: sensoScelto) {
                        ForEach(SensoLettura.allCases) { verso in
                            Text(verso.descrizione).tag(verso)
                        }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Button("Segna tutti come letti") { avanzamento.segnaTutti(manga, letti: true) }
                    Button("Segna tutti come da leggere") { avanzamento.segnaTutti(manga, letti: false) }
                    Button("Dimentica la lettura") { avanzamento.azzera(manga) }
                    Divider()
                    Button("Mostra nel Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([manga.cartella])
                    }
                } label: {
                    Label("Altro", systemImage: "ellipsis.circle")
                }
            }
        }
        .task(id: manga.capitoli.first?.id) {
            copertina = await Copertine.condivise.copertina(manga)
        }
    }

    private var tuttiLetti: Bool {
        !manga.capitoli.isEmpty && avanzamento.capitoliLetti(manga) >= manga.capitoli.count
    }

    private func etichettaLettura(_ capitolo: Capitolo) -> String {
        if tuttiLetti { return "Rileggi dal \(capitolo.titolo.lowercased())" }
        guard avanzamento.iniziato(manga) else { return "Comincia a leggere" }
        return "Riprendi dal \(capitolo.titolo.lowercased())"
    }

    private var sensoScelto: Binding<SensoLettura> {
        Binding(
            get: { avanzamento.senso(manga) },
            set: { avanzamento.imposta(manga, senso: $0) })
    }

    private var sottotitolo: String {
        let letti = avanzamento.capitoliLetti(manga)
        let totale = manga.capitoli.count
        if letti >= totale { return "Finito · \(Frasi.capitoli(totale))" }
        if letti == 0 { return Frasi.capitoli(totale) }
        return "\(Frasi.capitoli(totale)) · \(letti) \(letti == 1 ? "letto" : "letti")"
    }

    // MARK: - Intestazione

    private var intestazione: some View {
        HStack(alignment: .top, spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                if let copertina {
                    Image(decorative: copertina, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
            .frame(width: 148, height: 222)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)

            VStack(alignment: .leading, spacing: 10) {
                Text(manga.nome)
                    .font(.system(size: 28, weight: .semibold))
                    .lineLimit(2)

                Text((manga.cartella.path(percentEncoded: false) as NSString)
                        .abbreviatingWithTildeInPath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if avanzamento.iniziato(manga) {
                    ProgressView(value: avanzamento.avanzamento(manga))
                        .controlSize(.small)
                        .frame(maxWidth: 260)
                }

                HStack(spacing: 10) {
                    if let capitolo = avanzamento.daRiprendere(manga) {
                        Button {
                            navigazione.apri(.lettura(manga: manga.id, capitolo: capitolo.id))
                        } label: {
                            Label(etichettaLettura(capitolo), systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)

                        // Il pulsante accanto agisce sullo stesso capitolo del
                        // pulsante grande, non su tutta la serie: serve a
                        // saltare un capitolo già letto altrove, e allora
                        // «Riprendi» passa da solo al successivo. Segnare tutta
                        // la serie sta nel menu «…», dove non si preme per sbaglio.
                        let letto = avanzamento.stato(manga, capitolo)?.letto == true
                        Button {
                            avanzamento.segna(manga, capitolo, letto: !letto)
                        } label: {
                            Label(letto ? "Segna da leggere" : "Segna letto",
                                  systemImage: letto ? "arrow.uturn.backward.circle" : "checkmark.circle")
                        }
                        .help(letto
                              ? "Riporta il \(capitolo.titolo.lowercased()) fra quelli da leggere"
                              : "Segna letto il \(capitolo.titolo.lowercased()) e passa al successivo")
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

}

/// Una riga dell'elenco dei capitoli.
///
/// Non è un collegamento di navigazione ma un pulsante: dentro una lista il
/// collegamento passa per la selezione della riga, che tornando indietro
/// rimane accesa e impedisce di riaprire lo stesso capitolo.
private struct RigaCapitolo: View {

    let manga: Manga
    let capitolo: Capitolo

    @Environment(Navigazione.self) private var navigazione
    @State private var sotto = false

    private var avanzamento: Avanzamento { .condiviso }

    var body: some View {
        let stato = avanzamento.stato(manga, capitolo)
        let letto = stato?.letto == true

        HStack(spacing: 12) {
            // Il segno di spunta sta fuori dal pulsante grande, altrimenti
            // cliccarlo aprirebbe il capitolo invece di cambiargli stato.
            Button {
                avanzamento.segna(manga, capitolo, letto: !letto)
            } label: {
                Image(systemName: simbolo(stato))
                    .font(.system(size: 16))
                    .foregroundStyle(letto ? Color.accentColor : .secondary)
                    .frame(width: 20)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(letto ? "Segna come da leggere" : "Segna come letto")

            Button {
                navigazione.apri(.lettura(manga: manga.id, capitolo: capitolo.id))
            } label: {
                HStack(spacing: 12) {
                    Text(capitolo.titolo)
                        .foregroundStyle(letto ? .secondary : .primary)

                    Spacer(minLength: 12)

                    Text(descrizione(stato))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(sotto ? Color.primary.opacity(0.07) : .clear,
                    in: RoundedRectangle(cornerRadius: 6))
        .onHover { sotto = $0 }
        .contextMenu {
            Button(letto ? "Segna come da leggere" : "Segna come letto") {
                avanzamento.segna(manga, capitolo, letto: !letto)
            }
            Button("Mostra nel Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([capitolo.file])
            }
        }
    }

    private func simbolo(_ stato: StatoCapitolo?) -> String {
        guard let stato else { return "circle" }
        if stato.letto { return "checkmark.circle.fill" }
        return stato.pagina > 0 ? "circle.lefthalf.filled" : "circle"
    }

    private func descrizione(_ stato: StatoCapitolo?) -> String {
        if let stato, stato.letto { return "letto" }
        if let stato, stato.pagina > 0, stato.pagine > 0 {
            return "pag. \(stato.pagina + 1) di \(stato.pagine)"
        }
        return capitolo.dimensione.formatted(.byteCount(style: .file))
    }
}
