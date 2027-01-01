#!/bin/bash
# Draws the panel in a private headless display, so nothing shows or is typed on the desktop.
#
#   tests/run.sh NAME THEME URL WIDTHxHEIGHT [step...]
#
# Steps: shot (saves /tmp/usage-test-NAME/N.png), type=TEXT, wait (3 seconds), ctrl=KEY, or keys joined by commas (Down,Return).
# TEST_OPEN=claude,codex starts with those providers open.
# TEST_CLICK=1 also clicks a provider twice and the button (see CLICKTEST in the output).
# TEST_DRAG="ACCOUNT|five_hour:FROM:TO" drags that account's limit (see shell.qml and DRAGTEST in the output).
# Needs sway, grim, wtype and an installed Omarchy.
set -u
here=$(dirname "$(readlink -f "$0")")
name=$1 theme=$2 size=$4; export TEST_URL=$3; shift 4
T=/tmp/usage-test-$name  # short: a socket's path may only be about 100 characters
rm -rf "$T"; mkdir -p "$T"/{cfg,bin,run} "$T/home/.local/state/omarchy/current/theme"; chmod 700 "$T/run"
ln -s /usr/share/omarchy/shell/{Commons,Ui,services,plugins} "$T/cfg/"; ln -s "$(dirname "$here")" "$T/cfg/usage"
cp "$here/shell.qml" "$T/cfg/"; cp "/usr/share/omarchy/themes/$theme/colors.toml" "$T/home/.local/state/omarchy/current/theme/"
printf '#!/bin/bash\necho "browser: $*"\n' >"$T/bin/omarchy-launch-browser"; chmod +x "$T/bin/omarchy-launch-browser"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE SWAYSOCK DBUS_SESSION_BUS_ADDRESS
export HOME=$T/home XDG_RUNTIME_DIR=$T/run PATH=$T/bin:$PATH OMARCHY_PATH=/usr/share/omarchy
export XDG_STATE_HOME=$HOME/.local/state XDG_CONFIG_HOME=$HOME/.config XDG_CACHE_HOME=$HOME/.cache
export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman QT_QUICK_BACKEND=software
printf 'output HEADLESS-1 resolution %s\nxwayland disable\n' "$size" >"$T/sway.conf"
sway -c "$T/sway.conf" >"$T/sway.log" 2>&1 & sway=$!
for _ in $(seq 40); do
  WAYLAND_DISPLAY=$(ls "$XDG_RUNTIME_DIR" | grep -E '^wayland-[0-9]+$'); [[ $WAYLAND_DISPLAY ]] && break; sleep .1
done
export WAYLAND_DISPLAY
quickshell -p "$T/cfg" >"$T/shell.log" 2>&1 & shell=$!
sleep 4; quickshell ipc -p "$T/cfg" call io.github.fionn77.usage-routing open; sleep 1
n=0
for step in "$@"; do
  if [[ $step == shot ]]; then grim "$T/$n.png"; n=$((n + 1))
  elif [[ $step == type=* ]]; then wtype -s 300 "${step#type=}"
  elif [[ $step == ctrl=* ]]; then wtype -s 300 -M ctrl -k "${step#ctrl=}" -s 200 -m ctrl  # the keyboard needs the wait to connect
  elif [[ $step == wait ]]; then sleep 3
  else wtype -s 300 $(for key in ${step//,/ }; do echo "-k $key -s 200"; done); fi
  sleep .5
done
[[ ${TEST_CLICK:-} ]] && sleep 3
kill $shell $sway; wait 2>/dev/null
grep -E 'CLICKTEST|DRAGTEST|io.github.fionn77.usage-routing|Panel.qml' "$T/shell.log" | grep -v 'outside of'
ls "$T"/*.png
