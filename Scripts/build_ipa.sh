#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
output="${1:-$project_root/build}"
export_options="${2:-}"
team="${AMAZIGHKEY_DEVELOPMENT_TEAM:-}"

mkdir -p "$output"
output="$(cd "$output" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
archive="$work/AmazighKey.xcarchive"
# Keep the resource reproducible from the checked-in dictionaries.
python3 "$project_root/Scripts/build_lexicon.py" \
  --output "$project_root/AmazighKeyExtension/Resources/lexicon.sqlite" \
  --source "fr=$project_root/Dictionaries/fr.tsv" \
  --source "en=$project_root/Dictionaries/en.tsv" \
  --source "kab=$project_root/Dictionaries/kab.tsv" \
  --source "kab=$project_root/Dictionaries/kab-corpus.tsv"


build=(
  xcodebuild archive
  -project "$project_root/AmazighKey.xcodeproj"
  -scheme AmazighKeyApp
  -configuration Release
  -destination 'generic/platform=iOS'
  -archivePath "$archive"
)

if [[ -n "$export_options" ]]; then
  if [[ -z "$team" ]]; then
    echo 'Définissez AMAZIGHKEY_DEVELOPMENT_TEAM avec votre identifiant Apple Developer.' >&2
    exit 2
  fi
  "${build[@]}" DEVELOPMENT_TEAM="$team"
  xcodebuild -exportArchive -archivePath "$archive" -exportPath "$output" \
    -exportOptionsPlist "$export_options"
else
  "${build[@]}" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
  app="$archive/Products/Applications/AmazighKeyApp.app"
  test -x "$app/AmazighKeyApp"
  test -x "$app/PlugIns/AmazighKeyExtension.appex/AmazighKeyExtension"
  test -s "$app/PlugIns/AmazighKeyExtension.appex/lexicon.sqlite"
  mkdir "$work/Payload"
  ditto "$app" "$work/Payload/AmazighKeyApp.app"
  ditto -c -k --keepParent "$work/Payload" "$work/AmazighKey-unsigned.ipa"
  mv -f "$work/AmazighKey-unsigned.ipa" "$output/"
fi
