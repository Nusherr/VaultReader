//  Aggiornamento.swift — Vault Reader
//
//  Come in Vault: quando su GitHub compare una release con un tag più recente
//  di quello inciso nel pacchetto, l'app scarica la versione nuova e si fa
//  sostituire.
//
//  Perché scarica lei invece di aprire il browser
//  ----------------------------------------------
//  Gatekeeper blocca le applicazioni in quarantena, e la quarantena la mette
//  chi scarica: i browser sì, le altre applicazioni no. Un pacchetto preso da
//  qui non viene marchiato, e la versione nuova parte senza l'avviso
//  «impossibile verificare lo sviluppatore».
//
//  Perché lo scambio lo fa uno script
//  ----------------------------------
//  Riscriversi il bundle mentre ci si gira dentro è il modo più rapido di
//  ritrovarsi con mezza applicazione. Lo script aspetta che il processo sia
//  uscito, poi sostituisce e riavvia.

import AppKit
import Foundation
import OSLog

private let registro = Logger(subsystem: "it.lorenzopecorale.vaultreader", category: "aggiornamento")

struct Rilascio: Equatable {
    let tag: String
    let note: String
    let pacchetto: URL?
    let pagina: URL
}

@MainActor
@Observable
final class Aggiornamenti {

    static let condiviso = Aggiornamenti()

    enum Stato: Equatable {
        case fermo
        case controllo
        case aggiornato
        case disponibile(Rilascio)
        case scarico
        case errore(String)
    }

    var stato: Stato = .fermo

    /// Il repo di Vault Reader. Finché non esiste una release, il controllo
    /// non trova niente e sta zitto: nessun errore in faccia a nessuno.
    private static let api = URL(
        string: "https://api.github.com/repos/Nusherr/VaultReader/releases/latest")!
    static let progetto = URL(string: "https://github.com/Nusherr/VaultReader")!

    private static let chiaveControllo = "ultimoControlloAggiornamenti"
    /// Come in Vault: una volta al giorno basta e avanza.
    private static let intervallo: TimeInterval = 24 * 3600

    var versione: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    var disponibile: Rilascio? {
        if case .disponibile(let rilascio) = stato { return rilascio }
        return nil
    }

    /// Vero se il bundle si può sostituire da qui. In una cartella di sola
    /// lettura l'aggiornamento automatico fallirebbe a metà strada, e conviene
    /// dirlo prima invece di provarci.
    var sostituibile: Bool {
        FileManager.default.isWritableFile(atPath: Bundle.main.bundlePath)
            && FileManager.default.isWritableFile(
                atPath: (Bundle.main.bundlePath as NSString).deletingLastPathComponent)
    }

    // MARK: - Controllo

    /// Il controllo di sottofondo, all'avvio: parla solo se trova qualcosa.
    func controllaSePassatoUnGiorno() async {
        let ultimo = UserDefaults.standard.double(forKey: Self.chiaveControllo)
        guard Date.now.timeIntervalSince1970 - ultimo > Self.intervallo else { return }
        await controlla(zitto: true)
    }

    func controlla(zitto: Bool = false) async {
        if !zitto { stato = .controllo }
        do {
            var richiesta = URLRequest(url: Self.api)
            richiesta.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            richiesta.timeoutInterval = 15
            let (dati, risposta) = try await URLSession.shared.data(for: richiesta)

            // 404 vuol dire che non c'è ancora nessuna release pubblicata:
            // è una risposta legittima, non un guasto.
            if let http = risposta as? HTTPURLResponse, http.statusCode == 404 {
                stato = zitto ? .fermo : .aggiornato
                UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.chiaveControllo)
                return
            }

            let rilascio = try leggi(dati)
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: Self.chiaveControllo)

