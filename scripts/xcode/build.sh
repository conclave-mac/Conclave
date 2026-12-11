#!/bin/zsh
# PROTOTIPO (fase di fattibilità): compila Krites.app con xcodebuild da project.yml (XcodeGen).
# Non sostituisce scripts/build-app.sh. Solo build, niente avvio dell'app.
# Uso: scripts/xcode/build.sh            (build nella cartella OUT_DIR, predefinita dist/xcode-out)
# Variabili come build-app.sh: ARCHS ("arm64 x86_64"), VERSION, BUILD_NUMBER, NODE_BIN, OUT_DIR, SIGNING_P12,
# SIGNING_P12_PASSWORD. XCODEGEN=<percorso> se xcodegen non è nel PATH (brew install xcodegen).
set -euo pipefail

ROOT="${0:A:h:h:h}"
cd "$ROOT"
OUT="${OUT_DIR:-$ROOT/dist/xcode-out}"
ARCHS_STR="${ARCHS:-$(uname -m)}"
VERSION="${VERSION:-$(node -p 'require(process.argv[1]).version' "$ROOT/package.json")}"
XCODEGEN="${XCODEGEN:-$(command -v xcodegen || true)}"
[[ -x "$XCODEGEN" ]] || { echo "xcodegen non trovato: brew install xcodegen (o XCODEGEN=<percorso>)"; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "→ Generazione del progetto"
mkdir -p "$ROOT/dist/xcode"
"$XCODEGEN" generate --spec "$ROOT/project.yml" --project "$ROOT/dist/xcode" --quiet

SIGN=(CODE_SIGN_IDENTITY=-)
SIGNING_P12="${SIGNING_P12:-$HOME/.config/conclave/signing.p12}"
if [[ -z "${SIGNING_P12_PASSWORD:-}" && -f "$HOME/.config/conclave/signing.pass" ]]; then
  SIGNING_P12_PASSWORD="$(<"$HOME/.config/conclave/signing.pass")"
fi
if [[ -f "$SIGNING_P12" && -n "${SIGNING_P12_PASSWORD:-}" ]]; then
  echo "→ Firma (certificato del progetto, portachiavi temporaneo)"
  KC="$TMP/signing.keychain-db"
  KCPASS="$(openssl rand -hex 16)"
  OLD_KCS=("${(@f)$(security list-keychains -d user | sed -E 's/^[[:space:]]*"//; s/"[[:space:]]*$//')}")
  trap 'security list-keychains -d user -s "${OLD_KCS[@]}"; rm -rf "$TMP"' EXIT
  security create-keychain -p "$KCPASS" "$KC"
  security set-keychain-settings "$KC"
  security unlock-keychain -p "$KCPASS" "$KC"
  security import "$SIGNING_P12" -k "$KC" -P "$SIGNING_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPASS" "$KC" >/dev/null
  security list-keychains -d user -s "$KC" "${OLD_KCS[@]}"
  CERT_SHA1="$(security find-certificate -a -Z "$KC" | awk '/SHA-1/ {print $3; exit}')"
  SIGN=(CODE_SIGN_IDENTITY="$CERT_SHA1" OTHER_CODE_SIGN_FLAGS="--keychain $KC")
else
  echo "→ Firma ad-hoc (certificato del progetto assente)"
fi

echo "→ xcodebuild (${ARCHS_STR})"
rm -rf "$OUT"
NODE_BIN="${NODE_BIN:-}" xcodebuild -project "$ROOT/dist/xcode/Krites.xcodeproj" -scheme Krites -configuration Release \
  -derivedDataPath "$TMP/dd" CONFIGURATION_BUILD_DIR="$OUT" ARCHS="$ARCHS_STR" ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="${BUILD_NUMBER:-1}" "${SIGN[@]}" build
echo "✓ Pronta: $OUT/Krites.app"
