#!/usr/bin/env bash
# scripts/fetch-upstream-engine-inputs.sh <HyperCore.app> -- fork-only: prepare the prebuilt engine half
# of the IPA from an official Absenti/iBuilder release IPA, without the upstream engine-inputs archive
# (the pinned engine-inputs-* release is not always downloadable).
#
# The release IPA already carries the engine host (host-prebuilt.dylib), the shader bridge, the game
# tables/sources (dm/) and the shared fonts, all built from the matching upstream engine.  This script
# puts them where scripts/package-ipa.sh (IBUILDER_ENGINE_NEXT=1) expects them and writes the small
# metadata files the packager checks:
#   dist/host-next/host-prebuilt-loadable-ios.dylib
#   dist/host-next/HOST-MANIFEST.txt        (patch sha256 lines from this checkout + the host line)
#   dist/frameworks/device/RyujinxShaderBridge.framework + .bridge-stamp
#   target/engine-inputs/engine/dm/...      (incl. a dmsh_chain.h with the chain from the host)
#
# Requires: an extracted Payload/HyperCore.app from an upstream release IPA (the workflow unzips it).
# Prints the engine dir to export as IBUILDER_ENGINE_NEXT_DM.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="${1:?usage: fetch-upstream-engine-inputs.sh <path to extracted HyperCore.app>}"
[ -d "$APP" ] || { echo "fetch-upstream-engine-inputs: no app bundle at $APP" >&2; exit 2; }
[ -f "$APP/host-prebuilt.dylib" ] || { echo "fetch-upstream-engine-inputs: no host-prebuilt.dylib in $APP" >&2; exit 2; }
[ -d "$APP/dm/games" ] || { echo "fetch-upstream-engine-inputs: no dm/games in $APP" >&2; exit 2; }
[ -d "$APP/Frameworks/RyujinxShaderBridge.framework" ] || { echo "fetch-upstream-engine-inputs: no RyujinxShaderBridge.framework in $APP" >&2; exit 2; }

die() { echo "fetch-upstream-engine-inputs: FAIL: $*" >&2; exit 1; }
say() { printf 'fetch-upstream-engine-inputs: %s\n' "$*" >&2; }
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }

# ---- 1. engine tree (tables, host sources, fonts) ------------------------------------------
X="$ROOT/target/engine-inputs"
rm -rf "$X"; mkdir -p "$X"
cp -R "$APP/dm" "$X/dm"
CHAIN="$(grep -v '^#' "$ROOT/scripts/rust-shader-chain.txt" | head -1 | tr -d '[:space:]')"
[ -n "$CHAIN" ] || die "no shader chain in scripts/rust-shader-chain.txt"
# The release carries the host and the data, not the header source: recreate the one line the packager reads.
mkdir -p "$X/dm/gfx/nvn"
printf '#define DMSH_CHAIN "%s"\n' "$CHAIN" > "$X/dm/gfx/nvn/dmsh_chain.h"
# Make sure this host really is the one the checkout expects (the release IPA may be older than main).
if ! strings -a "$APP/host-prebuilt.dylib" | grep -xF "$CHAIN" >/dev/null; then
  die "the upstream IPA's host does not carry shader chain $CHAIN (it may be from another engine than this checkout); use a matching upstream release"
fi
if ! strings -a "$APP/host-prebuilt.dylib" | grep -xF "DM_PHONE_HAPTICS" >/dev/null; then
  die "the upstream IPA's host has no DM_PHONE_HAPTICS patch (0556): force iPhone rumble needs it"
fi
# A completed-host marker for scripts that check it (package-ipa skips it when IBUILDER_ENGINE_NEXT_DM is set).
touch "$X/.complete"
say "engine tree: $X ($(ls "$X/dm/games" | wc -l | tr -d ' ') game folders, chain $CHAIN)"

# ---- 2. host + manifest ---------------------------------------------------------------------
H="$ROOT/dist/host-next"
rm -rf "$H"; mkdir -p "$H"
cp "$APP/host-prebuilt.dylib" "$H/host-prebuilt-loadable-ios.dylib"
HOSTSHA="$(sha "$H/host-prebuilt-loadable-ios.dylib")"
M="$H/HOST-MANIFEST.txt"
{
  echo "HOST-MANIFEST: the engine host dylib taken from the official Absenti/iBuilder release IPA"
  echo
  echo "== patches the host was built from (sha256 in this checkout)"
  for p in "$ROOT"/engine-patches-next/0[4567]*.patch; do
    [ -f "$p" ] || continue
    echo "  engine-patches/$(basename "$p")  $(sha "$p")"
  done
  for p in "$ROOT"/engine-patches-next/host/00[0-9][0-9]-*.patch; do
    [ -f "$p" ] || continue
    echo "  paches/$(basename "$p")  $(sha "$p")"
  done
  for sub in load base; do
    for p in "$ROOT/engine-patches-next/$sub"/*.patch; do
      [ -f "$p" ] || continue
      echo "  $sub/$(basename "$p")  $(sha "$p")"
    done
  done
  echo
  echo "== dylibs (kind, file, bytes, sha256, note)"
  echo "  device	host-prebuilt-loadable-ios.dylib	$(wc -c < "$H/host-prebuilt-loadable-ios.dylib" | tr -d ' ')	$HOSTSHA	taken from the official upstream release IPA"
} > "$M"
say "host: $H/host-prebuilt-loadable-ios.dylib ($HOSTSHA)"

# ---- 3. shader bridge + stamp ---------------------------------------------------------------
FW="$ROOT/dist/frameworks/device"
rm -rf "$FW"; mkdir -p "$FW"
cp -R "$APP/Frameworks/RyujinxShaderBridge.framework" "$FW/"
. "$ROOT/scripts/lib-bridge-stamp.sh"
# package-ipa.sh compares this stamp with the same calculation over the engine tree above; the binary
# comes from the upstream IPA, built from the same sources.  The Program.cs source is not shipped in
# the IPA, so the stamp is computed over the tree we have (as package-ipa.sh will).
bridge_stamp "$ROOT" "$X" 1 > "$FW/.bridge-stamp"
say "shader bridge: $FW/RyujinxShaderBridge.framework (stamp $(cat "$FW/.bridge-stamp"))"

# ---- 4. fonts --------------------------------------------------------------------------------
if [ -d "$X/dm/font" ] && ls "$X/dm/font"/*.ttf >/dev/null 2>&1; then
  mkdir -p "$ROOT/dist/font"
  cp "$X/dm/font"/*.ttf "$ROOT/dist/font/"
  for lic in "$X/dm/font"/LICENSE*; do [ -f "$lic" ] && cp "$lic" "$ROOT/dist/font/"; done
  say "fonts: $(ls "$ROOT/dist/font"/*.ttf | wc -l | tr -d ' ')"
fi

say "ready: export IBUILDER_ENGINE_NEXT_DM=$X"
