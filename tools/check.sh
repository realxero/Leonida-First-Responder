#!/usr/bin/env bash
# Offline checks that need no game and no Windows. Used by CI and runnable on any Linux or macOS machine.
#
#   tools/check.sh <VISE source folder>
#
# The VISE folder is a checkout of https://github.com/letilav0/VISE (tag v0.9.0). It supplies the
# script validator, VISE's own Luau libraries and the 1.0.2.1 natives profile.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd -P)"
vise="$(cd "${1:?usage: tools/check.sh <VISE source folder>}" && pwd -P)"
cd "$root"
fail=0

echo "== Locale catalogs match locales/*.json"
python3 -I tools/build-locales.py >/dev/null
if ! git diff --quiet -- scripts/lib/leonida_responder/langues; then
    echo "Run tools/build-locales.py and commit the result:"; git --no-pager diff --stat -- scripts/lib/leonida_responder/langues
    fail=1
fi

echo "== VISE script validator"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/scripts/lib"
cp scripts/*.luau "$tmp/scripts/"
cp -R scripts/lib/leonida_responder "$tmp/scripts/lib/"
cp "$vise"/scripts/lib/*.luau "$tmp/scripts/lib/"
(cd "$tmp" && python3 -I "$vise/scripts/validate-luau-scripts.py" --check \
    --natives "$vise/profiles/natives.1.0.2.1.json" scripts) || fail=1

echo "== Undeclared names"
python3 -I tools/noms-inconnus.py scripts/leonida_responder.luau $(find scripts/lib/leonida_responder -name '*.luau') || fail=1

echo "== Script size (VISE refuses files over 262144 bytes)"
while IFS= read -r -d '' f; do
    size=$(wc -c < "$f")
    if [ "$size" -gt 262144 ]; then echo "$f is $size bytes"; fail=1; fi
done < <(find scripts -name '*.luau' -print0)

echo "== Every file in mods.json exists"
python3 -I - <<'EOF' || fail=1
import json, os, sys
files = json.load(open("mods.json", encoding="utf-8"))["files"]
missing = [f for f in files if not (os.path.isdir(f) if f.endswith("/") else os.path.isfile(f))]
for f in missing:
    print("missing:", f)
# and every file the mod ships is in the list (a package built from mods.json would leave it out)
shipped = []
for root, _, names in os.walk("scripts"):
    shipped += [os.path.join(root, n).replace(os.sep, "/") for n in names if n != "lengths.txt"]
unlisted = [f for f in shipped if f not in files and not any(e.endswith("/") and f.startswith(e) for e in files)]
for f in sorted(unlisted):
    print("not in mods.json:", f)
sys.exit(1 if missing or unlisted else 0)
EOF

echo "== Plugins read the Leonida First Responder save file"
python3 -I - <<'EOF' || fail=1
import sys
want = "\\scripts\\.data\\leonida_responder.json".encode("utf-16le")
bad = [p for p in ("plugins/leonida_native.asi", "plugins/leonida_fr_swat.asi") if want not in open(p, "rb").read()]
for p in bad:
    print(p, "does not contain the leonida_responder.json save path")
sys.exit(1 if bad else 0)
EOF

if [ "$fail" -ne 0 ]; then echo "Checks FAILED"; exit 1; fi
echo "All checks passed"
