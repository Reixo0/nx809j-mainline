#!/usr/bin/env bash
# Pack a staged LarksDroid update bundle and publish it as a GitHub Release on
# Reixo0/larks-droid so phones can update with `sudo nx809j-larksdroid-update`.
#
# Usage: scripts/larksdroid-release.sh <bundle-dir> [tag]
#   REPO     GitHub repo (default Reixo0/larks-droid)
#   OUT      output directory for the compressed tarball (default out/larksdroid-release)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
REPO=${LARKSDROID_REPO:-Reixo0/larks-droid}
OUT=$(realpath -m "${OUT:-$ROOT/out/larksdroid-release}")
BUNDLE=${1:-}
TAG=${2:-}

die() { echo "larksdroid-release: $*" >&2; exit 1; }

[[ -n $BUNDLE && -d $BUNDLE ]] || die "usage: $0 <bundle-dir> [tag]"
BUNDLE=$(realpath "$BUNDLE")
[[ -f $BUNDLE/larksdroid-update.json ]] || die "$BUNDLE has no larksdroid-update.json"

command -v gh >/dev/null || die "gh CLI is required"
command -v zstd >/dev/null || die "zstd is required"
gh auth status >/dev/null 2>&1 || die "gh is not authenticated: run 'gh auth login'"

if [[ -z $TAG ]]; then
  SRC=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print((d.get("source_identity") or d.get("source") or "").split("+")[0])' "$BUNDLE/larksdroid-update.json")
  TAG="v$(date +%Y.%m.%d)-${SRC:-bundle}"
fi

mkdir -p "$OUT"
TARBALL="$OUT/larksdroid-bundle-$TAG.tar.zst"
SHAFILE="$TARBALL.sha256"

echo "Packing $BUNDLE -> $TARBALL ..."
tar -C "$BUNDLE" --owner=0 --group=0 --sort=name \
  -I "zstd -T0 -9" -cf "$TARBALL" .
(cd "$OUT" && sha256sum "$(basename "$TARBALL")" > "$SHAFILE")
ls -lh "$TARBALL" "$SHAFILE"

echo "Publishing GitHub Release $TAG to $REPO..."
gh release create "$TAG" \
  --repo "$REPO" \
  --title "LarksDroid $TAG" \
  --notes "LarksDroid update bundle ($TAG). Install on the phone with \`sudo nx809j-larksdroid-update\`." \
  "$TARBALL" "$SHAFILE"
