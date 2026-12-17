#!/usr/bin/env bash
# Baut MatrixSDKFFI.xcframework aus matrix-org/matrix-rust-sdk für iOS, iOS-Simulator und macOS.
#
# Warum es das gibt: Das offizielle Paket element-hq/matrix-rust-components-swift liefert nur
# aarch64-apple-ios und aarch64-apple-ios-sim. Ohne macOS-Slice fehlt Entelli am Mac der Messenger.
# Das SDK selbst kennt das Ziel aarch64-apple-darwin (xtask/src/swift.rs, Platform::Macos); wir
# bauen also mit demselben Werkzeug und Profil wie die offizielle Release
# (matrix-rust-components-swift/.github/workflows/release.yml) und nehmen macOS dazu.
#
# macOS mit arm64 UND x86_64, obwohl kein Intel-Mac im Team ist: Xcode baut Mac-Apps im Release
# universell, und das dynamische Paketprodukt MatrixRustSDK übernimmt eine ARCHS-Einschränkung der
# App nicht (auch nicht projektweit, geprüft 18.12.). Ohne x86_64 scheitert jedes Archivieren am
# Linker, solange nicht jeder Bau ARCHS=arm64 von außen setzt. Kosten: ~15 min Bau, ~25 MB im Zip.
#
# Aufruf:
#   scripts/baue-matrix-sdk.sh                 # nur bauen, Ergebnis unter $AUSGABE
#   scripts/baue-matrix-sdk.sh --veroeffentlichen
#                                              # zusätzlich Package.swift setzen, committen,
#                                              # taggen und als GitHub-Release hochladen
# Umgebung (alle optional):
#   SDK_DIR   Checkout von matrix-rust-sdk (wird am festen Commit angelegt, wenn er fehlt)
#   AUSGABE   Zielordner für Zip, Prüfsumme und Swift-Quellen
#   SCHWER    Vorsatz für schwere Befehle (Standard: ~/.local/bin/schwer, falls vorhanden)
set -euo pipefail

# Fest: der Commit, den element-hq/matrix-rust-components-swift 26.12.17 gebaut hat
# (Release-Text dort). Die Swift-Schnittstelle (FFI) ist damit dieselbe wie im offiziellen Paket.
SDK_COMMIT="997dd25af8db25ae7464a55f9bef20052bfb8185"
UPSTREAM_VERSION="26.12.17"
# Eigene Zählung hinter der Upstream-Version, damit ein Neubau desselben SDK-Stands eine neue
# Version bekommt (SwiftPM verlangt Semver: 26.12.17-entelli.1 ist eine Vorabversion von 26.12.17).
VERSION="${VERSION:-${UPSTREAM_VERSION}-entelli.4}"
PROFILE="small-release-stripped"
TARGETS=(aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin x86_64-apple-darwin)
# Wie Entelli (EntelliKit/Package.swift): iOS 17, macOS 14. Ohne Angabe übersetzt cc die
# C-Abhängigkeiten (SQLite) für die SDK-Version von Xcode, und der Linker warnt bei jeder App.
IOS_DEPLOYMENT_TARGET="17.0"
MACOS_DEPLOYMENT_TARGET="14.0"
REPO="elviooo/entelli-matrix-sdk"

PAKET_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SDK_DIR="${SDK_DIR:-$PAKET_DIR/../matrix-rust-sdk}"
AUSGABE="${AUSGABE:-$PAKET_DIR/../ausgabe}"
if [[ -z "${SCHWER+x}" ]]; then
  if [[ -x "$HOME/.local/bin/schwer" ]]; then SCHWER="$HOME/.local/bin/schwer"; else SCHWER=""; fi
fi
VEROEFFENTLICHEN=0
[[ "${1:-}" == "--veroeffentlichen" ]] && VEROEFFENTLICHEN=1

# Werkzeuge, mit denen 26.12.17-entelli.* gebaut ist. xtask ruft fest `rustup run stable` auf; deshalb wird
# hier geprüft statt gewählt. Abweichung bricht ab (ERLAUBE_ANDERE_WERKZEUGE=1 übergeht das bewusst).
RUST_ERWARTET="rustc 1.100.1 (20ddd0171 2026-11-25)"
XCODE_ERWARTET="Xcode 27.3 Build version 27C47"

export PATH="$HOME/.cargo/bin:$PATH"
command -v rustup >/dev/null || { echo "rustup fehlt (https://rustup.rs, Benutzerordner)." >&2; exit 1; }
rustup target add --toolchain stable "${TARGETS[@]}" >/dev/null
RUST_IST="$(rustup run stable rustc --version)"
XCODE_IST="$(xcodebuild -version | tr '\n' ' ' | sed 's/ $//')"
if [[ "$RUST_IST" != "$RUST_ERWARTET" || "$XCODE_IST" != "$XCODE_ERWARTET" ]]; then
  echo "Werkzeuge weichen ab: $RUST_IST / $XCODE_IST (erwartet $RUST_ERWARTET / $XCODE_ERWARTET)" >&2
  [[ "${ERLAUBE_ANDERE_WERKZEUGE:-0}" == 1 ]] || exit 1
