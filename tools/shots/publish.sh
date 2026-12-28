#!/usr/bin/env bash




set -euo pipefail
IN="$1"; BRANCH="$2"
case "$BRANCH" in ekranlar/*) ;; *) echo "only ekranlar/*"; exit 1;; esac
OUT=$(mktemp -d); SHA=$(git rev-parse HEAD); URL=$(git remote get-url origin)
AUTH=$(git config --get-all http.https://github.com/.extraheader | tail -1)
for d in iphone-light iphone-dark ipad-light ipad-dark iphone-buyuk ipad-buyuk ipad-yatay iphone-uzun; do
  [ -d "$IN/$d" ] || continue
  mkdir -p "$OUT/$d"
  for f in "$IN/$d"/*.jpg; do sips -Z 1400 -s format jpeg -s formatOptions 80 "$f" --out "$OUT/$d/$(basename "$f")" >/dev/null; done
done
{
  echo "# Ayumi 26 ekranları"; echo
  echo "Kod: \`$SHA\` · $(date -u +%Y-%m-%dT%H:%MZ) · çalışma ${GITHUB_RUN_ID:-elle}"; echo
  echo "Simülatör, tamamen uydurma kayıtlar. Bu dal birleştirilmez; her çalışmada yenilenir."; echo
  for f in "$OUT"/iphone-light/*.jpg; do
    [ -f "$f" ] || continue
    n=$(basename "$f" .jpg); echo "## $n"; echo
    echo "| iPhone açık | iPhone koyu | iPad açık | iPad koyu |"; echo "|---|---|---|---|"
    echo "| ![](iphone-light/$n.jpg) | ![](iphone-dark/$n.jpg) | ![](ipad-light/$n.jpg) | ![](ipad-dark/$n.jpg) |"; echo
  done
  for d in iphone-uzun iphone-buyuk ipad-buyuk ipad-yatay; do
    [ -d "$OUT/$d" ] || continue
    case $d in *-buyuk) echo "# Büyük yazı (${d%-buyuk})";; iphone-uzun) echo "# iPhone, baştan sona";; *) echo "# iPad yatay";; esac; echo
    for f in "$OUT/$d"/*.jpg; do n=$(basename "$f" .jpg); echo "**$n**"; echo; echo "<img src=\"$d/$n.jpg\" width=\"$([ $d = ipad-yatay ] && echo 700 || echo 380)\">"; echo; done
  done
} > "$OUT/README.md"
echo "PICTURES $(find "$OUT" -name '*.jpg' | wc -l | tr -d ' ')"
cd "$OUT"
git init -q -b "$BRANCH"
git add -A
git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" commit -qm "Ekranlar: $SHA"
git -c http.https://github.com/.extraheader="$AUTH" push -q --force "$URL" "$BRANCH"
