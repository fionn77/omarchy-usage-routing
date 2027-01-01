#!/bin/bash
# Drags and undoes limits in the real panel, each in a hidden display with made-up accounts:
#
#   tests/limits.sh     prints a line per check, and where the pictures are. About a minute.
set -u
here=$(dirname "$(readlink -f "$0")") out=$(mktemp -d /tmp/usage-limits-XXXX)
demos=(); trap 'kill "${demos[@]}" 2>/dev/null' EXIT

# scene NAME PORT THEME SIZE MODE step...   (TEST_DRAG and TEST_OPEN from the environment)
scene() {
  local name=$1 port=$2 theme=$3 size=$4 mode=$5; shift 5
  "$here/run.sh" "limits-$name" "$theme" "http://127.0.0.1:$port" "$size" "$@" >"$out/$name.log" 2>&1
  for picture in "/tmp/usage-test-limits-$name"/*.png; do cp "$picture" "$out/$name-$(basename "$picture")"; done
}
demo() { python3 -I "$here/demo.py" "$1" ${2:-} >"$out/$3.saved" 2>&1 & demos+=($!); }
saved() { grep -oE "^limit saved .*'percent': [^}]*" "$out/$1.saved" | grep -oE '[^ ]+$' | tr '\n' ' '; }
check() { [[ "$2" == "$3" ]] && echo "ok    $1: $2" || echo "WRONG $1: '$2', not '$3'"; }

work='claude-work|five_hour'
demo 8431 '' undo; demo 8432 '' escape; demo 8433 '' single; demo 8434 '' held; demo 8435 '' light; demo 8436 refuse refused
export TEST_OPEN=claude
TEST_DRAG="$work:20:60" scene undo 8431 tokyo-night 900x1000 '' wait wait shot ctrl=z wait shot &
# Down goes: Claude, home's session, work's session.
scene escape 8432 tokyo-night 900x1000 '' Down,Down,Down Return Right,Right,Right shot Escape shot Return,Right,Right,Return wait shot &
TEST_DRAG='codex-plus|weekly:0:90' scene single 8433 tokyo-night 900x1000 '' wait wait shot &
wait $(jobs -p | grep -vxF "$(printf '%s\n' "${demos[@]}")")
TEST_DRAG='claude-home|weekly:0:30:hold' scene held 8434 tokyo-night 900x1000 '' wait wait shot &
TEST_OPEN=claude,codex scene light 8435 catppuccin-latte 420x700 '' shot &
TEST_DRAG="$work:20:60" scene refused 8436 tokyo-night 900x1000 '' wait wait shot &
wait $(jobs -p | grep -vxF "$(printf '%s\n' "${demos[@]}")")

check "drag to 60, Ctrl+Z back to 20" "$(saved undo)" "60 20 "
check "Escape saves nothing, then Return saves 22" "$(saved escape)" "22 "
check "a single account's limit, above what is left" "$(saved single)" "90 "
check "nothing is saved while it is held" "$(saved held)" ""
check "a refused limit" "$(grep -c refused "$out/refused.saved")" "1"
check "warnings from the panel" "$(cat /tmp/usage-test-limits-*/shell.log | grep -E 'WARN|ERROR' | grep -cE 'Panel.qml|usage-routing|Shortcut')" "0"
ls "$out"/*.png
