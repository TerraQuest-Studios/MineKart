#!/bin/bash
# Puts the website together: the landing page, and the game running on luanti-wasm.
#
#   web/build_site.sh <luanti-wasm www folder> <output folder>
#
# Needs GNU tar and zstd. The d240z submodule has to be checked out.
set -euo pipefail

if [ $# -ne 2 ]; then
    echo "Usage: $0 <luanti-wasm www folder> <output folder>" >&2
    exit 1
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
engine_www="$(cd "$1" && pwd)"
mkdir -p "$2"
out="$(cd "$2" && pwd)"

if [ -n "$(ls -A "$out")" ]; then
    echo "$out is not empty" >&2
    exit 1
fi
if [ ! -f "$root/mods/d240z/init.lua" ]; then
    echo "mods/d240z is missing, run: git submodule update --init" >&2
    exit 1
fi

# luanti-wasm puts everything but its own index.html in a folder with a random name
launchers=("$engine_www"/*/launcher.js)
if [ ${#launchers[@]} -ne 1 ] || [ ! -f "${launchers[0]}" ]; then
    echo "Expected exactly one luanti-wasm release in $engine_www" >&2
    exit 1
fi
engine_dir="$(dirname "${launchers[0]}")"
engine="$(basename "$engine_dir")"

# Landing page
cp "$root/web/index.html" "$root/web/background.jpg" "$out/"
cp "$root/menu/header.png" "$root/menu/icon.png" "$out/"
cp "$root/mods/mk_kart_manager/fonts/bold.ttf" "$out/font.ttf"

# Game page
mkdir "$out/game"
cp "$root/web/game/coi-serviceworker.js" "$out/game/"
sed "s/%ENGINE%/$engine/g" "$root/web/game/index.html" > "$out/game/index.html"
cp -r "$engine_dir" "$out/game/$engine"

# The game itself. Packs are unpacked into /, and Luanti lives in /luanti.
# Sorted and without dates or owners, so the same game always makes the same pack.
tar -C "$root" -cf - \
    --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    --exclude=.git --exclude=.github --exclude=screenshot.png \
    --transform='s,^,luanti/games/minekart/,' \
    game.conf LICENSE.md menu mods \
    | zstd -q -19 -o "$out/game/$engine/packs/minekart.pack"

echo "Built $out with engine $engine"
