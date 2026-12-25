#!/bin/zsh
# Ada.app'i derler.
#   ./build.sh          build/Ada.app
#   ./build.sh install  derler, ~/Applications'a koyar ve yeniden başlatır
#   ./build.sh debug    test kancalarını da ekler
set -e
cd "$(dirname "$0")"
OUT=build/Ada.app
FLAGS=(-O)
if [[ "$1" == debug ]]; then OUT=build/debug/Ada.app; FLAGS=(-Onone -D DEBUG); fi
rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp Resources/* "$OUT/Contents/Resources/"
cp Info.plist "$OUT/Contents/Info.plist"
# Hedef sürüm elle veriliyor: derleyicinin varsayılanı kurulu macOS'tan yeni olabiliyor.
swiftc "${FLAGS[@]}" -swift-version 5 -target arm64-apple-macosx26.0 \
  -framework AppKit -framework SwiftUI -framework IOKit -framework ServiceManagement \
  Sources/*.swift -o "$OUT/Contents/MacOS/Ada"
codesign --force --sign - "$OUT"
if [[ "$1" == install ]]; then
  pkill -x Ada && sleep 1 || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/Ada.app
  mv "$OUT" ~/Applications/Ada.app   # tek kopya kalsın, açılış kaydı karışmasın
  open ~/Applications/Ada.app
  echo "Kuruldu: ~/Applications/Ada.app"
else
  echo "Hazır: $PWD/$OUT"
fi
