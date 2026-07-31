//  Aiuti.swift — Vault Reader
//
//  Due minuzie ricorrenti: contare in italiano e chiedere una cartella.

import AppKit
import Foundation

/// I plurali si scrivono a mano.
///
/// Apple ha l'accordo grammaticale automatico — `^[\(n) capitolo](inflect: true)` —
/// ma passa per il catalogo di stringhe localizzate, che qui non c'è: senza,
/// il markup finisce a schermo com'è scritto. E in italiano guadagneremmo poco,
/// visto che "manga" è invariabile.
enum Frasi {
    static func manga(_ quanti: Int) -> String {
        "\(quanti) manga"
    }

    static func capitoli(_ quanti: Int) -> String {
        quanti == 1 ? "1 capitolo" : "\(quanti) capitoli"
    }

    static func pagine(_ quante: Int) -> String {
        quante == 1 ? "1 pagina" : "\(quante) pagine"
    }
}

enum Pannelli {
    /// Il pannello di sistema per scegliere una o più cartelle.
    @MainActor
    static func cartelle(invito: String = "Aggiungi") -> [URL] {
        let pannello = NSOpenPanel()
        pannello.canChooseDirectories = true
        pannello.canChooseFiles = false
        pannello.allowsMultipleSelection = true
        pannello.prompt = invito
        pannello.message = "Scegli una cartella che contenga manga in CBZ."
        return pannello.runModal() == .OK ? pannello.urls : []
    }
}
