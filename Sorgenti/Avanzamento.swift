//  Avanzamento.swift — Vault Reader
//
//  A che punto sei arrivato, manga per manga e capitolo per capitolo.
//  Sta in un JSON dentro Application Support: si legge, si ripara a mano e
//  sopravvive alla reinstallazione dell'app.
//
//  I capitoli sono indicizzati per nome del file e non per percorso completo,
//  così spostare la libreria altrove non azzera quello che hai letto.

import Foundation

enum SensoLettura: String, Codable, CaseIterable, Identifiable {
    case destraSinistra
    case sinistraDestra
    /// I manhwa coreani non hanno pagine ma strisce: si scorre di continuo,
    /// e girare o appaiare non vuol dire niente.
    case verticale

    var id: String { rawValue }

    var descrizione: String {
        switch self {
        case .destraSinistra: "Da destra a sinistra"
        case .sinistraDestra: "Da sinistra a destra"
        case .verticale: "Dall'alto in basso"
        }
    }

    var simbolo: String {
        switch self {
        case .destraSinistra: "arrow.left"
        case .sinistraDestra: "arrow.right"
        case .verticale: "arrow.down"
        }
    }

    var aStriscia: Bool { self == .verticale }
}

struct StatoCapitolo: Codable, Hashable {
    var pagina = 0
    var pagine = 0
    var letto = false
    var quando = Date.now

    var avanzamento: Double {
        // Letto vuol dire finito, anche se l'ultima pagina non è mai passata
        // sotto gli occhi: chi lo segna a mano non vuole vedersi la barra
        // ferma a un dodicesimo.
        if letto { return 1 }
        guard pagine > 1 else { return 0 }
        return min(1, Double(pagina + 1) / Double(pagine))
    }
}

struct StatoManga: Codable {
    var capitoli: [String: StatoCapitolo] = [:]
    var ultimoCapitolo: String?
    var quando: Date?
    var senso: SensoLettura?
    /// Quanto ingrandire, per questa serie. Sta qui e non fra le preferenze
    /// generali perché la misura giusta dipende da come sono state scansionate
    /// le pagine: un manhwa vuole una colonna stretta, una scansione minuta
    /// vuole essere ingrandita.
    var ingrandimento: Double?
}

@MainActor
@Observable
final class Avanzamento {

    static let condiviso = Avanzamento()

    private(set) var stati: [String: StatoManga] = [:]
    private var salvataggio: Task<Void, Never>?

    private static let file: URL = {
        let cartella = URL.applicationSupportDirectory.appending(path: "Vault Reader")
        try? FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        return cartella.appending(path: "avanzamento.json")
    }()

    init() {
        if let dati = try? Data(contentsOf: Self.file),
           let letti = try? JSONDecoder().decode([String: StatoManga].self, from: dati) {
            stati = letti
        }
    }

    // MARK: - Lettura

    func stato(_ manga: Manga) -> StatoManga { stati[manga.id] ?? StatoManga() }

    func stato(_ manga: Manga, _ capitolo: Capitolo) -> StatoCapitolo? {
        stati[manga.id]?.capitoli[chiave(capitolo)]
    }

    func senso(_ manga: Manga) -> SensoLettura {
        stati[manga.id]?.senso ?? Impostazioni.sensoPredefinito
    }

    /// Solo il verso deciso per questa serie, senza ripiegare sul predefinito:
    /// serve a capire se nessuno l'ha ancora scelto, e quindi se conviene
    /// indovinarlo guardando le pagine.
    func sensoScelto(_ manga: Manga) -> SensoLettura? { stati[manga.id]?.senso }

    func capitoliLetti(_ manga: Manga) -> Int {
        manga.capitoli.count { stato(manga, $0)?.letto == true }
    }

    /// Quanto della serie hai letto, da 0 a 1.
    func avanzamento(_ manga: Manga) -> Double {
        guard !manga.capitoli.isEmpty else { return 0 }
        let somma = manga.capitoli.reduce(0.0) { $0 + (stato(manga, $1)?.avanzamento ?? 0) }
        return somma / Double(manga.capitoli.count)
    }

    /// Dove riprendere: il capitolo lasciato a metà, altrimenti il primo non
    /// letto, altrimenti — serie finita — si torna al principio.
    func daRiprendere(_ manga: Manga) -> Capitolo? {
        if let ultimo = stati[manga.id]?.ultimoCapitolo,
           let capitolo = manga.capitoli.first(where: { chiave($0) == ultimo }),
           stato(manga, capitolo)?.letto != true {
            return capitolo
        }
        return manga.capitoli.first { stato(manga, $0)?.letto != true } ?? manga.capitoli.first
    }