            if Self.piuRecente(rilascio.tag, di: versione) {
                stato = .disponibile(rilascio)
                registro.info("disponibile \(rilascio.tag, privacy: .public)")
            } else {
                stato = zitto ? .fermo : .aggiornato
            }
        } catch {
            registro.error("controllo fallito: \(error.localizedDescription, privacy: .public)")
            stato = zitto ? .fermo : .errore(error.localizedDescription)
        }
    }

    private func leggi(_ dati: Data) throws -> Rilascio {
        struct Risposta: Decodable {
            struct Allegato: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let body: String?
            let html_url: URL
            let assets: [Allegato]
        }
        let risposta = try JSONDecoder().decode(Risposta.self, from: dati)
        // Si preferisce lo zip: si apre con ditto, che è già sulla macchina e
        // non ha bisogno di montare niente.
        let pacchetto = risposta.assets.first { $0.name.hasSuffix(".zip") }
            ?? risposta.assets.first { $0.name.hasSuffix(".dmg") }
        return Rilascio(
            tag: risposta.tag_name,
            note: Self.ripulisci(risposta.body ?? ""),
            pacchetto: pacchetto?.browser_download_url,
            pagina: risposta.html_url)
    }

    /// I tag sono del tipo "v1.0.10": si confrontano i numeri uno a uno, così
    /// la 1.0.10 risulta successiva alla 1.0.9 — cosa che il confronto fra
    /// stringhe sbaglierebbe.
    static func piuRecente(_ nuovo: String, di attuale: String) -> Bool {
        func pezzi(_ testo: String) -> [Int] {
            testo.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: ".")
                .map { Int($0.filter(\.isNumber)) ?? 0 }
        }
        let a = pezzi(nuovo), b = pezzi(attuale)
        for posizione in 0 ..< max(a.count, b.count) {
            let x = posizione < a.count ? a[posizione] : 0
            let y = posizione < b.count ? b[posizione] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Le note di rilascio si scrivono in Markdown, ma qui si leggono come
    /// testo semplice: senza ripulirle si vedrebbe «**Novità**» con gli
    /// asterischi addosso.
    static func ripulisci(_ testo: String) -> String {
        testo.components(separatedBy: .newlines)
            .map { riga -> String in
                var r = riga.trimmingCharacters(in: .whitespaces)
                r = r.replacingOccurrences(of: "**", with: "")
                    .replacingOccurrences(of: "`", with: "")
                while r.hasPrefix("#") { r.removeFirst() }
                r = r.trimmingCharacters(in: .whitespaces)
                if r.hasPrefix("- ") || r.hasPrefix("* ") { r = "•  " + r.dropFirst(2) }
                return r
            }
            .joined(separator: "\n")
            .replacingOccurrences(of: "\n\n\n", with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Installazione

    func installa(_ rilascio: Rilascio) async {
        guard let pacchetto = rilascio.pacchetto else {
            NSWorkspace.shared.open(rilascio.pagina)
            return
        }
        stato = .scarico
        do {
            let cartella = try cartellaTemporanea()
            let scaricato = try await scarica(pacchetto, in: cartella)
            let nuova = try estrai(scaricato, in: cartella)
            try avviaScambio(da: nuova, temporanea: cartella)
            NSApp.terminate(nil)
        } catch {
            registro.error("installazione fallita: \(error.localizedDescription, privacy: .public)")
            stato = .errore(error.localizedDescription)
        }
    }

    private func cartellaTemporanea() throws -> URL {
        let cartella = URL(filePath: NSTemporaryDirectory())
            .appending(path: "vaultreader-aggiornamento-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
        return cartella
    }

    private func scarica(_ indirizzo: URL, in cartella: URL) async throws -> URL {
        let (temporaneo, _) = try await URLSession.shared.download(from: indirizzo)
        let destinazione = cartella.appending(path: indirizzo.lastPathComponent)
        try FileManager.default.moveItem(at: temporaneo, to: destinazione)
        return destinazione
    }

    /// Tira fuori il pacchetto e restituisce il .app trovato dentro.
    private func estrai(_ file: URL, in cartella: URL) throws -> URL {
        let dentro = cartella.appending(path: "contenuto")
        try FileManager.default.createDirectory(at: dentro, withIntermediateDirectories: true)

        if file.pathExtension.lowercased() == "dmg" {
            let punto = cartella.appending(path: "montato")
            try esegui("/usr/bin/hdiutil",
                       ["attach", file.path, "-nobrowse", "-quiet", "-mountpoint", punto.path])
            defer { try? esegui("/usr/bin/hdiutil", ["detach", punto.path, "-quiet"]) }
            guard let app = try cerca(in: punto) else { throw Errore.nessunaApp }
            let copia = dentro.appending(path: app.lastPathComponent)
            try esegui("/usr/bin/ditto", [app.path, copia.path])
            return copia
        }

        try esegui("/usr/bin/ditto", ["-x", "-k", file.path, dentro.path])
        guard let app = try cerca(in: dentro) else { throw Errore.nessunaApp }
        return app
    }

    private func cerca(in cartella: URL) throws -> URL? {
        try FileManager.default.contentsOfDirectory(at: cartella, includingPropertiesForKeys: nil)
            .first { $0.pathExtension == "app" }
    }

    /// Scrive ed esegue lo script che aspetta l'uscita, scambia e riavvia.
    /// Restando figlio di un processo che sta per morire, viene adottato dal
    /// sistema e tira avanti per conto suo.
    private func avviaScambio(da nuova: URL, temporanea: URL) throws {
        let destinazione = Bundle.main.bundlePath
        let script = temporanea.appending(path: "scambio.sh")
        let testo = """
            #!/bin/zsh
            while /bin/kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do
                /bin/sleep 0.3
            done
            /bin/rm -rf "\(destinazione)"
            /usr/bin/ditto "\(nuova.path)" "\(destinazione)"
            /usr/bin/xattr -dr com.apple.quarantine "\(destinazione)" 2>/dev/null
            /usr/bin/open "\(destinazione)"
            /bin/rm -rf "\(temporanea.path)"
            """
        try testo.write(to: script, atomically: true, encoding: .utf8)

        let processo = Process()
        processo.executableURL = URL(filePath: "/bin/zsh")
        processo.arguments = [script.path]
        try processo.run()
    }

    @discardableResult
    private func esegui(_ comando: String, _ argomenti: [String]) throws -> String {
        let processo = Process()
        processo.executableURL = URL(filePath: comando)
        processo.arguments = argomenti
        let tubo = Pipe()
        processo.standardOutput = tubo
        processo.standardError = tubo
        try processo.run()
        let uscita = tubo.fileHandleForReading.readDataToEndOfFile()
        processo.waitUntilExit()
        guard processo.terminationStatus == 0 else {
            throw Errore.comando(String(decoding: uscita, as: UTF8.self))
        }
        return String(decoding: uscita, as: UTF8.self)
    }

    enum Errore: LocalizedError {
        case nessunaApp
        case comando(String)

        var errorDescription: String? {
            switch self {
            case .nessunaApp:
                "Dentro il pacchetto scaricato non c'è nessuna applicazione."
            case .comando(let dettaglio):
                "L'estrazione non è riuscita. \(dettaglio)"
            }
        }
    }
}
