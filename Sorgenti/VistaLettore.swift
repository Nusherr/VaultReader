//  VistaLettore.swift — Vault Reader
//
//  La lettura vera e propria. Si gira pagina con le frecce, con la barra
//  sotto o cliccando le metà della finestra; arrivati in fondo si passa al
//  capitolo dopo senza tornare indietro, e la posizione si salva da sé.

import AppKit
import SwiftUI

enum Adattamento: String, CaseIterable, Identifiable {
    case finestra
    case larghezza
    case reale

    var id: String { rawValue }

    var descrizione: String {
        switch self {
        case .finestra: "Adatta alla finestra"
        case .larghezza: "Adatta alla larghezza"
        case .reale: "Dimensione reale"
        }
    }

    var simbolo: String {
        switch self {
        case .finestra: "rectangle.arrowtriangle.2.inward"
        case .larghezza: "arrow.left.and.right"
        case .reale: "1.magnifyingglass"
        }
    }
}

struct VistaLettore: View {

    let manga: Manga
    let capitolo: Capitolo
    @Binding var colonne: NavigationSplitViewVisibility

    @Environment(\.dismiss) private var chiudi

    @State private var corrente: Capitolo
    @State private var aperto: CapitoloAperto?
    @State private var errore: String?
    @State private var indice = 0
    @State private var partiDallaFine = false

    @State private var adattamento: Adattamento = .finestra
    @State private var doppia = true
    @State private var senso: SensoLettura = .destraSinistra
    @State private var ingrandimento: Double = 1
    /// Quanto valeva l'ingrandimento quando il pizzico è cominciato.
    @State private var ingrandimentoPrima: Double?

    /// Entro questi due valori sta la colonna di lettura di un manhwa: sotto
    /// si legge col naso attaccato, sopra si guarda un ingrandimento di pixel.
    private static let colonnaMinima: CGFloat = 420
    private static let colonnaMassima: CGFloat = 900

    @State private var barraVisibile = true
    @State private var attesaBarra: Task<Void, Never>?
    /// Nella lettura a striscia è lo scorrimento a dire dove sei, non il
    /// contrario: questa è la pagina che in quel momento sta in cima.
    @State private var paginaInCima: Int?
    /// Vero quando lo scorrimento si è posato dove doveva: prima di allora
    /// quello che dice riguarda la sua messa in pagina, non la tua lettura.
    @State private var scorrimentoPronto = false
    /// Com'era la barra laterale prima di entrare a leggere. Uscendo si rimette
    /// così: chi l'aveva chiusa non se la vuole ritrovare aperta.
    @State private var colonnePrima: NavigationSplitViewVisibility?

    /// Senza dichiarare il fuoco, i tasti non arrivano a nessuno finché non si
    /// clicca dentro: le frecce non giravano pagina e il sistema faceva il suo
    /// tonfo per il tasto rimasto senza padrone.
    @FocusState private var tastiera: Bool

    private var avanzamento: Avanzamento { .condiviso }

