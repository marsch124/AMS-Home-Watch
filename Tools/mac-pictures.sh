#!/bin/bash
# Pictures of the Mac screens with invented values, taken behind the user's work.   Tools/mac-pictures.sh <window id helper>
# The copy has its OWN bundle id: with the real id an unsigned copy makes the Mac ask to open the real app's data.
cd "$(dirname "$0")/.."; WINID="$1"; ID=com.schabbauer.AMSHomeWatch.pictures; mkdir -p build/shots
xcodebuild build -project AMSHomeWatch.xcodeproj -scheme AMSHomeWatchMac -configuration Debug -derivedDataPath build/ddmac \
  CODE_SIGN_IDENTITY=- PRODUCT_BUNDLE_IDENTIFIER=$ID 2>&1 | grep -E "error:|BUILD" | sort -u
B="$PWD/build/ddmac/Build/Products/Debug/AMS Home Watch.app"
[ "$(defaults read "$B/Contents/Info" CFBundleIdentifier)" = "$ID" ] || { echo "wrong bundle id, stopped"; exit 1; }
one() { n=$1; shift; "$B/Contents/MacOS/AMS Home Watch" "$@" >/dev/null 2>&1 & P=$!
  for _ in $(seq 16); do sleep 0.5; "$WINID" $P | awk '$2==0 && $4>200' | grep -q . && break; done; sleep 2
  "$WINID" $P | awk '$2==0 && $4>200 {print $1, $4}' > build/shots/$n.txt
  [ -s build/shots/$n.txt ] || echo "$n: NO WINDOW"
  while read id h; do screencapture -x -o -l$id "build/shots/$n-$h.png" && echo "$n-$h"; done < build/shots/$n.txt
  kill $P; rm -f build/shots/$n.txt; }
one mac-now -sample:soon & one mac-diary-dark -sample:well -tab:diary -dark &
one mac-limits -sample:well -tab:settings -sheet:limits & one mac-setup-dark -sample:well -role:home -tab:settings -sheet:mac -dark &
wait
