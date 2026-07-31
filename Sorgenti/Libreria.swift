//  Libreria.swift — Vault Reader
//
//  La libreria non è un database: è la cartella dove Vault scarica, letta
//  ogni volta da capo. Vault salva così:
//
//      Downloads/
//        Gachiakuta/
//          Chapter 1.cbz
//          Chapter 2.cbz
//
//  Nella stessa cartella però finiscono anche gli anime, quindi non basta
//  "una cartella = un manga": è un manga solo ciò che contiene dei CBZ.

import Foundation
import OSLog

private let registro = Logger(subsystem: "it.lorenzopecorale.vaultreader", category: "libreria")

struct Capitolo: Identifiable, Hashable {
    let file: URL
    /// Preso dal nome del file. Frazionario perché i capitoli 12.5 esistono.
    let numero: Double?
    /// Il peso del file: è l'unica cosa che si può dire di un capitolo senza
    /// aprirlo. Le pagine si sanno solo dopo averlo letto almeno una volta.
    let dimensione: Int
    /// Quando il file è stato scritto, cioè quando Vault l'ha scaricato.
    let data: Date

    var id: String { file.path }

    var titolo: String {
        guard let numero else { return file.deletingPathExtension().lastPathComponent }
        return numero == numero.rounded()
            ? "Capitolo \(Int(numero))"
            : "Capitolo \(numero.formatted(.number.precision(.fractionLength(0 ... 2))))"
    }
}

struct Manga: Identifiable, Hashable {
    let cartella: URL
    let nome: String
    let capitoli: [Capitolo]

    /// Il nome fa da chiave anche per l'avanzamento: sposti la cartella e la
    /// lettura ti segue, cosa che con il percorso non succederebbe.
    var id: String { nome }

    /// Il capitolo scaricato più di recente: è la data che dice quando questa
    /// serie si è fatta viva l'ultima volta.
    var aggiornato: Date { capitoli.map(\.data).max() ?? .distantPast }

    func capitolo(id: String) -> Capitolo? { capitoli.first { $0.id == id } }
}

@MainActor
@Observable
final class Libreria {

    var manga: [Manga] = []
    var stoLeggendo = false
    /// Le cartelle che non si sono lasciate leggere, col perché. Quasi sempre
    /// è macOS che non ha ancora dato il permesso su Download o Documenti.
    var problemi: [String] = []

    var radici: [URL] {
        didSet {
            UserDefaults.standard.set(radici.map(\.path), forKey: Self.chiaveRadici)
            osserva()
            aggiorna()
        }
    }

    private static let chiaveRadici = "cartelleLibreria"
    private var osservatori: [DispatchSourceFileSystemObject] = []
    private var rinvio: Task<Void, Never>?

    init() {
        // Attenzione alla differenza fra "non l'ha mai configurata" e "le ha
        // tolte tutte": se si guardasse solo se l'elenco è vuoto, chi toglie
        // Download se la ritroverebbe lì al riavvio successivo.
        if let salvate = UserDefaults.standard.stringArray(forKey: Self.chiaveRadici) {
            radici = salvate.map { URL(filePath: $0) }
        } else {
            radici = [FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")]
        }
        osserva()
        aggiorna()
    }

    func manga(id: String) -> Manga? { manga.first { $0.id == id } }

    /// Aggiunge le cartelle che non ci sono già.
    func aggiungi(_ nuove: [URL]) {
        let mancanti = nuove.filter { !radici.contains($0) }
        guard !mancanti.isEmpty else { return }
        radici.append(contentsOf: mancanti)
    }

    /// Toglie una cartella dalla libreria. I file non si toccano.
    func togli(_ cartella: URL) {
        radici.removeAll { $0 == cartella }
    }

    /// Rilegge le cartelle. La scansione tocca il disco, quindi sta fuori dal
    /// thread principale: con una libreria grossa la finestra si impianterebbe.
    func aggiorna() {
        let cartelle = radici
        stoLeggendo = true
        Task {
            let esito = await Task.detached(priority: .userInitiated) {
                Self.esamina(cartelle)
            }.value
            self.manga = esito.manga
            self.problemi = esito.problemi
            self.stoLeggendo = false
            self.osserva()
            registro.info("""
                scansione: \(esito.manga.count, privacy: .public) manga in \
                \(cartelle.count, privacy: .public) cartelle, \
                \(esito.problemi.count, privacy: .public) problemi \
                \(esito.problemi.joined(separator: "; "), privacy: .public)
                """)
        }
    }

    /// Aggiornamento ritardato: mentre Vault scarica, il sistema segnala ogni
    /// singolo file che compare. Senza attesa si rileggerebbe tutto a raffica.
    private func aggiornaFraPoco() {
        rinvio?.cancel()
        rinvio = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            aggiorna()
        }
    }