fi

if [[ ! -d "$SDK_DIR/.git" ]]; then
  git init -q "$SDK_DIR"
  git -C "$SDK_DIR" remote add origin https://github.com/matrix-org/matrix-rust-sdk
fi
if [[ "$(git -C "$SDK_DIR" rev-parse HEAD 2>/dev/null || true)" != "$SDK_COMMIT" ]]; then
  git -C "$SDK_DIR" fetch -q --depth 1 origin "$SDK_COMMIT"
  git -C "$SDK_DIR" checkout -q "$SDK_COMMIT"
fi
# Ein veränderter Checkout wäre nicht mehr der festgenagelte Stand.
if [[ -n "$(git -C "$SDK_DIR" status --porcelain --untracked-files=no)" ]]; then
  echo "matrix-rust-sdk hat lokale Änderungen, Abbruch." >&2; exit 1
fi

# Wie die offizielle Release: SDKROOT stört das Übersetzen für andere Ziele als den Mac.
unset SDKROOT
export IPHONEOS_DEPLOYMENT_TARGET="$IOS_DEPLOYMENT_TARGET"
export MACOSX_DEPLOYMENT_TARGET="$MACOS_DEPLOYMENT_TARGET"
# Reproduzierbarkeit: Pfade des Bau-Rechners nicht in die Bibliothek schreiben.
export RUSTFLAGS="--remap-path-prefix=$SDK_DIR=/matrix-rust-sdk --remap-path-prefix=$HOME/.cargo=/cargo"
export SOURCE_DATE_EPOCH="$(git -C "$SDK_DIR" log -1 --format=%ct)"

mkdir -p "$AUSGABE/libs"
cd "$SDK_DIR"
start=$(date +%s)
for target in "${TARGETS[@]}"; do
  fertig="$AUSGABE/libs/$target/libmatrix_sdk_ffi.a"
  # Wiederverwendung nur innerhalb eines Laufs gedacht (Abbruch, Neustart). Für einen neuen SDK-Stand oder andere
  # Einstellungen $AUSGABE vorher leeren.
  if [[ -f "$fertig" ]]; then echo "-- $target schon gebaut, übersprungen"; continue; fi
  echo "-- baue $target ($(date +%H:%M))"
  $SCHWER cargo xtask swift build-framework --profile "$PROFILE" --target "$target" \
    --ios-deployment-target "$IOS_DEPLOYMENT_TARGET" --macos-deployment-target "$MACOS_DEPLOYMENT_TARGET"
  mkdir -p "$(dirname "$fertig")"
  cp "target/$target/$PROFILE/libmatrix_sdk_ffi.a" "$fertig"
  # Zwischenstände eines Ziels fallen nach dem Kopieren weg; die Platte reicht nicht für alle Ziele zugleich.
  rm -rf "target/$target"
done

# Zusammensetzen aus den fertigen Bibliotheken (wie der Release-Schritt der offiziellen Pipeline).
args=()
for target in "${TARGETS[@]}"; do
  mkdir -p "target/$target/$PROFILE"
  cp "$AUSGABE/libs/$target/libmatrix_sdk_ffi.a" "target/$target/$PROFILE/"
  args+=(--target "$target")
done
cargo xtask swift build-framework --profile "$PROFILE" --prebuilt "${args[@]}"
for target in "${TARGETS[@]}"; do rm -rf "target/$target"; done

GEN="$SDK_DIR/bindings/apple/generated"
rm -rf "$AUSGABE/MatrixSDKFFI.xcframework" "$AUSGABE/swift"
cp -R "$GEN/MatrixSDKFFI.xcframework" "$AUSGABE/"
# xcodebuild -create-xcframework schreibt die Bibliotheken in wechselnder Reihenfolge ins Info.plist; ohne
# Sortieren ergäbe derselbe Bau jedes Mal eine andere Prüfsumme.
python3 -I -c '
import plistlib, sys
p = sys.argv[1]
d = plistlib.load(open(p, "rb"))
d["AvailableLibraries"].sort(key=lambda l: l["LibraryIdentifier"])
plistlib.dump(d, open(p, "wb"), sort_keys=True)
' "$AUSGABE/MatrixSDKFFI.xcframework/Info.plist"
cp -R "$GEN/swift" "$AUSGABE/swift"

