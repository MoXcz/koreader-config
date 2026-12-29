#!/usr/bin/env bash
# Run after changing anything, then commit and push.
# usage: build.sh           rebuild manifest.txt
#        build.sh --fonts   download the fonts again first

set -euo pipefail
cd "$(dirname "$(realpath "$0")")"

fetch() {
  curl -fsSL --create-dirs -o "$2" "$1"
}

if [[ ${1:-} == --fonts || ! -d fonts ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  fetch https://github.com/nicoverbruggen/libron/releases/latest/download/Libron_R.zip "$tmp/libron.zip"
  mkdir -p fonts/libron
  unzip -qoj "$tmp/libron.zip" '*.ttf' -d fonts/libron
  fetch https://raw.githubusercontent.com/nicoverbruggen/libron/HEAD/LICENSE fonts/libron/LICENSE
  # Single-weight files: a variable font shows up in KOReader without a real bold.
  for style in Regular Italic Bold BoldItalic; do
    fetch "https://raw.githubusercontent.com/cyrealtype/Lora-Cyrillic/HEAD/fonts/ttf/Lora-$style.ttf" "fonts/lora/Lora-$style.ttf"
    fetch "https://raw.githubusercontent.com/googlefonts/literata/HEAD/fonts/ttf/Literata-$style.ttf" "fonts/literata/Literata-$style.ttf"
  done
  fetch https://raw.githubusercontent.com/google/fonts/main/ofl/lora/OFL.txt fonts/lora/OFL.txt
  fetch https://raw.githubusercontent.com/google/fonts/main/ofl/literata/OFL.txt fonts/literata/OFL.txt
fi

python3 -m json.tool settings.json >/dev/null

folders=()
for folder in fonts styletweaks patches icons plugins; do
  [[ -d $folder ]] && folders+=("$folder")
done
find "${folders[@]}" -type f -print0 | sort -z | xargs -0 sha256sum >manifest.txt
echo "manifest.txt: $(wc -l <manifest.txt) files"
