#!/bin/zsh
# Costruisce Vault Reader.app in /Applications.
#
# Per il codice bastano i Command Line Tools: swiftc e l'SDK di macOS 26, che
# porta con sé SwiftUI. Per l'icona serve actool, che invece arriva con Xcode:
# è lui a trasformare AppIcon.icon nelle varianti che il sistema usa — chiara,
# scura, trasparente, colorata — e ad applicare il vetro. Senza Xcode si
# ripiega su un .icns dipinto a mano, che è la stessa icona ma ferma.
#
# La firma ad-hoc del bundle intero non è un vezzo: senza, il sistema tratta
# l'app come non firmata e certe cose (le finestre ricordate, le notifiche)
# smettono di funzionare in silenzio.

set -e
cd "$(dirname "$0")"

NOME="Vault Reader"
APP="/Applications/$NOME.app"
[[ -n "$1" ]] && APP="$1/$NOME.app"

ACTOOL="/Applications/Xcode.app/Contents/Developer/usr/bin/actool"
[[ -x "$ACTOOL" ]] || ACTOOL="$(xcrun --find actool 2>/dev/null || true)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Non si rigenera se c'è già: così l'icona si può aprire e ritoccare con Icon
# Composer senza che la costruzione successiva se la mangi. Per rifarla da
# capo basta cancellare la cartella AppIcon.icon.
if [[ ! -d AppIcon.icon ]]; then
    echo "→ icona"
    swift strumenti/icona.swift >/dev/null
fi

if [[ -x "$ACTOOL" ]]; then
    echo "→ icona compilata (varianti chiara, scura, trasparente, colorata)"
    "$ACTOOL" AppIcon.icon \
        --compile "$APP/Contents/Resources" \
        --platform macosx \
        --minimum-deployment-target 26.0 \
        --app-icon AppIcon \
        --output-partial-info-plist /tmp/vaultreader-icona.plist >/dev/null
else
    echo "→ icona senza Xcode: ripiego sul .icns, niente varianti"
    iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
fi
rm -rf AppIcon.iconset

echo "→ compilazione"
swiftc -O -parse-as-library \
    -target arm64-apple-macos26.0 \
    -o "$APP/Contents/MacOS/VaultReader" \
    Sorgenti/*.swift

echo "→ bundle"
cp Sorgenti/Info.plist "$APP/Contents/Info.plist"
cp Sorgenti/Risorse/* "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "→ firma"
codesign --force --deep -s - "$APP"

echo "Fatto: $APP"
