#!/bin/sh
# Build libdesound.dylib (dreamengine's synth for LuaJIT FFI, see src/synth.lua).
# Needs a dreamengine checkout; override with DREAMENGINE=/path/to/dreamengine.
# The engine is used unmodified; rebuild after pulling dreamengine
# (runtime/sound_ctx.h is generated there, so pin to a known-good commit).
set -e
cd "$(dirname "$0")"
# the engine repo is dreamengine-studio now; older clones keep the folder name dreamengine
if [ -z "$DREAMENGINE" ]; then
    DREAMENGINE="$HOME/Projects/dreamengine-studio"
    [ -f "$DREAMENGINE/runtime/sound.h" ] || DREAMENGINE="$HOME/Projects/dreamengine"
fi
R="$DREAMENGINE/runtime"
[ -f "$R/sound.h" ] || { echo "no dreamengine runtime at $R" >&2; exit 1; }
# into a temp file, then renamed: a game running with the old library keeps its copy (writing over
# a loaded dylib in place can crash it)
clang -std=gnu11 -O2 -DDE_NO_RAYLIB -I"$R" -dynamiclib desound.c ribbon.c place.c grid.c cloth.c fluid.c hair.c \
    -o libdesound.dylib.new -undefined dynamic_lookup
mv -f libdesound.dylib.new libdesound.dylib
echo "built $(pwd)/libdesound.dylib from dreamengine $(git -C "$DREAMENGINE" rev-parse --short HEAD)"
