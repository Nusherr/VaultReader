//  Archivio.swift — Vault Reader
//
//  Un CBZ è uno zip di immagini, niente di più. Qui si legge la directory
//  centrale dell'archivio e si scompattano le singole voci con Compression,
//  che è di sistema: nessuna libreria esterna da portarsi dietro.
//
//  Si legge la directory centrale e non gli header locali perché è l'unica
//  parte dello zip che ha sempre le dimensioni giuste: negli header locali,
//  quando l'archivio è stato scritto in streaming, i campi restano a zero e
//  le dimensioni vere finiscono in coda ai dati.

import Compression
import Foundation

/// Una voce dell'archivio: come si chiama, dove sta, quanto è grande.
struct VoceArchivio: Hashable, Identifiable {
    let indice: Int
    let nome: String
    let metodo: UInt16
    let compressa: Int
    let reale: Int
    let offsetLocale: Int

    var id: Int { indice }
}

enum ErroreArchivio: LocalizedError {
    case nonZip
    case cifrato
    case metodoIgnoto(UInt16)
    case corrotto
    case senzaImmagini
    case solaLettura

    var errorDescription: String? {
        switch self {
        case .nonZip:
            "Questo file non è un CBZ: dentro non c'è la struttura di uno zip."
        case .cifrato:
            "Il capitolo è protetto da password."
        case .metodoIgnoto(let metodo):
            "Il capitolo usa una compressione che non conosco (metodo \(metodo))."
        case .corrotto:
            "Il capitolo è danneggiato: l'archivio si interrompe a metà."
        case .senzaImmagini:
            "Dentro questo capitolo non ci sono immagini."
        case .solaLettura:
            "Vault Reader i capitoli li apre, non li riscrive."
        }
    }
}

enum Archivio {

