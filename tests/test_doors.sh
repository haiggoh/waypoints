#!/bin/sh
# test_doors.sh — every door listed in README "Requirements and floor" must probe WORKS or
# REASON at the base floor (never CRASH, never SILENT). Run: sh tests/test_doors.sh
# The probe classifier (floor-sandbox.sh): WORKS = exit 0 + stdout; REASON = non-zero +
# a stderr line naming the dependency or an install command; SILENT/CRASH fail here.
#
# Doors: the SessionStart hook and the `waypoints` CLI both route through the POSIX sh door
# scripts/waypoints-door (bin/waypoints is the extensionless CLI door). The bundled mod
# hooks/register.tsx is engine-loaded (a native-binary runtime — no shell node, no CLT), so
# its door probe runs the ENGINE at the base floor via `claude plugin test .`; a sh wrapper
# cannot wrap an in-process module (clickable-links 0.1.4 ruling).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
fail=0
STEPS=$(mktemp)
T=$(mktemp -d)
trap 'rm -f "$STEPS"; rm -rf "$T"' EXIT
printf 'true\n' > "$STEPS"

probe() { # <name> <cmd>
  name=$1; cmd=$2
  # stderr is kept: a sandbox refusal must name itself instead of showing as an empty FAIL
  err=$(mktemp)
  out=$(floor-sandbox.sh macos "$STEPS" --probe "$cmd" 2>"$err" | tail -1)
  [ -n "$out" ] || out="no verdict — sandbox said: $(tail -1 "$err")"
  rm -f "$err"
  case $out in
    WORKS*) printf 'ok   %s: %s\n' "$name" "$out" ;;
    REASON*)
      # a REASON verdict must carry the reason text on the verdict line
      case $out in
        *needs*|*install*|*run\ *) printf 'ok   %s: %s\n' "$name" "$out" ;;
        *) printf 'FAIL %s: REASON without reason text: %s\n' "$name" "$out"; fail=1 ;;
      esac ;;
    *) printf 'FAIL %s: %s\n' "$name" "$out"; fail=1 ;;
  esac
}

# the hook door (hooks.json SessionStart): base floor -> ONE reason on stdout, exit 0
# (no DOOR_SESSION pin: each probe run is its own session — a pinned key would leave its
# once-per-session marker in /tmp and every later run would read SILENT)
probe hook-door "printf '%s' '{\"session_id\":\"floor-doors\"}' | sh '$ROOT/scripts/waypoints-door' --hook '$ROOT/hooks/waypoints.py'"
# the CLI door (README + SKILL.md document `waypoints`): base floor, no TTY -> ONE reason on stderr
probe cli-door "sh '$ROOT/bin/waypoints' --help"

# Installed-route door: reached through a SYMLINK with a readlink-less PATH, the chase must
# fall back to `ls -l` (joyia-keyswitch 0.5.2 measured the CRASH here). Through the symlink
# the door must print the same REASON as the direct route, never CRASH.
ln -s "$ROOT/bin/waypoints" "$T/waypoints-link"
probe via-symlink "sh '$T/waypoints-link' --help"

# Broken-install guard: a wrapper copy whose ROOT has no lib/door must print ONE reason
# (REASON, `needs door-kit:` — matches floor-sandbox's classifier regex), never the raw
# source crash (CRASH). Planted negative for the kit guard.
mkdir -p "$T/broken"
cp "$ROOT/bin/waypoints" "$T/broken/waypoints"
probe broken-install "sh '$T/broken/waypoints' --help"

# Bare RELATIVE symlink target: a link in the door's own dir pointing at the real wrapper by
# bare name, invoked by ABSOLUTE path. The chase must join the link's directory; the old
# `*) SELF=$LINK ;;` case dropped it, so ROOT came from the caller's CWD and a valid install
# degraded to the door-kit guard reason. A valid install must print the PYTHON reason.
ln -s waypoints "$ROOT/bin/.t-waypoints-link"
BARE_OUT=$(floor-sandbox.sh macos "$STEPS" --probe "sh '$ROOT/bin/.t-waypoints-link' --help" 2>/dev/null | tail -1)
rm -f "$ROOT/bin/.t-waypoints-link"
case $BARE_OUT in
  REASON*Python*) printf 'ok   bare-rel-link: %s\n' "$BARE_OUT" ;;
  *) printf 'FAIL bare-rel-link: expected the Python reason, got: %s\n' "$BARE_OUT"; fail=1 ;;
esac

# The mod door: engine-loaded (hooks.json `modules`), so the door probe runs the ENGINE at
# the base floor — fresh HOME, curated PATH without python3, stdin closed. `claude` is a
# native binary, so the engine loads register.tsx and passes its suite.
CLAUDE=$(command -v claude 2>/dev/null || true)
if [ -z "$CLAUDE" ]; then
  printf 'FAIL engine-door: claude not on PATH (the suite itself runs `claude plugin test .`)\n'
  fail=1
else
  probe engine-door "cd '$ROOT' && '$CLAUDE' plugin test ."
fi

# Floor-story guard: a mod module must not grow a direct runtime dependency (a node: import
# or child_process) — the engine is the runtime; anything that shells out needs a real door
# added to this test and to the README "Requirements and floor" table.
GUARD=$(grep -R -n -E "from 'node:|require\('node:|child_process" "$ROOT/hooks" 2>/dev/null || true)
if [ -n "$GUARD" ]; then
  printf 'FAIL floor story: a hooks module imports node/child_process directly:\n%s\n' "$GUARD"
  fail=1
else
  printf 'ok   floor-story: no node:/child_process import in hooks/\n'
fi

rm -f "$STEPS"
if [ "$fail" -eq 0 ]; then
  echo "all doors WORKS/REASON at the base floor"
fi
exit "$fail"