    init(manga: Manga, capitolo: Capitolo, colonne: Binding<NavigationSplitViewVisibility>) {
        self.manga = manga
        self.capitolo = capitolo
        _colonne = colonne
        _corrente = State(initialValue: capitolo)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            contenuto
        }
        .overlay(alignment: .bottom) { barra }
        .navigationTitle(corrente.titolo)
        .navigationSubtitle(manga.nome)
        .toolbar { strumenti }
        .focusable()
        .focusEffectDisabled()
        .focused($tastiera)
        .defaultFocus($tastiera, true)
        .onKeyPress(.leftArrow) { versoSinistra(); return .handled }
        .onKeyPress(.rightArrow) { versoDestra(); return .handled }
        // Su e giù girano pagina quando non c'è niente da scorrere; negli altri
        // adattamenti restano alla vista scorrevole, che è il loro mestiere.
        .onKeyPress(.upArrow) {
            guard adattamento == .finestra || senso.aStriscia else { return .ignored }
            indietro()
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard adattamento == .finestra || senso.aStriscia else { return .ignored }
            avanti()
            return .handled
        }
        .onKeyPress(keys: [.space], phases: .down) { premuto in
            premuto.modifiers.contains(.shift) ? indietro() : avanti()
            return .handled
        }
        .onKeyPress(.home) { vaiA(0); return .handled }
        .onKeyPress(.end) { vaiA(totale - 1); return .handled }
        // Esc non passa da onKeyPress: AppKit lo tratta come «annulla» e lo
        // consuma prima. onExitCommand è il gancio giusto.
        .onExitCommand { chiudi() }
        // Ingrandimento da tastiera, con o senza comando: sul più il tasto
        // manda un uguale se non si preme il maiuscolo, e chi legge non ha
        // voglia di indovinare quale dei due volevi.
        .onKeyPress(keys: ["+", "=", "-", "_", "0"], phases: .down) { premuto in
            switch premuto.key.character {
            case "+", "=": cambiaIngrandimento(ingrandimento * 1.15)
            case "-", "_": cambiaIngrandimento(ingrandimento / 1.15)
            default: cambiaIngrandimento(1)
            }
            return .handled
        }
        .task(id: corrente.id) { await apri() }
        .onAppear {
            colonnePrima = colonne
            colonne = .detailOnly
            senso = avanzamento.senso(manga)
            doppia = Impostazioni.doppiaPagina
            ingrandimento = avanzamento.ingrandimento(manga)
            tastiera = true
        }
        .onDisappear {
            if let colonnePrima { colonne = colonnePrima }
            attesaBarra?.cancel()
            avanzamento.salva()
        }
        .onChange(of: indice) {
            // Nella striscia il cursore e le frecce devono far scorrere
            // davvero, non solo cambiare un numero.
            if senso.aStriscia, paginaInCima != indice {
                withAnimation(.easeOut(duration: 0.2)) { paginaInCima = indice }
            }
            aperto?.precarica(intorno: indice)
            registra()
            risveglia()
        }
    }

    // MARK: - Pagine

    @ViewBuilder
    private var contenuto: some View {
        if let errore {
            ContentUnavailableView {
                Label("Non riesco ad aprire il capitolo", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errore)
            } actions: {
                Button("Mostra nel Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([corrente.file])
                }
            }
        } else if let aperto {
            GeometryReader { geometria in
                pile(aperto, geometria: geometria.size)
                    .frame(width: geometria.size.width, height: geometria.size.height)
                    .contentShape(.rect)
                    .gesture(
                        SpatialTapGesture().onEnded { tocco in
                            tocco.location.x < geometria.size.width / 2
                                ? versoSinistra() : versoDestra()
                        })
                    // Il pizzico sul trackpad: si parte da dov'era, così due
                    // pizzichi di fila non si sommano l'uno sull'altro.
                    .gesture(
                        MagnifyGesture()
                            .onChanged { pizzico in
                                let partenza = ingrandimentoPrima ?? ingrandimento
                                ingrandimentoPrima = partenza
                                ingrandimento = limita(partenza * pizzico.magnification)
                            }
                            .onEnded { _ in
                                ingrandimentoPrima = nil
                                avanzamento.imposta(manga, ingrandimento: ingrandimento)
                            })
                    .onContinuousHover { fase in
                        if case .active = fase { risveglia() }
                    }
            }
        } else {
            ProgressView()
                .controlSize(.large)
                .tint(.white)
        }
    }

    @ViewBuilder
    private func pile(_ aperto: CapitoloAperto, geometria: CGSize) -> some View {
        if senso.aStriscia {
            striscia(aperto, larghezza: geometria.width)
        } else {
            let affiancate = HStack(spacing: 1) {
                ForEach(ordinate, id: \.self) { pagina in
                    VistaPagina(aperto: aperto, indice: pagina, adattamento: adattamento,
                                ingrandimento: ingrandimento)
                }
            }

            switch adattamento {
            case .finestra:
                // A ingrandimento uno la pagina entra esatta e non c'è niente
                // da scorrere: la vista scorrevole si aggiunge solo quando
                // serve davvero.
                if abs(ingrandimento - 1) < 0.01 {
                    affiancate
                } else {
                    ScrollView([.horizontal, .vertical]) {
                        affiancate.frame(
                            width: geometria.width * ingrandimento,
                            height: geometria.height * ingrandimento)
                    }
                }
            case .larghezza:
                ScrollView([.horizontal, .vertical]) {
                    affiancate.frame(width: geometria.width * ingrandimento)
                }
            case .reale:
                ScrollView([.horizontal, .vertical]) {
                    affiancate.padding(20)
                }
            }
        }
    }

    /// La lettura dei manhwa: tutte le immagini incollate una sotto l'altra,
    /// larghe quanto la finestra, senza stacchi. Il caricamento è pigro — di
    /// una serie lunga si decodifica solo quello che passa davanti — e la
    /// pagina in cima decide a che punto sei arrivato.
    private func striscia(_ aperto: CapitoloAperto, larghezza: CGFloat) -> some View {
        // Una striscia è disegnata per una colonna stretta, da telefono: tirata
        // a tutta finestra diventa un manifesto sgranato. La colonna si deduce
        // dall'immagine stessa — quelle di ORV sono larghe 690 pixel, cioè 345
        // punti su uno schermo retina — e si tiene centrata.
        let colonna = min(larghezza, colonnaNaturale(aperto) * ingrandimento)
        return ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(0 ..< aperto.numeroPagine, id: \.self) { pagina in
                    VistaPagina(
                        aperto: aperto, indice: pagina, adattamento: .larghezza,
                        // Senza un'altezza di riserva le immagini non ancora
                        // arrivate valgono zero, e la barra di scorrimento
                        // saltella mentre scendi.
                        altezzaSegnaposto: colonna * 1.4)
                    .frame(width: colonna)
                    .id(pagina)
                }

                // Sentinella in coda: si affaccia solo quando sei sceso oltre
                // l'ultima striscia, ed è l'unico momento in cui un manhwa si
                // può dire finito. La sola comparsa dell'ultima immagine non
                // basta: è alta due schermate, e comincia dove il capitolo ha
                // ancora parecchio da dire.
                Color.clear
                    .frame(height: 1)
                    .onAppear { if scorrimentoPronto { segnaFinito() } }
            }
            .scrollTargetLayout()
            .frame(maxWidth: .infinity)
        }
        .scrollPosition(id: $paginaInCima, anchor: .top)
        .onChange(of: paginaInCima) {
            // Appena aperto, lo scorrimento parte dall'alto e annuncerebbe la
            // pagina uno, cancellando il punto a cui eri rimasto.
            guard scorrimentoPronto, let paginaInCima, paginaInCima != indice else { return }
            indice = paginaInCima
        }
    }

    // MARK: - Barra flottante

    private var barra: some View {
        HStack(spacing: 14) {
            bottonePagina(avanti: senso == .destraSinistra)

            Text(etichetta)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(minWidth: 96)

            Slider(value: cursore, in: 0 ... Double(max(1, totale - 1)), step: 1)
                .frame(width: 220)
                .controlSize(.small)
                .tint(.white)
                // Con la lettura all'orientale anche il cursore va al contrario:
                // trascinando verso sinistra si va avanti. Nella striscia no,
                // che si scende e basta.
                .environment(\.layoutDirection,
                             senso == .destraSinistra ? .rightToLeft : .leftToRight)

            bottonePagina(avanti: senso != .destraSinistra)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 26)
        .opacity(barraVisibile ? 1 : 0)
        .animation(.easeInOut(duration: 0.25), value: barraVisibile)
        .disabled(aperto == nil)
    }

    private func bottonePagina(avanti vaiAvanti: Bool) -> some View {
        Button {
            vaiAvanti ? avanti() : indietro()
        } label: {
            Image(systemName: simboloFreccia(avanti: vaiAvanti))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(vaiAvanti ? "Pagina successiva" : "Pagina precedente")
    }

    /// La freccia deve indicare dove si va davvero: a sinistra nei manga, a
    /// destra nei fumetti occidentali, in basso nei manhwa.
    private func simboloFreccia(avanti vaiAvanti: Bool) -> String {
        switch senso {
        case .verticale: vaiAvanti ? "chevron.down" : "chevron.up"
        case .destraSinistra: vaiAvanti ? "chevron.left" : "chevron.right"
        case .sinistraDestra: vaiAvanti ? "chevron.right" : "chevron.left"
        }
    }

    /// Cambiare verso mentre si legge deve restare: prima la scelta viveva
    /// finché non chiudevi il capitolo, e poi tornava com'era.
    private var sensoScelto: Binding<SensoLettura> {
        Binding(
            get: { senso },
            set: { nuovo in
                senso = nuovo
                avanzamento.imposta(manga, senso: nuovo)
            })
    }

    /// La larghezza a cui mostrare una striscia prima dello zoom: la sua misura
    /// vera in punti, ma senza scendere sotto il leggibile né salire tanto da
    /// inventarsi dettagli che nel file non ci sono.
    private func colonnaNaturale(_ aperto: CapitoloAperto) -> CGFloat {
        let scala = NSScreen.main?.backingScaleFactor ?? 2
        guard let pixel = aperto.larghezzaTipica else { return 620 }
        let punti = CGFloat(pixel) / scala
        return min(max(punti, Self.colonnaMinima), Self.colonnaMassima)
    }

    /// Fra il 40% e il 400%: sotto non si legge, sopra si vedono i pixel.
    private func limita(_ valore: Double) -> Double {
        min(max(0.4, valore), 4)
    }

    private func cambiaIngrandimento(_ nuovo: Double) {
        ingrandimento = limita(nuovo)
        avanzamento.imposta(manga, ingrandimento: ingrandimento)
        risveglia()
    }

    private var doppiaScelta: Binding<Bool> {
        Binding(
            get: { doppia },
            set: { nuovo in
                doppia = nuovo
                Impostazioni.doppiaPagina = nuovo
            })
    }

    private var etichetta: String {
        guard totale > 0 else { return "—" }
        let numeri = visibili.map { String($0 + 1) }.joined(separator: "–")
        return "\(numeri) di \(totale)"
    }

    private var cursore: Binding<Double> {
        Binding(get: { Double(indice) }, set: { vaiA(Int($0)) })
    }

    // MARK: - Barra degli strumenti

    @ToolbarContentBuilder
    private var strumenti: some ToolbarContent {
        ToolbarItemGroup {
            Button { cambiaCapitolo(-1) } label: {
                Label("Capitolo precedente", systemImage: "chevron.backward.2")
            }
            .disabled(vicino(-1) == nil)

            Button { cambiaCapitolo(1) } label: {
                Label("Capitolo successivo", systemImage: "chevron.forward.2")
            }
            .disabled(vicino(1) == nil)

            Menu {
                // Adattamento e doppia pagina non hanno senso in una striscia
                // continua: si scorre e basta, larga quanto la finestra.
                if !senso.aStriscia {
                    Picker("Adattamento", selection: $adattamento) {
                        ForEach(Adattamento.allCases) { modo in
                            Label(modo.descrizione, systemImage: modo.simbolo).tag(modo)
                        }
                    }
                    .pickerStyle(.inline)

                    Divider()

                    Toggle("Due pagine affiancate", isOn: doppiaScelta)
                }

                Picker("Senso di lettura", selection: sensoScelto) {
                    ForEach(SensoLettura.allCases) { verso in
                        Label(verso.descrizione, systemImage: verso.simbolo).tag(verso)
                    }
                }
                .pickerStyle(.inline)

                Section("Ingrandimento \(Int((ingrandimento * 100).rounded()))%") {
                    Button("Più grande") { cambiaIngrandimento(ingrandimento * 1.15) }
                        .keyboardShortcut("+", modifiers: .command)
                    Button("Più piccolo") { cambiaIngrandimento(ingrandimento / 1.15) }
                        .keyboardShortcut("-", modifiers: .command)
                    Button(senso.aStriscia ? "Colonna normale" : "Dimensione normale") {
                        cambiaIngrandimento(1)
                    }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(abs(ingrandimento - 1) < 0.01)
                }
            } label: {
                Label("Vista", systemImage: "textformat.size")
            }
        }
    }

    // MARK: - Movimento fra le pagine

    private var totale: Int { aperto?.numeroPagine ?? 0 }

    /// Le pagine sotto gli occhi: una sola, oppure due appaiate come in volume.
    /// La prima resta sempre da sola — è la copertina, e appaiarla sfaserebbe
    /// tutte le coppie successive.
    private var visibili: [Int] {
        guard totale > 0 else { return [] }
        // A striscia non si appaia niente: le facciate non esistono.
        guard doppia, !senso.aStriscia, indice > 0 else { return [min(indice, totale - 1)] }
        let inizio = indice % 2 == 1 ? indice : indice - 1
        return [inizio, inizio + 1].filter { $0 < totale }
    }

    private var ordinate: [Int] {
        senso == .destraSinistra ? visibili.reversed() : visibili
    }

    private func avanti() {
        guard let ultima = visibili.last else { return }
        guard ultima + 1 < totale else {
            // Chiedere la pagina dopo l'ultima è il modo più chiaro di dire
            // «questo l'ho finito», che ci sia o meno un capitolo dopo.
            segnaFinito()
            cambiaCapitolo(1)
            return
        }
        indice = ultima + 1
        // In doppia pagina l'ultima facciata si vede senza che l'indice arrivi
        // in fondo: senza questo, un capitolo non risulterebbe mai finito.
        if let arrivo = visibili.last, arrivo >= totale - 1 { segnaFinito() }
    }

    private func indietro() {
        guard let prima = visibili.first else { return }
        if prima > 0 {
            indice = doppia ? max(0, prima - 2) : prima - 1
        } else {
            cambiaCapitolo(-1)
        }
    }

    /// Con la lettura all'orientale la freccia sinistra porta avanti.
    private func versoSinistra() { senso == .destraSinistra ? avanti() : indietro() }
    private func versoDestra() { senso == .destraSinistra ? indietro() : avanti() }

    private func vaiA(_ pagina: Int) {
        guard totale > 0 else { return }
        indice = min(max(0, pagina), totale - 1)
    }

    // MARK: - Capitoli

    private func vicino(_ passo: Int) -> Capitolo? {
        guard let posizione = manga.capitoli.firstIndex(of: corrente) else { return nil }
        let nuova = posizione + passo
        return manga.capitoli.indices.contains(nuova) ? manga.capitoli[nuova] : nil
    }

    private func cambiaCapitolo(_ passo: Int) {
        guard let prossimo = vicino(passo) else { return }
        // Tornando indietro si entra dall'ultima pagina: è lì che si era
        // rimasti uscendo dal capitolo precedente.
        partiDallaFine = passo < 0
        corrente = prossimo
    }

    // MARK: - Apertura e avanzamento

    private func apri() async {
        aperto = nil
        errore = nil
        do {
            let capitoloAperto = try CapitoloAperto(corrente)
            let stato = avanzamento.stato(manga, corrente)
            // Un capitolo già finito si riapre dall'inizio: nessuno lo rilegge
            // per rivedere l'ultima pagina.
            let partenza = partiDallaFine
                ? capitoloAperto.numeroPagine - 1
                : (stato?.letto == true ? 0 : stato?.pagina ?? 0)
            partiDallaFine = false
            aperto = capitoloAperto
            indice = min(max(0, partenza), capitoloAperto.numeroPagine - 1)
            await riconosciIlVerso(capitoloAperto)
            // Nella striscia bisogna dirlo anche allo scorrimento, che parte
            // sempre dall'alto, e aspettare che ci arrivi prima di dargli retta.
            scorrimentoPronto = false
            if senso.aStriscia {
                paginaInCima = indice
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    scorrimentoPronto = true
                }
            } else {
                scorrimentoPronto = true
            }
            capitoloAperto.precarica(intorno: indice)
            registra()
            risveglia()
            // Anche a capitolo cambiato dai pulsanti in alto: là il fuoco
            // resterebbe sul pulsante, e le frecce tornerebbero a non fare nulla.
            tastiera = true
        } catch {
            errore = error.localizedDescription
        }
    }

    /// Un manhwa si riconosce dalla forma: le sue non sono pagine ma strisce,
    /// molto più alte che larghe. Si indovina solo la prima volta, e la scelta
    /// finisce fra le preferenze della serie: da lì in poi comanda quella, che
    /// tu l'abbia lasciata com'era o cambiata a mano.
    private func riconosciIlVerso(_ capitoloAperto: CapitoloAperto) async {
        guard avanzamento.sensoScelto(manga) == nil else { return }

        // La prima immagine non basta a giudicare: nei manhwa è spesso una
        // copertina di forma normale, e sono le successive ad allungarsi —
        // in ORV la prima sta a 1,42 e le altre a 4,79. Si guarda la mediana
        // di quelle dopo, che una pagina doppia isolata non riesce a spostare.
        let seguenti = Array(capitoloAperto.voci.indices.dropFirst().prefix(4))
        var forme: [Double] = []
        for pagina in seguenti.isEmpty ? [0] : seguenti {
            guard let immagine = await capitoloAperto.immagine(pagina), immagine.width > 0
            else { continue }
            forme.append(Double(immagine.height) / Double(immagine.width))
        }

        guard !forme.isEmpty else { return }
        let mediana = forme.sorted()[forme.count / 2]
        guard mediana > 2.2 else { return }

        senso = .verticale
        avanzamento.imposta(manga, senso: .verticale)
    }

    private func registra() {
        guard totale > 0 else { return }
        avanzamento.segnaPagina(manga, corrente, pagina: indice, pagine: totale)
    }

    /// Il capitolo si dichiara finito solo qui, e ci si arriva soltanto
    /// leggendo: girando pagina fino in fondo, o scendendo fino alla fine
    /// della striscia. Trascinare il cursore o premere Fine porta l'occhio
    /// sull'ultima pagina ma non vuol dire aver letto le altre.
    private func segnaFinito() {
        guard totale > 0 else { return }
        avanzamento.segna(manga, corrente, letto: true)
    }

    private func risveglia() {
        barraVisibile = true
        attesaBarra?.cancel()
        attesaBarra = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            barraVisibile = false
        }
    }
}

