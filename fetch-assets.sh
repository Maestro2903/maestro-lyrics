#!/bin/bash
# Downloads the ransom-note letter cutouts used by the "Ransom Note" style.
#
# These are photographs from the royalty-free Resource Boy ransom-note pack,
# trimmed and downscaled by the ransom-note experiment at
# https://anishfn.vercel.app/experiments/ransom-note
# They are fetched at build time rather than committed, so this repository does
# not redistribute someone else's processed assets.
set -eo pipefail
cd "$(dirname "$0")"

DEST="Resources/ransom"
BASE="https://anishfn.vercel.app/vault/ransom"

if [ -d "$DEST/cutouts" ] && [ "$(ls -1 "$DEST/cutouts" 2>/dev/null | wc -l)" -gt 300 ]; then
  echo ">> Ransom cutouts already present, skipping download."
  exit 0
fi

echo ">> Fetching ransom-note cutouts from $BASE ..."
mkdir -p "$DEST/cutouts"
curl -sfL -o "$DEST/manifest.json" "$BASE/manifest.json"

python3 - "$DEST" <<'PY' > /tmp/maestro_ransom_files.txt
import json,sys
dest=sys.argv[1]
m=json.load(open(f"{dest}/manifest.json"))
print("\n".join(v["file"] for lst in m.values() for v in lst))
PY

xargs -P 8 -I{} curl -sfL --retry 2 -o "$DEST/cutouts/{}" "$BASE/{}" < /tmp/maestro_ransom_files.txt
rm -f /tmp/maestro_ransom_files.txt
echo ">> Downloaded $(ls -1 "$DEST/cutouts" | wc -l) cutouts."
