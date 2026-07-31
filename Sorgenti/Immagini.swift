//  Immagini.swift — Vault Reader
//
//  Decodifica delle pagine e copertine. Le pagine dei manga sono grandi:
//  si decodifica sempre fuori dal thread principale e si tiene in memoria
//  solo un pugno di pagine per volta, quelle intorno a dove stai leggendo.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Immagini {

    /// Da byte a immagine. Con `lato` si chiede a ImageIO di decodificare già
    /// in piccolo: per una miniatura è molte volte più rapido che decodificare
    /// tutto e rimpicciolire dopo.
    static func decodifica(_ dati: Data, lato: Int? = nil) -> CGImage? {
        guard let sorgente = CGImageSourceCreateWithData(dati as CFData, nil) else { return nil }
        guard let lato else {
            return CGImageSourceCreateImageAtIndex(
                sorgente, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        }
        let opzioni: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: lato,
        ]
        return CGImageSourceCreateThumbnailAtIndex(sorgente, 0, opzioni as CFDictionary)
    }

    static func jpeg(_ immagine: CGImage, qualità: Double = 0.85) -> Data? {
        let dati = NSMutableData()
        guard let destinazione = CGImageDestinationCreateWithData(
            dati, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(
            destinazione, immagine,
            [kCGImageDestinationLossyCompressionQuality: qualità] as CFDictionary)
        guard CGImageDestinationFinalize(destinazione) else { return nil }
        return dati as Data
    }
}

/// Le copertine: la prima pagina del primo capitolo, tenuta da parte.
@MainActor
final class Copertine {

    static let condivise = Copertine()

    private let memoria = NSCache<NSString, CGImage>()
    private let cartella: URL = {
        let dove = URL.cachesDirectory.appending(path: "Vault Reader/copertine")
        try? FileManager.default.createDirectory(at: dove, withIntermediateDirectories: true)
        return dove
    }()

    func copertina(_ manga: Manga) async -> CGImage? {
        guard let primo = manga.capitoli.first else { return nil }
        // Nella chiave c'è anche il file di partenza: cambiando il primo
        // capitolo (ne scarichi uno precedente) la copertina si rifà da sola.
        let chiave = "\(manga.nome)|\(primo.file.lastPathComponent)"
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? manga.nome
        if let pronta = memoria.object(forKey: chiave as NSString) { return pronta }

        let suDisco = cartella.appending(path: chiave + ".jpg")
        let file = primo.file
        let immagine = await Task.detached(priority: .utility) { () -> CGImage? in
            if let dati = try? Data(contentsOf: suDisco, options: .mappedIfSafe),
               let pronta = Immagini.decodifica(dati) {
                return pronta
            }
            guard let archivio = try? Data(contentsOf: file, options: .mappedIfSafe),
                  let prima = try? Archivio.pagine(in: archivio).first,
                  let dati = try? Archivio.dati(prima, in: archivio),
                  let generata = Immagini.decodifica(dati, lato: 700)
            else { return nil }
            if let jpeg = Immagini.jpeg(generata) { try? jpeg.write(to: suDisco, options: .atomic) }
            return generata
        }.value

        if let immagine { memoria.setObject(immagine, forKey: chiave as NSString) }
        return immagine
    }

    /// Usata quando si azzera un manga: la copertina si rifarà alla prossima
    /// occasione.
    func dimentica(_ manga: Manga) {
        memoria.removeAllObjects()
        try? FileManager.default.removeItem(at: cartella)
        try? FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)
    }
}

/// Un capitolo aperto: l'archivio mappato in memoria e le sue pagine.
@MainActor
@Observable
final class CapitoloAperto {

    let capitolo: Capitolo
    let voci: [VoceArchivio]

    private let archivio: Data
    private let memoria = NSCache<NSNumber, CGImage>()
    private var inCorso: Set<Int> = []

    /// Quanto è larga davvero una pagina, in pixel. Si prende dalla prima
    /// decodificata che non sia la copertina — quella spesso ha una misura
    /// tutta sua — e serve a scegliere una larghezza di lettura che non
    /// gonfi l'immagine oltre quello che contiene.
    private(set) var larghezzaTipica: Int?

    var numeroPagine: Int { voci.count }

    init(_ capitolo: Capitolo) throws {
        self.capitolo = capitolo
        // Mappato, non letto: di un CBZ da cento pagine servono solo quelle che
        // stai guardando, e il sistema tiene in RAM soltanto quelle.
        archivio = try Data(contentsOf: capitolo.file, options: .mappedIfSafe)
        voci = try Archivio.pagine(in: archivio)
        memoria.totalCostLimit = 512 * 1024 * 1024
    }

    func pronta(_ indice: Int) -> CGImage? {
        memoria.object(forKey: NSNumber(value: indice))
    }

    @discardableResult
    func immagine(_ indice: Int) async -> CGImage? {
        guard voci.indices.contains(indice) else { return nil }
        if let pronta = pronta(indice) { return pronta }

        let voce = voci[indice]
        let dati = archivio
        let immagine = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let pagina = try? Archivio.dati(voce, in: dati) else { return nil }
            return Immagini.decodifica(pagina)
        }.value

        if let immagine {
            let costo = immagine.width * immagine.height * 4
            memoria.setObject(immagine, forKey: NSNumber(value: indice), cost: costo)
            if larghezzaTipica == nil, indice > 0 || voci.count == 1 {
                larghezzaTipica = immagine.width
            }
        }
        inCorso.remove(indice)
        return immagine
    }

    /// Prepara le pagine vicine, così girando non si aspetta la decodifica.
    func precarica(intorno a: Int, quante: Int = 3) {
        for indice in (a - 1) ... (a + quante) where voci.indices.contains(indice) {
            guard pronta(indice) == nil, !inCorso.contains(indice) else { continue }
            inCorso.insert(indice)
            Task { await immagine(indice) }
        }
    }
}
