#!/usr/bin/env bash


set -uo pipefail
APP="$1"; OUT="$2"; ID=com.example.myapp
ONLY="${SCREENS:-}"
LOGS=$(mktemp -d)
SCREENS="${SCREENS:-bugun bugun-sigmayan bugun-ogun bugun-ileri calisiyor bitir odak tus tus-kitaplar tus-kaynaklar tus-kitap tus-sira tus-doldurma tus-oneri tus-tekrar tus-yanlis tus-kayitlar tus-kayit-ekle tus-toplu tus-yol tus-turlar tus-hedef tus-kartlar tus-kart-deste tus-kart-serbest yasam yasam-beslenme yasam-antrenman yasam-bateri yasam-uyku yasam-vucut yasam-saglik yasam-kartlar aliskanlik ilerleme koc koc-plan koc-yaziyor koc-bekleyen koc-toparlanma aklima sayfa-simulasyon sayfa-ogrendiklerim sayfa-tarifler sayfa-tarif sayfa-parca tema ayarlar}"
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c 'import json,sys; r=[x for x in json.load(sys.stdin)["runtimes"] if x["isAvailable"] and x["platform"]=="iOS"]; print(r[-1]["identifier"])')
pick() { xcrun simctl list devicetypes -j | python3 -c 'import json,sys; n=[x for x in json.load(sys.stdin)["devicetypes"] if x["name"].startswith(sys.argv[1])]; print(n[-1]["identifier"])' "$1"; }
one() {  # name, device type
  local dev; dev=$(xcrun simctl create "$1" "$2" "$RUNTIME")
  xcrun simctl boot "$dev"; xcrun simctl bootstatus "$dev" -b >/dev/null
  xcrun simctl install "$dev" "$APP"
  xcrun simctl status_bar "$dev" override --time 10:30 --batteryState charged --batteryLevel 100
  for mode in light dark; do
    xcrun simctl ui "$dev" appearance "$mode"
    mkdir -p "$OUT/$1-$mode"
    for s in $SCREENS; do
      local log="$LOGS/$1-$mode-$s.log"
      SIMCTL_CHILD_AYUMI_FRESH=1 SIMCTL_CHILD_AYUMI_LOG="$log" SIMCTL_CHILD_AYUMI_SHOT="$s" xcrun simctl launch --terminate-running-process "$dev" "$ID" >/dev/null

      sleep 6
      xcrun simctl io "$dev" screenshot --type=jpeg "$OUT/$1-$mode/$s.jpg" >/dev/null 2>&1


      case "$s" in tus-*|yasam-*)
        if grep -a ' yol ' "$log" | grep -a '→' | tail -1 | grep -qa '→[1-9]'; then echo "SAYFA-ACIK $1-$mode/$s"
        else echo "SAYFA-YOK $1-$mode/$s: $(tr '\n' '|' < "$log")"; sleep 4; echo "SAYFA-YOK-SONRA $1-$mode/$s: $(tr '\n' '|' < "$log")"; fi;;
      esac
    done
  done

  if [ -z "${ONLY:-}" ]; then
    xcrun simctl ui "$dev" appearance light
    xcrun simctl ui "$dev" content_size accessibility-large
    mkdir -p "$OUT/$1-buyuk"
    for s in bugun tus yasam yasam-kartlar yasam-beslenme koc-plan ilerleme; do
      SIMCTL_CHILD_AYUMI_FRESH=1 SIMCTL_CHILD_AYUMI_SHOT="$s" xcrun simctl launch --terminate-running-process "$dev" "$ID" >/dev/null
      sleep 6; xcrun simctl io "$dev" screenshot --type=jpeg "$OUT/$1-buyuk/$s.jpg" >/dev/null 2>&1
    done
    xcrun simctl ui "$dev" content_size large
  fi
  xcrun simctl shutdown "$dev"
}
one iphone "$(pick 'iPhone 16 Pro')" &
one ipad "$(pick 'iPad Pro 11')" &
wait

sleep 5
REPORTS=$(ls "$HOME"/Library/Logs/DiagnosticReports/Myapp-*.ips 2>/dev/null || true)
echo "CRASH-REPORTS $(echo "$REPORTS" | grep -c . || true)"
for r in $(echo "$REPORTS" | head -3); do
  python3 - "$r" <<'PY'
import json,sys
t=open(sys.argv[1]).read().split("\n",1); b=json.loads(t[1])
print("REPORT", b.get("exception",{}), b.get("asi",{}))
f=[x for x in b["threads"] if x.get("triggered")]
for x in (f[0]["frames"][:18] if f else []): print("  ", x.get("symbol","?")[:160])
PY
done
xcrun swift "$(dirname "$0")/read.swift" "$OUT"
