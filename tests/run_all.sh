#!/usr/bin/env bash
# All bars, one process per group, in parallel. Exit 1 if any bar fails or a group dies.
cd "$(dirname "$0")/.."
G=${GODOT:-godot}
O=$(mktemp -d)
groups="speed turn rest deterministic laps fuzz preload landings flip cut respawn wheelie slam suspension jumps sloppy wide trees seams freeride climb fmx canyon dunes worldfuzz"
printf '%s\n' $groups | xargs -P "$(nproc)" -I{} sh -c "timeout 150 $G --headless --script tests/run_tests.gd -- only={} >$O/{}.log 2>&1; echo \$? >$O/{}.rc"
bad=0
for g in $groups; do
  grep -E '^(PASS|FAIL)|SCRIPT ERROR|Parse Error' "$O/$g.log" || { echo "FAIL $g  geen uitslag"; bad=1; }
  grep -q '^PASS\|^FAIL' "$O/$g.log" && ! grep -q 'SCRIPT ERROR' "$O/$g.log" && [ "$(cat "$O/$g.rc")" = 0 ] || bad=1
done
[ $bad = 0 ] && echo "ALLES GROEN" || echo "ROOD"
exit $bad