    func iniziato(_ manga: Manga) -> Bool { stati[manga.id]?.quando != nil }

    /// I manga aperti di recente, dal più recente.
    func recenti(fra manga: [Manga], quanti: Int = 12) -> [Manga] {
        manga.filter { stati[$0.id]?.quando != nil }
            .sorted { (stati[$0.id]?.quando ?? .distantPast) > (stati[$1.id]?.quando ?? .distantPast) }
            .prefix(quanti)
            .map { $0 }
    }

    /// In corso: cominciati ma non finiti.
    func inCorso(fra manga: [Manga]) -> [Manga] {
        recenti(fra: manga, quanti: .max).filter { capitoliLetti($0) < $0.capitoli.count }
    }

    // MARK: - Scrittura

    func segnaPagina(_ manga: Manga, _ capitolo: Capitolo, pagina: Int, pagine: Int) {
        modifica(manga) { stato in
            var suo = stato.capitoli[chiave(capitolo)] ?? StatoCapitolo()
            suo.pagina = pagina
            suo.pagine = pagine
            suo.quando = .now
            // Qui si segna dove sei, e basta. Dichiarare finito un capitolo
            // perché il numero di pagina è arrivato in fondo era sbagliato:
            // ci si arriva anche trascinando il cursore senza aver letto
            // niente, e il capitolo spariva fra quelli fatti.
            stato.capitoli[chiave(capitolo)] = suo
            stato.ultimoCapitolo = chiave(capitolo)
            stato.quando = .now
        }
    }

    func segna(_ manga: Manga, _ capitolo: Capitolo, letto: Bool) {
        modifica(manga) { stato in
            var suo = stato.capitoli[chiave(capitolo)] ?? StatoCapitolo()
            suo.letto = letto
            suo.quando = .now
            if !letto { suo.pagina = 0 }
            stato.capitoli[chiave(capitolo)] = suo
            stato.quando = .now
        }
    }

    func segnaTutti(_ manga: Manga, letti: Bool) {
        modifica(manga) { stato in
            for capitolo in manga.capitoli {
                var suo = stato.capitoli[chiave(capitolo)] ?? StatoCapitolo()
                suo.letto = letti
                if !letti { suo.pagina = 0 }
                stato.capitoli[chiave(capitolo)] = suo
            }
            stato.quando = .now
        }
    }

    func imposta(_ manga: Manga, senso: SensoLettura) {
        modifica(manga) { $0.senso = senso }
    }

    func ingrandimento(_ manga: Manga) -> Double {
        stati[manga.id]?.ingrandimento ?? 1
    }

    func imposta(_ manga: Manga, ingrandimento: Double) {
        modifica(manga) { $0.ingrandimento = ingrandimento }
    }

    func azzera(_ manga: Manga) {
        stati[manga.id] = nil
        salvaFraPoco()
    }

    private func modifica(_ manga: Manga, _ cambiamento: (inout StatoManga) -> Void) {
        var stato = stati[manga.id] ?? StatoManga()
        cambiamento(&stato)
        stati[manga.id] = stato
        salvaFraPoco()
    }

    private func chiave(_ capitolo: Capitolo) -> String { capitolo.file.lastPathComponent }

    /// Si salva con calma: girando le pagine si scriverebbe su disco a ogni
    /// freccia premuta.
    private func salvaFraPoco() {
        salvataggio?.cancel()
        salvataggio = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            salva()
        }
    }

    func salva() {
        let codificatore = JSONEncoder()
        codificatore.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let dati = try? codificatore.encode(stati) else { return }
        try? dati.write(to: Self.file, options: .atomic)
    }
}

/// Le preferenze piccole, quelle che stanno bene nei valori di sistema.
enum Impostazioni {
    @MainActor
    static var sensoPredefinito: SensoLettura {
        get {
            UserDefaults.standard.string(forKey: "sensoPredefinito")
                .flatMap(SensoLettura.init(rawValue:)) ?? .destraSinistra
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "sensoPredefinito") }
    }

    @MainActor
    static var doppiaPagina: Bool {
        get { UserDefaults.standard.object(forKey: "doppiaPagina") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "doppiaPagina") }
    }
}
