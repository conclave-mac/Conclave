#!/bin/bash
# Immagini pubbliche del marchio in docs/screenshots (README, sito, anteprime dei link), tutte da macos/AppIcon.icon:
#   icon.png  256 px, con il margine delle icone di macOS (la tile occupa 208 px, come in un .icns);
#   og.png    1280×640, icona + "Krites" + sottotitolo (anteprima Open Graph).
# Solo macOS: serve ictool di Icon Composer (in Xcode 26). favicon.svg lo scrive scripts/icon/generate.mjs.
# Uso: scripts/icon/render.sh   (variabile ICTOOL per un ictool in un altro percorso)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/docs/screenshots"

# `xcrun ictool` è un altro strumento (compilatore di asset, senza --export-image): serve quello dentro Icon Composer.
candidates=()
[[ -n "${ICTOOL:-}" ]] && candidates+=("$ICTOOL")
if dev="$(xcode-select -p 2>/dev/null)"; then
  candidates+=("$dev/../Applications/Icon Composer.app/Contents/Executables/ictool")
fi
candidates+=("/Applications/Icon Composer.app/Contents/Executables/ictool")
tool=""
for c in "${candidates[@]}"; do
  if [[ -x "$c" ]]; then tool="$c"; break; fi
done
if [[ -z "$tool" ]]; then
  echo "render.sh: ictool di Icon Composer non trovato. Percorsi cercati:" >&2
  printf '  %s\n' "${candidates[@]}" >&2
  echo "Installa Xcode 26 (contiene Icon Composer) o indica il percorso con ICTOOL=<file>." >&2
  exit 1
fi
echo "ictool: $tool"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
# Tile mascherata, senza margine, in Display P3 a 16 bit: la converte compose.swift.
"$tool" "$ROOT/macos/AppIcon.icon" --export-image --output-file "$TMP/tile.png" \
  --platform macOS --rendition Default --width 1024 --height 1024 --scale 1 >/dev/null
[[ -s "$TMP/tile.png" ]] || { echo "render.sh: ictool non ha prodotto l'immagine" >&2; exit 1; }

mkdir -p "$OUT"
xcrun swift "$ROOT/scripts/icon/compose.swift" "$TMP/tile.png" "$OUT"
