//  VistaLibreria.swift — Vault Reader
//
//  La finestra: barra laterale a sinistra, e a destra una pila di navigazione
//  che va dalla griglia alla scheda del manga fino alla lettura.

import AppKit
import SwiftUI

enum Sezione: Hashable {
    case continua
    case tutti
    case recenti
    case cartella(URL)

    var titolo: String {
        switch self {
        case .continua: "Continua a leggere"
        case .tutti: "Tutti i manga"
        case .recenti: "Recenti"
        case .cartella(let url): url.lastPathComponent
        }
    }
}

enum Destinazione: Hashable {
    case manga(String)
    case lettura(manga: String, capitolo: String)
}

enum OrdineLibreria: String, CaseIterable, Identifiable {
    case nome
    case aggiunti
    case letti
    case capitoli

    var id: String { rawValue }

    var descrizione: String {
        switch self {
        case .nome: "Nome"
        case .aggiunti: "Scaricati di recente"
        case .letti: "Letti di recente"
        case .capitoli: "Numero di capitoli"
        }
    }

    var simbolo: String {
        switch self {
        case .nome: "textformat.abc"
        case .aggiunti: "arrow.down.circle"
        case .letti: "clock"
        case .capitoli: "number"
        }
    }
}

/// Chi decide dove si va.
///
/// Dentro una `List` un collegamento di navigazione è legato alla selezione
/// della riga: tornando indietro la riga resta selezionata, e cliccarla di
/// nuovo non è un cambiamento di selezione — quindi non succede niente, e il
/// capitolo non si riapre finché non si clicca altrove. Comandando la pila a
/// mano il problema non esiste: un clic è un clic.
@MainActor
@Observable
final class Navigazione {
    var percorso: [Destinazione] = []

    func apri(_ dove: Destinazione) { percorso.append(dove) }

    func allaLibreria() { percorso.removeAll() }
}

struct VistaPrincipale: View {

    @Environment(Libreria.self) private var libreria

    // Si parte da "tutti": alla prima apertura non c'è niente in sospeso, e
    // una finestra vuota davanti a una libreria piena è solo scoraggiante.
    @State private var sezione: Sezione? = .tutti
    @State private var navigazione = Navigazione()
    @State private var colonne: NavigationSplitViewVisibility = .automatic
    @State private var ricerca = ""
    @State private var sceltaIniziale = false

