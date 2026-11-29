#!/bin/bash
# Usage: scripts/make_dmg.sh path/to/Bikeinside.app Output.dmg
# Builds a drag-to-Applications disk image with first-launch instructions.
set -euo pipefail
APP="$1"; OUT="$2"
STAGE="$(mktemp -d)/Bikeinside"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Läs mig först.txt" <<'TXT'
Installera Bikeinside
=====================
1. Dra Bikeinside till mappen Program (Applications).
2. Första gången: öppna Bikeinside. macOS säger att appen inte kan verifieras
   (den är gratis och inte signerad av Apple).
3. Gå till Systeminställningar → Integritet och säkerhet, scrolla ner och tryck
   "Öppna ändå" vid Bikeinside. Därefter startar den som vanligt.

Install Bikeinside
==================
1. Drag Bikeinside into Applications.
2. First launch: macOS says the app can't be verified (it's free and not signed by Apple).
3. Open System Settings → Privacy & Security, scroll down and click "Open Anyway".
TXT
hdiutil create -volname "Bikeinside" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
ls -la "$OUT"
