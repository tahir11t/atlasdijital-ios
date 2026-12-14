#!/bin/bash
# Starts the app on a simulated iPhone, downloads test videos, and shows the results on the run page.
set -uo pipefail
APP=$1; ID=com.atlasdijital.phone
PHONE=$(xcrun simctl list devices available | grep -E "iPhone" | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl boot "$PHONE"; xcrun simctl bootstatus "$PHONE" >/dev/null
xcrun simctl install "$PHONE" "$APP" || { echo "::error::install failed"; exit 1; }

picture() { # name: puts a small picture of the screen in the results, in pieces (one message holds 4096 characters)
  xcrun simctl io "$PHONE" screenshot shot.png >/dev/null 2>&1
  sips -Z 760 -s format jpeg -s formatOptions 40 shot.png --out shot.jpg >/dev/null
  base64 -i shot.jpg | tr -d '\n' | fold -w 4000 | awk -v n="$1" '{ printf "::%s title=picture-%s-%02d::%s\n", (n == "ar" ? "warning" : "notice"), n, NR, $0 }'
}

xcrun simctl launch "$PHONE" $ID --selftest "https://storage.googleapis.com/shaka-demo-assets/angel-one/dash.mpd" "https://archive.org/details/BigBuckBunny_124" || echo "::error::the app did not start"
REPORT="$(xcrun simctl get_app_container "$PHONE" $ID data)/Documents/selftest.txt"
for i in $(seq 1 150); do grep -q FINISHED "$REPORT" 2>/dev/null && break; sleep 5; done
text=$(cat "$REPORT" 2>/dev/null | cut -c1-700 | sed 's/%/%25/g' | awk '{printf "%s%%0A", $0}')
echo "::error title=selftest::$text"
picture en
xcrun simctl terminate "$PHONE" $ID
xcrun simctl launch "$PHONE" $ID -AppleLanguages "(ar)" >/dev/null; sleep 6
picture ar
CRASH=$(ls -t ~/Library/Logs/DiagnosticReports/Atlasdijital*.ips 2>/dev/null | head -1)
[ -n "$CRASH" ] && { echo "::error title=crash::$(tail -n +2 "$CRASH" | python3 -c 'import json,sys; d=json.load(sys.stdin); t=d["threads"][d.get("faultingThread",0)]; print(d.get("exception"), d.get("termination"), [f.get("symbol") for f in t["frames"][:14]])')"; }
[ "$(grep -c "video done" "$REPORT")" = 2 ] && grep -q "youtube script.*solved.*ZdZ" "$REPORT"
