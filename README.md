# entelli-matrix-sdk

Matrix Rust SDK als Swift-Paket **mit macOS**. Gleicher SDK-Stand und gleiches Profil wie
[element-hq/matrix-rust-components-swift](https://github.com/element-hq/matrix-rust-components-swift)
26.12.17, zusätzlich macOS (`aarch64-apple-darwin`, `x86_64-apple-darwin`). Damit läuft der Messenger in der Mac-App von
Entelli (elviooo/entelli).

| | |
|---|---|
| SDK | matrix-org/matrix-rust-sdk @ `997dd25af8db25ae7464a55f9bef20052bfb8185` |
| Ziele | `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `aarch64-apple-darwin`, `x86_64-apple-darwin` |
| Mindestens | iOS 17, macOS 14 |
| Profil | `small-release-stripped` (wie die offizielle Release) |
| Produkt | `MatrixRustSDK` (gleicher Modulname wie das offizielle Paket) |

**macOS universell (arm64 + x86_64).** Im Team gibt es keinen Intel-Mac, aber Xcode baut Mac-Apps
im Release universell, und das dynamische Produkt `MatrixRustSDK` übernimmt eine
`ARCHS`-Einschränkung der App nicht (auch nicht projektweit gesetzt, geprüft am 18.12.2026). Mit nur
arm64 scheiterte jedes Archivieren am Linker. Der iOS-Simulator ist nur arm64 (wie offiziell).

## Einbinden

```swift
.package(url: "https://github.com/elviooo/entelli-matrix-sdk", exact: "26.12.17-entelli.4"),
// …
.product(name: "MatrixRustSDK", package: "entelli-matrix-sdk"),
```

Das Repo ist privat. Die Quellen holt SwiftPM per Git (wie jedes andere private Repo), das Zip mit
der Bibliothek dagegen über die GitHub-API. Dafür braucht jeder Rechner, der baut, einen Eintrag in
`~/.netrc` (Token mit Lesezugriff auf dieses Repo, z. B. aus `gh auth token`):

```
machine api.github.com
  login x-access-token
  password <token>
```

Ohne den Eintrag scheitert die Paketauflösung mit 404 beim Laden von `MatrixSDKFFI`.

## Bauen

```sh
scripts/baue-matrix-sdk.sh                    # baut nach ../ausgabe, ändert nichts am Repo
scripts/baue-matrix-sdk.sh --veroeffentlichen # dazu Release, Package.swift, Tag
```

Voraussetzungen: Xcode 27.3 (27C47), `rustup` mit stable = rustc 1.100.1 (das Skript prüft beides),
~15 GB freier Platz während des Baus. Gemessen am 17./18.12.2026 auf M4 Pro: je Ziel 8–15 Minuten. Das Skript
holt das SDK am festen Commit, baut die Ziele nacheinander (Zwischenstände eines Ziels werden danach
gelöscht), setzt das XCFramework mit `cargo xtask swift build-framework --prebuilt` zusammen, legt
die Lizenzen bei und packt mit fester Zeit und Reihenfolge.

Neue SDK-Version: `SDK_COMMIT` und `UPSTREAM_VERSION` im Skript auf den Stand einer offiziellen
Release setzen (Commit steht im Release-Text von element-hq/matrix-rust-components-swift), dann die
FFI-Änderungen in Entelli nachziehen.

## Lizenz

Apache-2.0 (`LICENSE`), Herkunft und Änderungen in `NOTICE`, Lizenzen der statisch eingebundenen
Bibliotheken in `THIRD_PARTY_LICENSES.txt`. Alle drei Dateien liegen auch im XCFramework.