    static let estensioniImmagine: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "bmp", "tif", "tiff", "avif", "heic",
    ]

    /// Le pagine di un CBZ, in ordine di lettura.
    ///
    /// L'ordine è quello che darebbe il Finder e non quello in cui le voci
    /// stanno nell'archivio: `10.png` va dopo `9.png`, non fra `1.png` e
    /// `2.png` come vorrebbe l'ordine alfabetico puro.
    static func pagine(in dati: Data) throws -> [VoceArchivio] {
        let voci = try indice(dati)
            .filter(èImmagine)
            .sorted { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }
        guard !voci.isEmpty else { throw ErroreArchivio.senzaImmagini }

        // Si rinumera: l'indice serve come numero di pagina, e dopo il filtro
        // quello di partenza avrebbe dei buchi.
        return voci.enumerated().map { posizione, voce in
            VoceArchivio(indice: posizione, nome: voce.nome, metodo: voce.metodo,
                         compressa: voce.compressa, reale: voce.reale,
                         offsetLocale: voce.offsetLocale)
        }
    }

    private static func èImmagine(_ voce: VoceArchivio) -> Bool {
        let nome = voce.nome
        guard voce.reale > 0, !nome.hasSuffix("/") else { return false }
        // Le cartelle di servizio dei Mac e i file nascosti non sono pagine.
        guard !nome.hasPrefix("__MACOSX/") else { return false }
        let ultimo = nome.split(separator: "/").last.map(String.init) ?? nome
        guard !ultimo.hasPrefix(".") else { return false }
        return estensioniImmagine.contains((ultimo as NSString).pathExtension.lowercased())
    }

    /// Il contenuto di una voce, scompattato.
    static func dati(_ voce: VoceArchivio, in archivio: Data) throws -> Data {
        guard archivio.u32(voce.offsetLocale) == 0x0403_4b50,
              let lunghezzaNome = archivio.u16(voce.offsetLocale + 26),
              let lunghezzaExtra = archivio.u16(voce.offsetLocale + 28)
        else { throw ErroreArchivio.corrotto }

        let inizio = voce.offsetLocale + 30 + Int(lunghezzaNome) + Int(lunghezzaExtra)
        guard inizio >= 0, inizio + voce.compressa <= archivio.count else {
            throw ErroreArchivio.corrotto
        }
        let base = archivio.startIndex
        let compressi = archivio.subdata(in: base + inizio ..< base + inizio + voce.compressa)

        switch voce.metodo {
        case 0: return compressi                                  // conservato così com'è
        case 8: return try scompatta(compressi, dimensione: voce.reale)
        default: throw ErroreArchivio.metodoIgnoto(voce.metodo)
        }
    }

    /// DEFLATE grezzo, quello che usa lo zip: in Compression si chiama ZLIB.
    private static func scompatta(_ dati: Data, dimensione: Int) throws -> Data {
        guard dimensione > 0 else { return Data() }
        var uscita = Data(count: dimensione)
        let scritti = uscita.withUnsafeMutableBytes { destinazione in
            dati.withUnsafeBytes { sorgente in
                compression_decode_buffer(
                    destinazione.bindMemory(to: UInt8.self).baseAddress!, dimensione,
                    sorgente.bindMemory(to: UInt8.self).baseAddress!, dati.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard scritti == dimensione else { throw ErroreArchivio.corrotto }
        return uscita
    }

    // MARK: - Directory centrale

    private static func indice(_ dati: Data) throws -> [VoceArchivio] {
        let (numeroVoci, inizioDirectory) = try coda(dati)
        var voci: [VoceArchivio] = []
        voci.reserveCapacity(numeroVoci)
        var offset = inizioDirectory

        for posizione in 0 ..< numeroVoci {
            guard dati.u32(offset) == 0x0201_4b50,
                  let bandiere = dati.u16(offset + 8),
                  let metodo = dati.u16(offset + 10),
                  let compressa = dati.u32(offset + 20),
                  let reale = dati.u32(offset + 24),
                  let lunghezzaNome = dati.u16(offset + 28),
                  let lunghezzaExtra = dati.u16(offset + 30),
                  let lunghezzaCommento = dati.u16(offset + 32),
                  let offsetLocale = dati.u32(offset + 42)
            else { throw ErroreArchivio.corrotto }

            guard bandiere & 0x1 == 0 else { throw ErroreArchivio.cifrato }

            let inizioNome = offset + 46
            let fineNome = inizioNome + Int(lunghezzaNome)
            guard fineNome <= dati.count else { throw ErroreArchivio.corrotto }
            let grezzo = dati.subdata(in: dati.startIndex + inizioNome ..< dati.startIndex + fineNome)
            // Il bit 11 promette UTF-8; senza, lo zip parla la vecchia CP437,
            // e Latin-1 è l'approssimazione più vicina che Foundation offra.
            let nome = String(data: grezzo, encoding: bandiere & 0x800 != 0 ? .utf8 : .isoLatin1)
                ?? String(decoding: grezzo, as: UTF8.self)

            let extra = dati.subdata(in: dati.startIndex + fineNome
                                        ..< min(dati.startIndex + fineNome + Int(lunghezzaExtra), dati.endIndex))
            let (realeGrande, compressaGrande, offsetGrande) = zip64(
                extra, reale: reale, compressa: compressa, offset: offsetLocale)

            voci.append(VoceArchivio(
                indice: posizione, nome: nome, metodo: metodo,
                compressa: compressaGrande, reale: realeGrande, offsetLocale: offsetGrande))

            offset = fineNome + Int(lunghezzaExtra) + Int(lunghezzaCommento)
        }
        return voci
    }

    /// Numero di voci e inizio della directory centrale, letti dal fondo.
    private static func coda(_ dati: Data) throws -> (voci: Int, inizio: Int) {
        // Il record finale sta in fondo, ma può avere un commento appeso:
        // lo si cerca all'indietro negli ultimi 64 KB, come vuole il formato.
        let minimo = max(0, dati.count - 65_557)
        var posizione = dati.count - 22
        while posizione >= minimo {
            if dati.u32(posizione) == 0x0605_4b50 { break }
            posizione -= 1
        }
        guard posizione >= minimo,
              let voci = dati.u16(posizione + 10),
              let inizio = dati.u32(posizione + 16)
        else { throw ErroreArchivio.nonZip }

        // Oltre i 65.535 file o i 4 GB lo zip passa ai campi a 64 bit e lascia
        // qui dei segnaposto tutti a uno.
        if voci == 0xFFFF || inizio == 0xFFFF_FFFF {
            guard let localizzatore = cerca(0x0706_4b50, in: dati, da: posizione - 20, a: posizione),
                  let inizioZip64 = dati.u64(localizzatore + 8).map(Int.init),
                  dati.u32(inizioZip64) == 0x0606_4b50,
                  let vociZip64 = dati.u64(inizioZip64 + 32).map(Int.init),
                  let inizioDirectory = dati.u64(inizioZip64 + 48).map(Int.init)
            else { throw ErroreArchivio.corrotto }
            return (vociZip64, inizioDirectory)
        }
        return (Int(voci), Int(inizio))
    }

    /// I valori a 64 bit, quando quelli a 32 sono dei segnaposto.
    private static func zip64(_ extra: Data, reale: UInt32, compressa: UInt32,
                              offset: UInt32) -> (Int, Int, Int) {
        var reale64 = Int(reale), compressa64 = Int(compressa), offset64 = Int(offset)
        guard reale == 0xFFFF_FFFF || compressa == 0xFFFF_FFFF || offset == 0xFFFF_FFFF
        else { return (reale64, compressa64, offset64) }

        var posizione = 0
        while let identificativo = extra.u16(posizione), let lunghezza = extra.u16(posizione + 2) {
            let corpo = posizione + 4
            if identificativo == 0x0001 {
                // I campi ci sono solo per i valori che erano segnaposto, in
                // quest'ordine: dimensione reale, compressa, offset.
                var scorrimento = corpo
                if reale == 0xFFFF_FFFF, let v = extra.u64(scorrimento) {
                    reale64 = Int(v); scorrimento += 8
                }
                if compressa == 0xFFFF_FFFF, let v = extra.u64(scorrimento) {
                    compressa64 = Int(v); scorrimento += 8
                }
                if offset == 0xFFFF_FFFF, let v = extra.u64(scorrimento) {
                    offset64 = Int(v)
                }
                break
            }
            posizione = corpo + Int(lunghezza)
        }
        return (reale64, compressa64, offset64)
    }

    private static func cerca(_ firma: UInt32, in dati: Data, da: Int, a fine: Int) -> Int? {
        var posizione = max(0, da)
        while posizione <= fine {
            if dati.u32(posizione) == firma { return posizione }
            posizione += 1
        }
        return nil
    }
}

// I numeri dello zip sono little endian. Gli offset sono relativi all'inizio
// dei dati, non all'indice di Data: su una fetta i due non coincidono.
private extension Data {
    func byte(_ offset: Int) -> UInt8? {
        guard offset >= 0, offset < count else { return nil }
        return self[startIndex + offset]
    }

    func u16(_ offset: Int) -> UInt16? {
        guard let a = byte(offset), let b = byte(offset + 1) else { return nil }
        return UInt16(a) | UInt16(b) << 8
    }

    func u32(_ offset: Int) -> UInt32? {
        guard let a = u16(offset), let b = u16(offset + 2) else { return nil }
        return UInt32(a) | UInt32(b) << 16
    }

    func u64(_ offset: Int) -> UInt64? {
        guard let a = u32(offset), let b = u32(offset + 4) else { return nil }
        return UInt64(a) | UInt64(b) << 32
    }
}
