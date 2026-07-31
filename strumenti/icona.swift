//  icona.swift — genera AppIcon.iconset per Vault Reader.
//
//  Si lancia con: swift strumenti/icona.swift
//
//  I colori non sono inventati: sono quelli dell'icona di Vault, letti dal suo
//  icon.json (fondo bianco, simbolo in sfumatura dal corallo al rosa in spazio
//  display-p3). Il simbolo è book.fill di SF Symbols, quindi ha lo stesso tratto
//  del resto dell'interfaccia invece di essere un disegno a parte.

import AppKit
import CoreGraphics
import Foundation

let p3 = CGColorSpace(name: CGColorSpace.displayP3)!

/// Le due tinte di Vault, prese dal suo icon.json.
let corallo = CGColor(colorSpace: p3, components: [1.00000, 0.33353, 0.42216, 1])!
let rosa = CGColor(colorSpace: p3, components: [0.96783, 0.43980, 0.60330, 1])!
/// Verso il basso Vault si schiarisce: nel suo file è la traslucenza a 0,5 del
/// gruppo, che qui si rende lasciando trasparire il bianco sotto.
let rosaChiaro = CGColor(colorSpace: p3, components: [0.96783, 0.43980, 0.60330, 0.45])!

func simbolo(lato: CGFloat) -> CGImage? {
    let configurazione = NSImage.SymbolConfiguration(pointSize: lato * 0.46, weight: .medium)
    guard let libro = NSImage(systemSymbolName: "book.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(configurazione) else { return nil }
    var misura = CGRect(origin: .zero, size: libro.size)
    return libro.cgImage(forProposedRect: &misura, context: nil, hints: nil)
}

func disegna(lato: CGFloat) -> CGImage? {
    let spazio = CGColorSpaceCreateDeviceRGB()
    guard let contesto = CGContext(
        data: nil, width: Int(lato), height: Int(lato), bitsPerComponent: 8,
        bytesPerRow: 0, space: spazio,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

    let s = lato / 1024

    // Il quadrato stondato, bianco come quello di Vault. Il filo di bordo serve
    // a non farlo sparire quando la scrivania sotto è chiara.
    let riquadro = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let sagoma = CGPath(roundedRect: riquadro, cornerWidth: 185 * s, cornerHeight: 185 * s,
                        transform: nil)
    contesto.addPath(sagoma)
    contesto.setFillColor(CGColor(gray: 1, alpha: 1))
    contesto.fillPath()
    contesto.addPath(sagoma)
    contesto.setStrokeColor(CGColor(gray: 0, alpha: 0.08))
    contesto.setLineWidth(2 * s)
    contesto.strokePath()

    guard let libro = simbolo(lato: lato) else { return contesto.makeImage() }

    // Il simbolo si centra tenendo le sue proporzioni.
    let larghezza = 510 * s
    let altezza = larghezza * CGFloat(libro.height) / CGFloat(libro.width)
    let dove = CGRect(x: (lato - larghezza) / 2, y: (lato - altezza) / 2,
                      width: larghezza, height: altezza)

    // Prima il simbolo con la sua trasparenza, poi la sfumatura solo dove il
    // simbolo c'è: è il modo di colorare un glifo senza ritagliare maschere.
    contesto.saveGState()
    contesto.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 26 * s,
                       color: CGColor(gray: 0, alpha: 0.18))
    contesto.beginTransparencyLayer(auxiliaryInfo: nil)
    contesto.draw(libro, in: dove)
    contesto.setBlendMode(.sourceIn)
    let sfumatura = CGGradient(colorsSpace: p3, colors: [corallo, rosa, rosaChiaro] as CFArray,
                               locations: [0, 0.55, 1])!
    contesto.drawLinearGradient(
        sfumatura,
        start: CGPoint(x: dove.midX, y: dove.maxY),
        end: CGPoint(x: dove.midX, y: dove.minY), options: [])
    contesto.endTransparencyLayer()
    contesto.restoreGState()

    return contesto.makeImage()
}

func salva(_ immagine: CGImage, in file: URL) {
    guard let destinazione = CGImageDestinationCreateWithURL(
        file as CFURL, "public.png" as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destinazione, immagine, nil)
    CGImageDestinationFinalize(destinazione)
}

// MARK: - Icona in formato Icon Composer
//
// Questa è la strada buona su macOS 26: si consegna al sistema la forma e i
// colori, e il vetro — riflessi, bordi, profondità, il modo in cui l'icona
// reagisce allo sfondo — lo mette lui. Dipingerlo a mano nel PNG darebbe un
// vetro finto, fermo, che non cambia mai.

/// Il solo glifo, nero su trasparente: fa da sagoma, il colore lo mette il JSON.
func glifo(lato: CGFloat) -> CGImage? {
    let spazio = CGColorSpaceCreateDeviceRGB()
    guard let contesto = CGContext(
        data: nil, width: Int(lato), height: Int(lato), bitsPerComponent: 8,
        bytesPerRow: 0, space: spazio,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let libro = simbolo(lato: lato) else { return nil }

    let larghezza = lato * 0.5
    let altezza = larghezza * CGFloat(libro.height) / CGFloat(libro.width)
    contesto.draw(libro, in: CGRect(x: (lato - larghezza) / 2, y: (lato - altezza) / 2,
                                    width: larghezza, height: altezza))
    return contesto.makeImage()
}

let radice = URL(filePath: FileManager.default.currentDirectoryPath)
let bundleIcona = radice.appending(path: "AppIcon.icon")
try? FileManager.default.removeItem(at: bundleIcona)
try FileManager.default.createDirectory(at: bundleIcona.appending(path: "Assets"),
                                        withIntermediateDirectories: true)

if let sagoma = glifo(lato: 1024) {
    salva(sagoma, in: bundleIcona.appending(path: "Assets/libro.png"))
}

// I due colori sono gli stessi di Vault, e traslucenza e ombra pure: le due
// icone devono sembrare uscite dalla stessa mano.
let descrizione = """
{
  "fill" : {
    "linear-gradient" : [
      "display-p3:1.00000,1.00000,1.00000,1.00000",
      "display-p3:1.00000,1.00000,1.00000,1.00000"
    ],
    "orientation" : { "start" : { "x" : 0.5, "y" : 0 }, "stop" : { "x" : 0.5, "y" : 0.7 } }
  },
  "groups" : [
    {
      "layers" : [
        {
          "blend-mode" : "normal",
          "fill" : {
            "linear-gradient" : [
              "display-p3:1.00000,0.33353,0.42216,1.00000",
              "display-p3:0.96783,0.43980,0.60330,1.00000"
            ]
          },
          "image-name" : "libro.png",
          "name" : "libro",
          "position" : { "scale" : 1, "translation-in-points" : [ 0, 0 ] }
        }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : true, "value" : 0.5 }
    }
  ],
  "supported-platforms" : { "circles" : [ "watchOS" ], "squares" : "shared" }
}
"""
try descrizione.write(to: bundleIcona.appending(path: "icon.json"),
                      atomically: true, encoding: .utf8)
print("Icona Icon Composer in \(bundleIcona.path)")

// MARK: - Ripiego in .icns
//
// Serve solo dove actool non c'è (Xcode non installato): stessi colori, ma il
// vetro dipinto addosso invece che messo dal sistema.

let cartella = radice.appending(path: "AppIcon.iconset")
try? FileManager.default.createDirectory(at: cartella, withIntermediateDirectories: true)

for misura in [16, 32, 128, 256, 512] {
    for scala in [1, 2] {
        let lato = CGFloat(misura * scala)
        guard let immagine = disegna(lato: lato) else { continue }
        let nome = scala == 1 ? "icon_\(misura)x\(misura).png" : "icon_\(misura)x\(misura)@2x.png"
        salva(immagine, in: cartella.appending(path: nome))
    }
}
print("Icone in \(cartella.path)")
