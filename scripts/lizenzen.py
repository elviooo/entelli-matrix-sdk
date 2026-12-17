#!/usr/bin/env python3
"""Schreibt THIRD_PARTY_LICENSES.txt: alle Rust-Bibliotheken, die in libmatrix_sdk_ffi.a landen, mit Lizenzangabe
und dem Wortlaut ihrer Lizenz- und NOTICE-Dateien.

Warum: Die Binärdatei bindet ~500 Bibliotheken statisch ein. MIT, BSD und Apache-2.0 verlangen, dass ihr Lizenztext
(bzw. die NOTICE) der weitergegebenen Binärdatei beiliegt. Gezählt wird mit `cargo tree` für genau das Ziel und die
Features des Baus, nur normale Abhängigkeiten (Bau- und Test-Abhängigkeiten landen nicht in der Bibliothek).

Aufruf: lizenzen.py <matrix-rust-sdk> <ziel-triple[,ziel-triple…]> <features> <ausgabe>
"""
import json
import pathlib
import subprocess
import sys

sdk, ziel, features, ausgabe = sys.argv[1:5]
ziele = [z for t in ziel.split(",") for z in ("--target", t)]

baum = subprocess.run(
    ["cargo", "tree", "--locked", "-p", "matrix-sdk-ffi", "--features", features, *ziele,
     "-e", "normal", "--prefix", "none", "--format", "{p}"],
    cwd=sdk, check=True, capture_output=True, text=True).stdout
# Zeilen wie "tokio v1.48.0" oder "matrix-sdk v0.21.0 (/pfad)"; "(*)" markiert Wiederholungen.
paare = set()
for zeile in baum.splitlines():
    teile = zeile.split()
    if len(teile) >= 2 and teile[1].startswith("v"):
        paare.add((teile[0], teile[1][1:]))

meta = json.loads(subprocess.run(
    ["cargo", "metadata", "--locked", "--all-features", "--format-version", "1", *[a.replace("--target", "--filter-platform") for a in ziele]],
    cwd=sdk, check=True, capture_output=True, text=True).stdout)
pakete = {(p["name"], p["version"]): p for p in meta["packages"]}

fehlend = sorted(p for p in paare if p not in pakete)
if fehlend:
    sys.exit(f"Ohne Metadaten: {fehlend[:5]}")

MIT = """Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
documentation files (the "Software"), to deal in the Software without restriction, including without limitation the
rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit
persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the
Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""

TEXTE = ("license", "licence", "copying", "notice", "unlicense", "copyright")
ohne_text = []
with open(ausgabe, "w", encoding="utf-8") as f:
    f.write("Statisch eingebundene Rust-Bibliotheken in MatrixSDKFFI (matrix-sdk-ffi, "
            f"Ziel {ziel}, Features {features}).\n")
    f.write(f"Anzahl: {len(paare)}\n\n")
    for name, version in sorted(paare):
        p = pakete[(name, version)]
        ordner = pathlib.Path(p["manifest_path"]).parent
        f.write("=" * 79 + "\n")
        f.write(f"{name} {version}\nLizenz: {p.get('license') or p.get('license_file') or 'nicht angegeben'}\n")
        if p.get("repository"):
            f.write(f"Quelle: {p['repository']}\n")
        dateien = sorted(d for d in ordner.iterdir() if d.is_file() and d.name.lower().startswith(TEXTE))
        # Arbeitsbereichs-Pakete des SDK tragen keine eigene Datei; für sie gilt LICENSE der Wurzel (Apache-2.0).
        if not dateien and str(ordner).startswith(str(pathlib.Path(sdk).resolve())):
            dateien = [pathlib.Path(sdk) / "LICENSE"]
        # Git-Abhängigkeiten (ruma, tantivy, uniffi …) liegen als Unterordner ihres Repos; die Lizenz steht an dessen Wurzel.
        oben = ordner
        for _ in range(3):
            if dateien or oben.parent == oben:
                break
            oben = oben.parent
            dateien = sorted(d for d in oben.iterdir() if d.is_file() and d.name.lower().startswith(TEXTE))
        if not dateien:
            ohne_text.append(f"{name} {version}")
            autoren = ", ".join(p.get("authors") or []) or f"die Autorinnen und Autoren von {name}"
            f.write(f"\nDas Paket enthält keine Lizenzdatei. Copyright (c) {autoren}. Es gilt die oben genannte Lizenz;\n"
                    "Wortlaut im Anhang am Ende dieser Datei.\n")
        for d in dateien:
            f.write(f"\n--- {d.name} ---\n")
            f.write(d.read_text(encoding="utf-8", errors="replace").rstrip() + "\n")
        f.write("\n")

    # Anhang: Wortlaute der Lizenzen, deren Pakete keinen Text mitbringen (Apache-2.0, MIT, MPL-2.0).
    f.write("=" * 79 + "\nANHANG: Lizenztexte\n\n--- Apache-2.0 ---\n")
    f.write((pathlib.Path(sdk) / "LICENSE").read_text(encoding="utf-8").rstrip() + "\n\n--- MIT ---\n" + MIT + "\n--- MPL-2.0 ---\n")
    mpl = next((d for d in pathlib.Path(pakete[next(iter(sorted(paare)))]["manifest_path"]).parents[1].glob("*/LICENSE*")
                if d.is_file() and d.read_text(encoding="utf-8", errors="replace").startswith("Mozilla Public License Version 2.0")), None)
    if mpl is None:
        sys.exit("Wortlaut der MPL-2.0 im Cargo-Register nicht gefunden")
    f.write(mpl.read_text(encoding="utf-8").rstrip() + "\n")

print(f"{len(paare)} Bibliotheken, ohne eigene Lizenzdatei: {len(ohne_text)}")
for n in ohne_text:
    print(f"  {n}")
