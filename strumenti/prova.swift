//  prova.swift — fabbrica un manga finto per provare Vault Reader.
//
//  Si lancia con: swift strumenti/prova.swift [cartella]
//  Senza argomenti scrive in ~/Downloads/Manga di prova.
//
//  I capitoli sono 1, 2 e 10 per verificare che l'ordine non sia alfabetico,
//  e le pagine si chiamano 1.jpg … 12.jpg per la stessa ragione. Il capitolo 2
//  è compresso con «zip -0», cioè senza comprimere: così si prova anche la
//  strada delle voci conservate così com'erano.

import AppKit
import Foundation

let tinte: [NSColor] = [
    NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.28, alpha: 1),
    NSColor(calibratedRed: 0.32, green: 0.20, blue: 0.24, alpha: 1),
    NSColor(calibratedRed: 0.18, green: 0.26, blue: 0.26, alpha: 1),
]

func pagina(numero: Int, di totale: Int, capitolo: Int) -> Data? {
    let misura = NSSize(width: 1000, height: 1500)
    let immagine = NSImage(size: misura)
    immagine.lockFocus()

    tinte[capitolo % tinte.count].setFill()
    NSRect(origin: .zero, size: misura).fill()

    // Qualche vignetta, per non guardare un rettangolo vuoto.
    NSColor.white.withAlphaComponent(0.9).setFill()
    let vignette = [
        NSRect(x: 60, y: 820, width: 880, height: 600),
        NSRect(x: 60, y: 420, width: 420, height: 360),
        NSRect(x: 520, y: 420, width: 420, height: 360),
        NSRect(x: 60, y: 80, width: 880, height: 300),
    ]
    vignette.forEach { $0.fill() }

    let numeroGrande = "\(numero)" as NSString
    numeroGrande.draw(
        at: NSPoint(x: 420, y: 950),
        withAttributes: [
            .font: NSFont.systemFont(ofSize: 260, weight: .bold),
            .foregroundColor: NSColor.black.withAlphaComponent(0.78),
        ])

    let didascalia = "Capitolo \(capitolo) · pagina \(numero) di \(totale)" as NSString
    didascalia.draw(
        at: NSPoint(x: 80, y: 180),
        withAttributes: [
            .font: NSFont.systemFont(ofSize: 44, weight: .medium),
            .foregroundColor: NSColor.black.withAlphaComponent(0.7),
        ])

    immagine.unlockFocus()
    guard let tiff = immagine.tiffRepresentation,
          let mappa = NSBitmapImageRep(data: tiff) else { return nil }
    return mappa.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
}

func comprimi(_ cartella: URL, in file: URL, nomi: [String], compresso: Bool) throws {
    try? FileManager.default.removeItem(at: file)
    let processo = Process()
    processo.executableURL = URL(filePath: "/usr/bin/zip")
    processo.arguments = ["-q", compresso ? "-1" : "-0", "-X", file.path] + nomi
    processo.currentDirectoryURL = cartella
    try processo.run()
    processo.waitUntilExit()
}

let destinazione = CommandLine.arguments.count > 1
    ? URL(filePath: CommandLine.arguments[1])
    : FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Downloads/Manga di prova")

try FileManager.default.createDirectory(at: destinazione, withIntermediateDirectories: true)

for (capitolo, pagine) in [(1, 12), (2, 8), (10, 5)] {
    let temporanea = URL(filePath: NSTemporaryDirectory())
        .appending(path: "vaultreader-prova-\(capitolo)")
    try? FileManager.default.removeItem(at: temporanea)
    try FileManager.default.createDirectory(at: temporanea, withIntermediateDirectories: true)

    var nomi: [String] = []
    for numero in 1 ... pagine {
        guard let jpeg = pagina(numero: numero, di: pagine, capitolo: capitolo) else { continue }
        let nome = "\(numero).jpg"
        try jpeg.write(to: temporanea.appending(path: nome))
        nomi.append(nome)
    }

    let cbz = destinazione.appending(path: "Chapter \(capitolo).cbz")
    try comprimi(temporanea, in: cbz, nomi: nomi, compresso: capitolo != 2)
    try? FileManager.default.removeItem(at: temporanea)
    print("Chapter \(capitolo).cbz — \(pagine) pagine\(capitolo == 2 ? " (non compresso)" : "")")
}

print("Manga di prova in \(destinazione.path)")
