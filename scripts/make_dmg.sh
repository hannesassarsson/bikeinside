#!/bin/bash
# Usage: scripts/make_dmg.sh path/to/Pedly.app Output.dmg
# Builds a drag-to-Applications disk image with first-launch instructions.
set -euo pipefail
APP="$1"; OUT="$2"
STAGE="$(mktemp -d)/Pedly"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/Läs mig först.txt" <<'TXT'
Installera Pedly
=====================
1. Dra Pedly till mappen Program (Applications).
2. Första gången: öppna Pedly. macOS säger att appen inte kan verifieras
   (den är gratis och inte signerad av Apple).
3. Gå till Systeminställningar → Integritet och säkerhet, scrolla ner och tryck
   "Öppna ändå" vid Pedly. Därefter startar den som vanligt.

Install Pedly
==================
1. Drag Pedly into Applications.
2. First launch: macOS says the app can't be verified (it's free and not signed by Apple).
3. Open System Settings → Privacy & Security, scroll down and click "Open Anyway".
TXT
hdiutil create -volname "Pedly" -srcfolder "$STAGE" -ov -format UDZO "$OUT"
ls -la "$OUT"