# Lizenzen gehören zur Binärdatei: Apache-2.0 des SDK, unsere NOTICE und die Texte aller statisch
# eingebundenen Bibliotheken. Sie liegen im XCFramework-Ordner (SwiftPM erwartet im Zip genau das XCFramework).
python3 -I "$PAKET_DIR/scripts/lizenzen.py" "$SDK_DIR" "$(IFS=,; echo "${TARGETS[*]}")" sentry "$PAKET_DIR/THIRD_PARTY_LICENSES.txt"
cp "$PAKET_DIR/LICENSE" "$PAKET_DIR/NOTICE" "$PAKET_DIR/THIRD_PARTY_LICENSES.txt" "$AUSGABE/MatrixSDKFFI.xcframework/"

# Zip ohne Zeitstempel-Rauschen: feste mtime (in UTC, zip speichert Ortszeit), feste Rechte, sortierte
# Reihenfolge, keine Mac-Extras. Sonst hinge die Prüfsumme an Zeitzone und umask des Bau-Rechners.
cd "$AUSGABE"
export TZ=UTC
chmod -R u=rwX,go=rX MatrixSDKFFI.xcframework
find MatrixSDKFFI.xcframework -exec touch -h -t "$(date -r "$SOURCE_DATE_EPOCH" +%Y%m%d%H%M.%S)" {} +
rm -f MatrixSDKFFI.xcframework.zip
find MatrixSDKFFI.xcframework | LC_ALL=C sort | zip -q -X -@ MatrixSDKFFI.xcframework.zip
CHECKSUM="$(swift package compute-checksum MatrixSDKFFI.xcframework.zip)"
echo "$CHECKSUM" > MatrixSDKFFI.xcframework.zip.sha256
dauer=$(( $(date +%s) - start ))
echo "-- fertig in $((dauer / 60)) min: $(du -h MatrixSDKFFI.xcframework.zip | cut -f1) gepackt, Prüfsumme $CHECKSUM"
for target in "${TARGETS[@]}"; do
  echo "   $target: $(du -h "libs/$target/libmatrix_sdk_ffi.a" | cut -f1), $(shasum -a 256 "libs/$target/libmatrix_sdk_ffi.a" | cut -c1-16)…"
done

(( VEROEFFENTLICHEN )) || exit 0

# Veröffentlichen in drei Schritten, weil die Adresse in Package.swift die Kennung des Anhangs braucht:
# 1. Entwurfs-Release mit dem Zip anlegen, 2. Package.swift mit Kennung und Prüfsumme committen und taggen,
# 3. Release auf diesen Tag veröffentlichen.
cd "$PAKET_DIR"
if git rev-parse -q --verify "refs/tags/$VERSION" >/dev/null; then
  echo "Tag $VERSION gibt es schon. Neue Version über VERSION=… setzen." >&2; exit 1
fi
gh release create "$VERSION" -R "$REPO" --draft --title "$VERSION" \
  --notes "matrix-rust-sdk $SDK_COMMIT, Profil $PROFILE, Ziele ${TARGETS[*]} (iOS $IOS_DEPLOYMENT_TARGET, macOS $MACOS_DEPLOYMENT_TARGET). $RUST_IST, $XCODE_IST. Prüfsumme $CHECKSUM. Bau: scripts/baue-matrix-sdk.sh" \
  "$AUSGABE/MatrixSDKFFI.xcframework.zip"
ASSET_ID="$(gh api "repos/$REPO/releases" --jq ".[] | select(.tag_name == \"$VERSION\") | .assets[] | select(.name == \"MatrixSDKFFI.xcframework.zip\") | .id")"
[[ -n "$ASSET_ID" ]] || { echo "Anhang nicht gefunden" >&2; exit 1; }

rm -rf Sources/MatrixRustSDK
mkdir -p Sources/MatrixRustSDK
cp "$AUSGABE"/swift/*.swift Sources/MatrixRustSDK/
sed -i '' -E "s/^let version = \".*\"/let version = \"$VERSION\"/; s/^let checksum = \".*\"/let checksum = \"$CHECKSUM\"/; s/^let sdkCommit = \".*\"/let sdkCommit = \"$SDK_COMMIT\"/; s/^let assetId = \".*\"/let assetId = \"$ASSET_ID\"/" Package.swift
git add Package.swift Sources THIRD_PARTY_LICENSES.txt
git commit -q -m "MatrixSDKFFI $VERSION (matrix-rust-sdk ${SDK_COMMIT:0:10})"
git tag "$VERSION"
git push -q origin HEAD "$VERSION"
gh release edit "$VERSION" -R "$REPO" --tag "$VERSION" --draft=false
echo "-- veröffentlicht: $VERSION, Anhang $ASSET_ID"