/// Una pagina. L'immagine arriva quando è pronta: al suo posto, intanto, un
/// indicatore invece di un salto improvviso.
struct VistaPagina: View {

    let aperto: CapitoloAperto
    let indice: Int
    let adattamento: Adattamento
    /// Conta solo a dimensione reale: negli altri adattamenti l'ingrandimento
    /// lo applica la vista che contiene le pagine.
    var ingrandimento: Double = 1
    /// Quanto spazio tenere buono finché l'immagine non arriva. Serve nella
    /// lettura a striscia, dove le pagine non ancora caricate varrebbero zero.
    var altezzaSegnaposto: CGFloat?

    @State private var immagine: CGImage?

    private var scala: CGFloat { NSScreen.main?.backingScaleFactor ?? 2 }

    var body: some View {
        Group {
            if let immagine {
                if adattamento == .reale {
                    Image(decorative: immagine, scale: scala)
                        .resizable()
                        .frame(width: CGFloat(immagine.width) / scala * ingrandimento,
                               height: CGFloat(immagine.height) / scala * ingrandimento)
                } else {
                    Image(decorative: immagine, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
            } else {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: altezzaSegnaposto)
                    .frame(maxHeight: altezzaSegnaposto == nil ? .infinity : nil)
            }
        }
        .task(id: indice) {
            if let già = aperto.pronta(indice) {
                immagine = già
            } else {
                immagine = await aperto.immagine(indice)
            }
        }
    }
}
