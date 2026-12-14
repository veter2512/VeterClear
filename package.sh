#!/bin/bash
set -euo pipefail
bash build.sh
folder=$(mktemp -d "$PWD/build/dmg.XXXXXXXX")
trap 'rm -rf "$folder"' EXIT
ditto build/VeterClear.app "$folder/VeterClear.app"
ln -s /Applications "$folder/Applications"
hdiutil makehybrid -ov -hfs -hfs-volume-name VeterClear -o build/raw.dmg "$folder"
hdiutil convert -ov build/raw.dmg -format UDZO -o build/VeterClear.dmg
hdiutil verify build/VeterClear.dmg
