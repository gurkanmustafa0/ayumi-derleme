#!/usr/bin/env bash
# Mac tarafı: daldaki komutları sürücüye, sonuçları dala taşır. Komutlar
# yalnız dosya olarak kopyalanır, hiçbir zaman kabukta çalıştırılmaz.
# kopru.sh <cihaz> <oturum> <çalışma klasörü> <sürücü pid>
set -uo pipefail
DEV="$1"; RUN="$2"; DIR="$3"; PID="$4"; BRANCH="$GITHUB_REF_NAME"
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
c=1; r=0
send() {
  local out="surus/$RUN/$DEV"
  for _ in 1 2 3 4 5 6 7 8; do
    git fetch -q origin "$BRANCH" && git reset -q --hard FETCH_HEAD
    mkdir -p "$out"; cp "$DIR/sonuc-$r.txt" "$DIR/sonuc-$r.jpg" "$out/"
    git add "$out" && git commit -qm "Sonuç $DEV $r"
    git push -q origin "HEAD:$BRANCH" && return 0
    sleep $((RANDOM % 3 + 1))
  done
  echo "gönderilemedi $r"
}
while :; do
  alive=1; kill -0 "$PID" 2>/dev/null || alive=0
  if [ -f "$DIR/sonuc-$r.txt" ]; then send; echo "$(date -u +%T) sonuç $r"; r=$((r+1)); fi
  [ "$alive" = 1 ] || { [ -f "$DIR/sonuc-$r.txt" ] || break; }
  git fetch -q origin "$BRANCH" || true
  f="surus/$RUN/$DEV/komut-$c.json"
  if git cat-file -e "FETCH_HEAD:$f" 2>/dev/null; then
    git show "FETCH_HEAD:$f" > "$DIR/gelen" && mv "$DIR/gelen" "$DIR/komut-$c.json"; c=$((c+1))
  fi
  sleep 2
done