    var body: some View {
        @Bindable var navigazione = navigazione
        return NavigationSplitView(columnVisibility: $colonne) {
            List(selection: $sezione) {
                Section("Libreria") {
                    Label("Continua a leggere", systemImage: "play.circle")
                        .tag(Sezione.continua)
                    Label("Tutti i manga", systemImage: "books.vertical")
                        .tag(Sezione.tutti)
                    Label("Recenti", systemImage: "clock")
                        .tag(Sezione.recenti)
                }
                Section {
                    ForEach(libreria.radici, id: \.self) { cartella in
                        Label(cartella.lastPathComponent, systemImage: "folder")
                            .tag(Sezione.cartella(cartella))
                            .help(cartella.path(percentEncoded: false))
                            .contextMenu {
                                Button("Mostra nel Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([cartella])
                                }
                                Divider()
                                Button("Togli dalla libreria") { togli(cartella) }
                            }
                    }
                    if libreria.radici.isEmpty {
                        Text("Nessuna cartella")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
                } header: {
                    HStack {
                        Text("Cartelle")
                        Spacer()
                        Button {
                            libreria.aggiungi(Pannelli.cartelle())
                        } label: {
                            Image(systemName: "plus")
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Aggiungi una cartella alla libreria")
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 300)
        } detail: {
            NavigationStack(path: $navigazione.percorso) {
                // La ricerca sta qui e non sulla finestra intera: attaccata
                // fuori, il campo restava in barra anche mentre leggevi un
                // capitolo, dove cercare fra i manga non vuol dire niente.
                VistaLibreria(sezione: sezione ?? .tutti)
                    .navigationDestination(for: Destinazione.self) { destinazione in
                        switch destinazione {
                        case .manga(let id):
                            if let manga = libreria.manga(id: id) {
                                VistaManga(manga: manga)
                            }
                        case .lettura(let idManga, let idCapitolo):
                            if let manga = libreria.manga(id: idManga),
                               let capitolo = manga.capitolo(id: idCapitolo) {
                                VistaLettore(manga: manga, capitolo: capitolo, colonne: $colonne)
                            }
                        }
                    }
            }
        }
        .environment(navigazione)
        // Cambiando sezione si torna alla griglia: restare dentro un capitolo
        // mentre a sinistra si sceglie altro non avrebbe senso.
        .onChange(of: sezione) { navigazione.allaLibreria() }
        // Finita la prima scansione, chi ha già qualcosa a metà lo trova
        // davanti senza cercarlo.
        .task(id: libreria.stoLeggendo) {
            guard !libreria.stoLeggendo, !sceltaIniziale else { return }
            sceltaIniziale = true
            if !Avanzamento.condiviso.inCorso(fra: libreria.manga).isEmpty {
                sezione = .continua
            }
        }
    }

    /// Togliendo la cartella che si sta guardando si resterebbe su una sezione
    /// che non esiste più: si torna alla libreria intera.
    private func togli(_ cartella: URL) {
        if case .cartella(let scelta) = sezione, scelta == cartella { sezione = .tutti }
        navigazione.allaLibreria()
        libreria.togli(cartella)
    }
}

struct VistaLibreria: View {

    @Environment(Libreria.self) private var libreria
    @Environment(Navigazione.self) private var navigazione
    @Environment(\.openWindow) private var apriFinestra
    @AppStorage("ordineLibreria") private var ordineScelto = OrdineLibreria.nome.rawValue

    let sezione: Sezione
    @State private var ricerca = ""

    private var ordine: OrdineLibreria {
        OrdineLibreria(rawValue: ordineScelto) ?? .nome
    }

    private var avanzamento: Avanzamento { .condiviso }

    private var elenco: [Manga] {
        // Mentre cerchi si guarda in tutta la libreria: chiedere «berserk»
        // stando su «Continua a leggere» e non trovarlo perché non l'hai ancora
        // cominciato sarebbe una risposta inutile.
        guard ricerca.isEmpty else {
            return disposti(libreria.manga.filter { corrisponde($0.nome) })
        }

        return switch sezione {
        // Queste due sezioni hanno già il loro ordine, che è il tempo: metterle
        // in fila per nome vorrebbe dire togliergli il senso.
        case .continua: avanzamento.inCorso(fra: libreria.manga)
        case .recenti: avanzamento.recenti(fra: libreria.manga)
        case .tutti: disposti(libreria.manga)
        case .cartella(let url):
            disposti(libreria.manga.filter { $0.cartella.path.hasPrefix(url.path) })
        }
    }

    /// Cerca senza pretendere maiuscole né accenti giusti: «berserk» trova
    /// «Berserk», «citta» trova «Città».
    private func corrisponde(_ nome: String) -> Bool {
        nome.range(of: ricerca, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private func disposti(_ manga: [Manga]) -> [Manga] {
        switch ordine {
        case .nome:
            manga.sorted { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }
        case .aggiunti:
            manga.sorted { $0.aggiornato > $1.aggiornato }
        case .letti:
            // Prima quelli aperti di recente, e in coda quelli mai toccati:
            // senza una data da confrontare, l'ordine fra loro è il nome.
            avanzamento.recenti(fra: manga, quanti: .max)
                + manga.filter { !avanzamento.iniziato($0) }
                    .sorted { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }
        case .capitoli:
            manga.sorted { $0.capitoli.count > $1.capitoli.count }
        }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 24)],
                alignment: .leading, spacing: 28
            ) {
                ForEach(elenco) { manga in
                    NavigationLink(value: Destinazione.manga(manga.id)) {
                        TesseraManga(manga: manga)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { menu(manga) }
                }
            }
            .padding(26)
        }
        .searchable(text: $ricerca, prompt: "Cerca fra i manga")
        .navigationTitle(sezione.titolo)
        .navigationSubtitle(sottotitolo)
        .overlay { if elenco.isEmpty { vuota } }
        .toolbar {
            // Compare solo quando c'è davvero una versione nuova: un pulsante
            // che non ha niente da dire è ingombro.
            if let nuova = Aggiornamenti.condiviso.disponibile {
                ToolbarItem {
                    Button {
                        apriFinestra(id: "informazioni")
                    } label: {
                        Label("Aggiornamento \(nuova.tag)", systemImage: "arrow.down.circle.fill")
                    }
                    .help("È uscita la versione \(nuova.tag)")
                }
            }
            ToolbarItem {
                Menu {
                    Picker("Ordina per", selection: $ordineScelto) {
                        ForEach(OrdineLibreria.allCases) { modo in
                            Label(modo.descrizione, systemImage: modo.simbolo).tag(modo.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Ordina", systemImage: "arrow.up.arrow.down")
                }
                .help("Come mettere in fila i manga")
                // In «Continua» e «Recenti» comanda il tempo, e scegliere
                // un ordine diverso non avrebbe effetto: meglio non offrirlo.
                .disabled(sezione == .continua || sezione == .recenti)
            }
            ToolbarItem {
                Button {
                    libreria.aggiorna()
                } label: {
                    Label("Aggiorna", systemImage: "arrow.clockwise")
                }
                .help("Rilegge le cartelle della libreria")
            }
        }
    }

    private var sottotitolo: String {
        if libreria.stoLeggendo { return "Sto leggendo le cartelle…" }
        if !ricerca.isEmpty { return "\(Frasi.manga(elenco.count)) trovati" }
        switch sezione {
        case .continua, .recenti: return Frasi.manga(elenco.count)
        default: return "\(Frasi.manga(elenco.count)) · per \(ordine.descrizione.lowercased())"
        }
    }

    @ViewBuilder
    private var vuota: some View {
        if libreria.stoLeggendo {
            ProgressView()
        } else if !libreria.problemi.isEmpty {
            // Quasi sempre è il permesso su Download che macOS non ha ancora
            // dato: una griglia vuota lascerebbe credere a una libreria vuota.
            ContentUnavailableView {
                Label("Non riesco a leggere le cartelle", systemImage: "lock")
            } description: {
                Text(libreria.problemi.joined(separator: "\n")
                     + "\n\nSe è una questione di permessi, macOS li chiede una volta sola: "
                     + "puoi darli da Impostazioni di Sistema, in Privacy e sicurezza.")
            } actions: {
                Button("Apri Privacy e sicurezza") {
                    let indirizzo = "x-apple.systempreferences:com.apple.preference.security?Privacy_Files"
                    if let url = URL(string: indirizzo) { NSWorkspace.shared.open(url) }
                }
                Button("Riprova") { libreria.aggiorna() }
            }
        } else if !ricerca.isEmpty {
            ContentUnavailableView.search(text: ricerca)
        } else {
            switch sezione {
            case .continua:
                ContentUnavailableView(
                    "Non hai niente in sospeso", systemImage: "book.closed",
                    description: Text("Apri un manga da «Tutti i manga»: quello che lasci a metà ricompare qui."))
            case .recenti:
                ContentUnavailableView(
                    "Ancora nessuna lettura", systemImage: "clock",
                    description: Text("Qui finiscono i manga che hai aperto di recente."))
            default:
                if libreria.radici.isEmpty {
                    ContentUnavailableView {
                        Label("Nessuna cartella in libreria", systemImage: "folder.badge.plus")
                    } description: {
                        Text("Aggiungi la cartella dove Vault salva i manga. Puoi tenerne quante ne vuoi.")
                    } actions: {
                        Button("Aggiungi cartella…") { libreria.aggiungi(Pannelli.cartelle()) }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ContentUnavailableView {
                        Label("Nessun manga in libreria", systemImage: "books.vertical")
                    } description: {
                        Text("Vault Reader cerca cartelle che contengano capitoli in CBZ, del tipo «Chapter 1.cbz». "
                             + "I capitoli in PDF e le cartelle di immagini sciolte non vengono considerati.")
                    } actions: {
                        Button("Aggiungi cartella…") { libreria.aggiungi(Pannelli.cartelle()) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func menu(_ manga: Manga) -> some View {
        if let capitolo = avanzamento.daRiprendere(manga) {
            Button(avanzamento.iniziato(manga) ? "Riprendi \(capitolo.titolo)" : "Comincia a leggere") {
                navigazione.apri(.lettura(manga: manga.id, capitolo: capitolo.id))
            }
            Divider()
        }
        Button("Segna tutti come letti") { avanzamento.segnaTutti(manga, letti: true) }
        Button("Segna tutti come da leggere") { avanzamento.segnaTutti(manga, letti: false) }
        Button("Dimentica la lettura") { avanzamento.azzera(manga) }
        Divider()
        Button("Mostra nel Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([manga.cartella])
        }
    }

}

/// La tessera di un manga nella griglia: copertina, nome e a che punto sei.
struct TesseraManga: View {

    let manga: Manga

    @State private var copertina: CGImage?
    @State private var sotto = false

    private var avanzamento: Avanzamento { .condiviso }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.quaternary)
                if let copertina {
                    Image(decorative: copertina, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "book.closed")
                        .font(.largeTitle)
                        .foregroundStyle(.tertiary)
                }
            }
            .aspectRatio(2 / 3, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.separator, lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(sotto ? 0.28 : 0.14), radius: sotto ? 10 : 5, y: 3)
            .scaleEffect(sotto ? 1.02 : 1)
            .animation(.smooth(duration: 0.18), value: sotto)

            Text(manga.nome)
                .font(.subheadline)
                .lineLimit(2, reservesSpace: true)
                .foregroundStyle(.primary)

            if avanzamento.iniziato(manga) {
                ProgressView(value: avanzamento.avanzamento(manga))
                    .controlSize(.small)
            }

            Text(stato)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onHover { sotto = $0 }
        .task(id: manga.capitoli.first?.id) {
            copertina = await Copertine.condivise.copertina(manga)
        }
    }

    private var stato: String {
        let letti = avanzamento.capitoliLetti(manga)
        let totale = manga.capitoli.count
        if letti == 0 { return Frasi.capitoli(totale) }
        if letti >= totale { return "Finito · \(Frasi.capitoli(totale))" }
        return "Cap. \(letti) di \(totale)"
    }
}