    // MARK: - Scansione

    nonisolated static func scansiona(_ radici: [URL]) -> [Manga] {
        esamina(radici).manga
    }

    nonisolated static func esamina(_ radici: [URL]) -> (manga: [Manga], problemi: [String]) {
        var trovati: [String: Manga] = [:]
        var problemi: [String] = []

        for radice in radici {
            do {
                // La radice stessa può essere la cartella di un manga: capita a
                // chi tiene una cartella per opera invece di una libreria.
                if let suo = manga(in: radice) { trovati[suo.id] = suo }
                for figlia in try contenuto(di: radice) where figlia.hasDirectoryPath {
                    if let suo = manga(in: figlia), trovati[suo.id] == nil { trovati[suo.id] = suo }
                }
            } catch {
                problemi.append("«\(radice.lastPathComponent)»: \(error.localizedDescription)")
            }
        }
        return (trovati.values.sorted {
            $0.nome.localizedStandardCompare($1.nome) == .orderedAscending
        }, problemi)
    }

    private nonisolated static func contenuto(di cartella: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(
            at: cartella, includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants])
    }

    private nonisolated static func manga(in cartella: URL) -> Manga? {
        let chiavi: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let capitoli = (try? FileManager.default.contentsOfDirectory(
            at: cartella, includingPropertiesForKeys: chiavi,
            options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]))?
            .filter { $0.pathExtension.lowercased() == "cbz" }
            .map { file in
                let valori = try? file.resourceValues(forKeys: Set(chiavi))
                return Capitolo(
                    file: file, numero: numero(da: file),
                    dimensione: valori?.fileSize ?? 0,
                    data: valori?.contentModificationDate ?? .distantPast)
            }
            .sorted(by: precede) ?? []

        guard !capitoli.isEmpty else { return nil }
        return Manga(cartella: cartella, nome: cartella.lastPathComponent, capitoli: capitoli)
    }

    /// "Chapter 12.cbz" → 12. Si prende l'ultimo numero del nome: i titoli che
    /// cominciano con una cifra ("2 - il ritorno") altrimenti vincerebbero sul
    /// numero del capitolo.
    private nonisolated static func numero(da file: URL) -> Double? {
        let nome = file.deletingPathExtension().lastPathComponent
        var numeri: [String] = []
        var corrente = ""
        for carattere in nome {
            if carattere.isWholeNumber {
                corrente.append(carattere)
            } else if carattere == "." || carattere == "," {
                // Virgola e punto separano i decimali solo in mezzo alle cifre.
                if corrente.isEmpty || corrente.contains(".") { continue }
                corrente.append(".")
            } else if !corrente.isEmpty {
                numeri.append(corrente)
                corrente = ""
            }
        }
        if !corrente.isEmpty { numeri.append(corrente) }
        guard let ultimo = numeri.last?.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        else { return nil }
        return Double(ultimo)
    }

    private nonisolated static func precede(_ a: Capitolo, _ b: Capitolo) -> Bool {
        switch (a.numero, b.numero) {
        case let (x?, y?) where x != y: return x < y
        // Senza numero si finisce in fondo, in ordine di nome.
        case (nil, .some): return false
        case (.some, nil): return true
        default: return a.file.lastPathComponent.localizedStandardCompare(
            b.file.lastPathComponent) == .orderedAscending
        }
    }

    // MARK: - Sorveglianza delle cartelle

    /// Tiene d'occhio radici e cartelle dei manga, così un capitolo scaricato
    /// da Vault compare da solo senza dover chiedere di aggiornare.
    private func osserva() {
        osservatori.forEach { $0.cancel() }
        osservatori = (radici + manga.map(\.cartella)).compactMap(sorvegliante)
    }

    private func sorvegliante(_ cartella: URL) -> DispatchSourceFileSystemObject? {
        let descrittore = open(cartella.path, O_EVTONLY)
        guard descrittore >= 0 else { return nil }
        let fonte = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descrittore, eventMask: [.write, .delete, .rename], queue: .main)
        fonte.setEventHandler { [weak self] in self?.aggiornaFraPoco() }
        fonte.setCancelHandler { close(descrittore) }
        fonte.resume()
        return fonte
    }
}
