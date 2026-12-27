#!/usr/bin/env bash














set -euo pipefail

BUNDLE_ID="${MYAPP_BUNDLE_ID:-local.myapp.pilot}"
VERSION="${MYAPP_VERSION:-0.1}"
BUILD="${MYAPP_BUILD:-1}"
[[ "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo "bad MYAPP_BUNDLE_ID: $BUNDLE_ID" >&2; exit 2; }
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "bad MYAPP_VERSION: $VERSION" >&2; exit 2; }
[[ "$BUILD" =~ ^[1-9][0-9]{0,8}$ ]] || { echo "bad MYAPP_BUILD: $BUILD" >&2; exit 2; }

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/tools/playground"
OUT="${1:-$ROOT/build/Myapp-$(date +%Y%m%d-%H%M%S).swiftpm}"

MARKER=".myapp-generated"

case "$OUT" in
  *.swiftpm) ;;
  *) echo "output must end with .swiftpm" >&2; exit 2 ;;
esac
if [ -e "$OUT" ] || [ -L "$OUT" ]; then
  echo "refusing: $OUT already exists; choose a new output path" >&2; exit 2
fi

MODULES='SharedKernel|StudyDomain|SyncContracts|CoachDomain|LifeDomain|MemoryAI'



PARENT="$(dirname "$OUT")"
mkdir -p "$PARENT"



LOCK="$PARENT/.make-playground.$(basename "$OUT").lock"
if ! mkdir "$LOCK" 2>/dev/null; then
  echo "refusing: another run is building $OUT (or a stale $LOCK is left; remove it if none runs)" >&2; exit 2
fi
TMP="$(mktemp -d "$PARENT/.make-playground.XXXXXX")" || { rmdir "$LOCK"; exit 1; }
trap 'rm -rf "$TMP"; rmdir "$LOCK"' EXIT
NEW="$TMP/new.swiftpm"
mkdir -p "$NEW/Core" "$NEW/App"
touch "$NEW/$MARKER"
REAL_OUT="$OUT"
OUT="$NEW"

for dir in "$ROOT"/MyappCore/Sources/*/; do
  target="$(basename "$dir")"
  for file in "$dir"*.swift; do
    [ -e "$file" ] || continue

    [ "$(basename "$file")" = "ModuleScaffold.swift" ] && continue
    sed -E "/^import ($MODULES)\$/d" "$file" > "$OUT/Core/${target}_$(basename "$file")"
  done
done

if [ -d "$ROOT/App" ]; then
  while IFS= read -r file; do
    rel="${file#"$ROOT/App/"}"
    sed -E "/^import ($MODULES)\$/d" "$file" > "$OUT/App/${rel//\//_}"
  done < <(find "$ROOT/App" -name '*.swift' -type f | sort)
fi



COMMIT="$(git -C "$ROOT" rev-parse --short=7 HEAD 2>/dev/null || echo bilinmiyor)"
if [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; then COMMIT="$COMMIT+yerel-degisiklik"; fi
if [ -f "$OUT/App/Coach_BuildStamp.swift" ]; then
  printf '%s\n' "/// Written by make-playground.sh." "enum BuildStamp {" "    static let commit = \"$COMMIT\"" "}" > "$OUT/App/Coach_BuildStamp.swift"
fi

if ! grep -rqs '^@main' "$OUT/App"; then
  cp "$HERE/TemporaryShell.swift.template" "$OUT/App/TemporaryShell.swift"
fi

sed -e "s/bundleIdentifier: \"local.myapp.pilot\"/bundleIdentifier: \"$BUNDLE_ID\"/" \
    -e "s/displayVersion: \"0.1\"/displayVersion: \"$VERSION\"/" \
    -e "s/bundleVersion: \"1\"/bundleVersion: \"$BUILD\"/" \
    "$HERE/Package.swift.template" > "$OUT/Package.swift"

if [ -e "$REAL_OUT" ] || [ -L "$REAL_OUT" ]; then
  echo "refusing: $REAL_OUT appeared while building" >&2; exit 2
fi
mv "$NEW" "$REAL_OUT"
OUT="$REAL_OUT"

echo "Built $OUT"
echo "  core files: $(find "$OUT/Core" -name '*.swift' | wc -l | tr -d ' ')"
echo "  app files:  $(find "$OUT/App" -name '*.swift' | wc -l | tr -d ' ')"
