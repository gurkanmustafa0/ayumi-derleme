#!/usr/bin/env bash



set -uo pipefail
GEN="$(cd "$(dirname "$0")" && pwd)/make-playground.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got $2, want $3)"; fail=1; fi; }

"$GEN" "$T/a.swiftpm" >/dev/null; check "first build" $? 0
[ -f "$T/a.swiftpm/Package.swift" ]; check "package present" $? 0
before="$(cd "$T/a.swiftpm" && find . -type f | sort | xargs cat | cksum)"
"$GEN" "$T/a.swiftpm" >/dev/null 2>&1; check "own earlier package refused" $? 2
after="$(cd "$T/a.swiftpm" && find . -type f | sort | xargs cat | cksum)"
[ "$before" = "$after" ]; check "own earlier package untouched" $? 0

mkdir -p "$T/user.swiftpm"; echo precious > "$T/user.swiftpm/keep.txt"
"$GEN" "$T/user.swiftpm" >/dev/null 2>&1; check "foreign package refused" $? 2
[ "$(cat "$T/user.swiftpm/keep.txt")" = precious ]; check "foreign package untouched" $? 0

ln -s "$T/a.swiftpm" "$T/link.swiftpm"
"$GEN" "$T/link.swiftpm" >/dev/null 2>&1; check "symbolic link refused" $? 2
ln -s "$T/missing" "$T/dangling.swiftpm"
"$GEN" "$T/dangling.swiftpm" >/dev/null 2>&1; check "dangling link refused" $? 2

"$GEN" "$T/plain" >/dev/null 2>&1; check "non-.swiftpm path refused" $? 2


grep -q 'bundleIdentifier: "local.myapp.pilot"' "$T/a.swiftpm/Package.swift"; check "default identity kept" $? 0
MYAPP_BUNDLE_ID=com.example.koc MYAPP_VERSION=1.0 MYAPP_BUILD=7 "$GEN" "$T/id.swiftpm" >/dev/null; check "identity build" $? 0
grep -q 'bundleIdentifier: "com.example.koc"' "$T/id.swiftpm/Package.swift" \
  && grep -q 'displayVersion: "1.0"' "$T/id.swiftpm/Package.swift" \
  && grep -q 'bundleVersion: "7"' "$T/id.swiftpm/Package.swift"; check "identity written" $? 0
MYAPP_BUNDLE_ID='bad id"' "$GEN" "$T/bad.swiftpm" >/dev/null 2>&1; check "bad bundle id refused" $? 2
[ ! -e "$T/bad.swiftpm" ]; check "nothing left after refusal" $? 0
MYAPP_BUILD=0 "$GEN" "$T/bad2.swiftpm" >/dev/null 2>&1; check "build 0 refused" $? 2


grep -q '\.locationWhenInUse(purposeString: "Eve geldiğinde günün kalan işini hatırlatmak için. Konum yalnız bu cihazda kalır.")' "$T/a.swiftpm/Package.swift"; check "location purpose string" $? 0
grep -q 'locationAlwaysAndWhenInUse' "$T/a.swiftpm/Package.swift"; check "no always-location capability" $? 1


mkdir "$T/.make-playground.c.swiftpm.lock"
"$GEN" "$T/c.swiftpm" >/dev/null 2>&1; check "concurrent run for same output refused" $? 2
[ ! -e "$T/c.swiftpm" ]; check "refused concurrent run writes nothing" $? 0
[ -d "$T/.make-playground.c.swiftpm.lock" ]; check "other run's claim kept" $? 0
rmdir "$T/.make-playground.c.swiftpm.lock"


mkdir -p "$T/bin"; printf '#!/bin/sh\nexit 73\n' > "$T/bin/mv"; chmod +x "$T/bin/mv"
PATH="$T/bin:$PATH" "$GEN" "$T/b.swiftpm" >/dev/null 2>&1; check "failed move reports failure" $? 73
[ ! -e "$T/b.swiftpm" ]; check "failed move leaves no package" $? 0
[ -f "$T/a.swiftpm/Package.swift" ]; check "other packages kept after failure" $? 0
[ -z "$(ls -A "$T" | grep '^\.make-playground')" ]; check "no temporary folders left" $? 0
exit $fail
