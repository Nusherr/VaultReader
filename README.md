# Vault Reader

> Lettore di manga per macOS, fatto per la cartella dove
> **[Vault](https://github.com/Nusherr/Vault)** scarica.
> Non chiede di importare niente: guarda le cartelle, capisce quali contengono
> manga e si ricorda dove eri arrivato.

## ⬇️ Scarica l'app

1. Vai alla pagina **[Releases](../../releases/latest)** e scarica il pacchetto
2. Trascina **Vault Reader** nella cartella Applicazioni
3. Avviala da Applicazioni o dal Launchpad

Al **primo avvio** macOS chiede il permesso di leggere la cartella Download:
serve a trovare i manga, e lo chiede una volta sola.

**Requisiti:** macOS 26 e un Mac con chip Apple.

## Cosa fa

### La libreria si costruisce da sé

Nessun catalogo da compilare: si indicano una o più cartelle e il resto lo fa
l'app. Vault salva così —

```
Downloads/
  Gachiakuta/
    Chapter 1.cbz
    Chapter 2.cbz
```

— e una cartella diventa un manga quando contiene almeno un `.cbz`. È il motivo
per cui gli anime che stanno lì accanto non compaiono in libreria: dentro non
c'è nessun capitolo. Mentre Vault scarica, i capitoli nuovi si affacciano da
soli senza chiedere di aggiornare.

- **Copertine** dalla prima pagina di ogni serie, tenute in cache
- **Ricerca dal vivo**, che ignora accenti e maiuscole
- **Ordinamento** per nome, scaricati di recente, letti di recente, numero di capitoli
- **Continua a leggere** raccoglie quello che hai lasciato a metà

> **Solo CBZ.** I capitoli in PDF e le cartelle di immagini sciolte — le altre
> due forme in cui Vault sa salvare — non vengono considerati.

### La lettura

Pagina singola o doppia, con le facciate appaiate come in volume, e di partenza
**da destra a sinistra** come vogliono i manga. Il verso si cambia per singola
serie e la scelta resta. Arrivato in fondo si passa al capitolo dopo senza
tornare indietro.

### I manhwa

I coreani non hanno pagine ma strisce, e l'app **se ne accorge da sola**: guarda
la forma delle immagini dopo la prima e, se sono molto più alte che larghe,
passa allo scorrimento continuo in colonna centrata.

La prima si salta apposta — nei manhwa è spesso una copertina di forma normale
e da sola ingannerebbe. La colonna non è a tutta finestra ma larga quanto
l'immagine è davvero: tirare una striscia da 690 pixel su un monitor intero la
gonfierebbe al doppio del dovuto, sgranandola.

### L'avanzamento

Segnato **fino alla singola pagina**, non solo al capitolo. Un capitolo risulta
letto solo se ci sei arrivato leggendo: trascinare il cursore fino in fondo non
conta, perché porta l'occhio sull'ultima pagina ma non fa leggere le altre.

L'indice è per nome del manga e nome del file, non per percorso: sposti la
libreria altrove e la lettura ti segue.

## Come si legge

| | |
|---|---|
| pagina successiva | freccia sinistra, spazio, o clic sulla metà sinistra |
| pagina precedente | freccia destra, ⇧spazio, o clic sulla metà destra |
| prima / ultima pagina | inizio / fine |
| ingrandisci / rimpicciolisci | ⌘+ / ⌘− (o il pizzico sul trackpad) |
| torna alla misura giusta | ⌘0 |
| chiudi il capitolo | esc |

Le frecce sono invertite di proposito: si legge da destra a sinistra, quindi la
freccia sinistra porta avanti. L'ingrandimento si ricorda per singola serie —
una scansione minuta va ingrandita, un manhwa va stretto.

## Dove tiene le sue cose

| | |
|---|---|
| avanzamento | `~/Library/Application Support/Vault Reader/avanzamento.json` |
| copertine | `~/Library/Caches/Vault Reader/copertine/` |
| cartelle della libreria | preferenze di `it.lorenzopecorale.vaultreader` |

Le copertine sono solo una cache: cancellarle non perde niente, si rifanno da
sole.

## Costruirla

```bash
./build.sh
```

Installa in `/Applications`. Passando una cartella (`./build.sh ~/VaultReader/dist`)
la mette lì invece.

Per il **codice** bastano i Command Line Tools: `swiftc` e l'SDK di macOS 26, che
porta con sé SwiftUI. Nessuna dipendenza esterna — i CBZ si aprono con
`Compression`, che è di sistema.

Per l'**icona** serve Xcode, perché è `actool` a compilare `AppIcon.icon` nelle
varianti che il sistema usa — chiara, scura, colorata — e ad applicarle il
vetro. Senza Xcode la costruzione non si ferma: ripiega su un `.icns` dipinto a
mano, stessa icona ma ferma e senza varianti.

## L'icona

Formato Icon Composer: un PNG con la sola sagoma del simbolo e un `icon.json`
che dice di che colore riempirla. Il vetro — riflessi sui bordi, profondità,
ombra — non è disegnato: lo mette macOS, ed è la ragione per cui le varianti
nascono da sole.

Il simbolo è `book.fill` di SF Symbols e i colori sono quelli di Vault, letti dal
suo `icon.json`: fondo bianco, sfumatura `display-p3(1.00, 0.334, 0.422)` →
`(0.968, 0.440, 0.603)`, traslucenza a 0,5 che verso il basso lascia trasparire
il bianco.

```bash
swift strumenti/icona.swift    # rigenera AppIcon.icon da zero
```

`build.sh` non la rigenera se la trova già: così puoi aprirla con Icon Composer
e ritoccarla senza che la costruzione successiva se la mangi.

## Com'è fatta

| file | cosa fa |
|---|---|
| `Archivio.swift` | legge lo zip di un CBZ senza dipendenze, con `Compression` |
| `Libreria.swift` | scansione delle cartelle e sorveglianza dei cambiamenti |
| `Avanzamento.swift` | a che punto sei, salvato su disco |
| `Immagini.swift` | decodifica delle pagine, copertine, capitolo aperto |
| `Aggiornamento.swift` | controllo delle release e sostituzione del pacchetto |
| `VistaLibreria.swift` | finestra, barra laterale, griglia, ricerca, ordinamento |
| `VistaManga.swift` | scheda della serie con l'elenco dei capitoli |
| `VistaLettore.swift` | la lettura |
| `VistaInformazioni.swift` | il pannello Informazioni |

Il CBZ viene mappato in memoria, non caricato: di un capitolo da cento pagine
restano in RAM solo quelle che stai guardando, più le tre successive già pronte
per quando girerai.

## Strumenti

```bash
swift strumenti/prova.swift    # crea ~/Downloads/Manga di prova con tre capitoli finti
```

Serve a verificare le parti scomode: capitoli 1, 2 e 10 (per l'ordine, che non è
alfabetico), pagine `1.jpg`…`12.jpg` (stessa ragione) e un capitolo salvato senza
compressione, per provare anche quella strada.

## Licenza

GPL-3.0, come Vault. Vedi [LICENSE](LICENSE).
