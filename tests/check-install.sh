#!/bin/bash
# check-install.sh: is this install complete and working?
#
# Read-only. It changes nothing, never locks, sleeps or restarts anything, and
# can be run as often as you like. Run it as your normal user, best from a
# terminal inside the sway session, from a clone of the branch you installed:
#
#   git clone -b v.1.0_RC1 https://github.com/jasonwitty/sway-argon-one-up.git
#   sway-argon-one-up/tests/check-install.sh
#
# Options: --failures   print only warnings and failures
#
# Exit status: 0 = no failures, 1 = at least one failure. What a script cannot
# judge (does it look right, does it wake up) is in tests/README.md.

ONLY_BAD=n
[ "${1:-}" = "--failures" ] && ONLY_BAD=y
REPO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
LBIN="$HOME/.local/bin"
CFG="$HOME/.config"

if [ "$(id -u)" -eq 0 ]; then echo "Run this as your normal user, not root." >&2; exit 2; fi

pass=0 fail=0 warned=0 skipped=0
problems=()
section() { [ "$ONLY_BAD" = y ] || printf '\n\033[1m%s\033[0m\n' "$*"; }
ok()   { pass=$((pass+1)); [ "$ONLY_BAD" = y ] || printf '  \033[32mok\033[0m    %s\n' "$*"; }
skip() { skipped=$((skipped+1)); [ "$ONLY_BAD" = y ] || printf '  \033[2mskip  %s\033[0m\n' "$*"; }
warn() { warned=$((warned+1)); problems+=("warn  $*"); printf '  \033[33mwarn\033[0m  %s\n' "$*"; }
bad()  { fail=$((fail+1)); problems+=("FAIL  $*"); printf '  \033[31mFAIL\033[0m  %s\n' "$*"; }
# check "what" command...   passes when the command does
check() { local what=$1; shift; if "$@" >/dev/null 2>&1; then ok "$what"; else bad "$what"; fi; }
running() { pgrep -u "$(id -u)" -x "$1" >/dev/null; }
installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }
# Same file as in the repo?
same() { # what repo-file installed-file
    if [ ! -e "$3" ]; then bad "$1: $3 is missing"
    elif cmp -s "$REPO/$2" "$3"; then ok "$1"
    else bad "$1: $3 differs from the repository"; fi
}

# --- where are we ----------------------------------------------------------
section "Machine"
model=$(tr -d '\0' < /proc/device-tree/model 2>/dev/null)
case "$model" in *"Compute Module 5"*) ok "$model" ;; *) warn "not a Compute Module 5: ${model:-unknown}" ;; esac
if grep -q 'VERSION_CODENAME=trixie' /etc/os-release; then ok "Debian Trixie"; else bad "not Debian Trixie"; fi
root=$(findmnt -no SOURCE /)
free_gb=$(( $(df --output=avail / | tail -1) / 1048576 ))
if [ "$free_gb" -ge 5 ]; then ok "root on $root, $free_gb GB free"; else warn "only $free_gb GB free on $root (filesystem not expanded?)"; fi
throttled=$(vcgencmd get_throttled 2>/dev/null | cut -d= -f2)
if [ "$throttled" = "0x0" ]; then ok "no undervoltage or throttling"; else warn "get_throttled = ${throttled:-unknown}"; fi
newest=$(find /lib/modules -maxdepth 1 -name '*-rpi-2712' -printf '%f\n' | sort -V | tail -n1)
if [ "$(uname -r)" = "$newest" ]; then ok "running the newest installed kernel, $newest"
else warn "running $(uname -r), but $newest is installed (reboot needed?)"; fi

section "Boot settings"
if [[ "$root" == /dev/nvme* ]]; then
    for opt in nvme_core.default_ps_max_latency_us=0 pcie_aspm=off pcie_port_pm=off; do
        if grep -qw -- "$opt" /proc/cmdline; then ok "$opt"
        elif grep -qw -- "$opt" /boot/firmware/cmdline.txt; then warn "$opt is set but not active yet: reboot"
        else bad "$opt is not in cmdline.txt"; fi
    done
else skip "NVMe options (not booted from NVMe)"; fi
check "external Wi-Fi antenna (dtparam=ant2)" grep -qE '^[[:space:]]*dtparam=ant2' /boot/firmware/config.txt
for n in 1 14; do if [ -c /dev/i2c-$n ]; then ok "/dev/i2c-$n"; else bad "/dev/i2c-$n is missing (I2C enabled in raspi-config?)"; fi; done

# --- packages and programs -------------------------------------------------
section "Packages"
pkgs=$(sed -n '/^info "Installing core packages/,/^$/p' "$REPO/install.sh" | tr -d '\134' | tr ' ' '\n' | grep -E '^[a-z0-9][a-z0-9.+-]+$' | grep -vxE 'sudo|apt|install|info|core|packages')
missing=()
for p in $pkgs libwebkit2gtk-4.1-0 qt6-wayland qrencode; do installed "$p" || missing+=("$p"); done
if [ ${#missing[@]} -eq 0 ]; then ok "all $(wc -w <<< "$pkgs") core packages"; else bad "missing packages: ${missing[*]}"; fi
for c in starship atuin pfetch socktop; do
    if command -v $c >/dev/null || [ -x "$HOME/.cargo/bin/$c" ] || [ -x "$HOME/.atuin/bin/$c" ]; then ok "$c"; else bad "$c not found"; fi
done
for b in brave-origin brave-browser chromium webapp-manager flatpak; do if installed $b; then ok "optional: $b"; else skip "optional: $b not installed"; fi; done
if command -v claude >/dev/null || [ -x "$LBIN/claude" ]; then ok "optional: Claude Code"; else skip "optional: Claude Code not installed"; fi

section "Our programs"
for b in argon-battery-rs argon-lid-monitor argon-fan power-button-guard; do
    if [ ! -x /usr/local/bin/$b ]; then bad "/usr/local/bin/$b is missing"
    elif ldd /usr/local/bin/$b 2>/dev/null | grep -q 'not found'; then bad "$b has missing libraries"
    else ok "$b"; fi
done
if [ ! -x /usr/local/bin/system-dashboard ]; then bad "system-dashboard is missing"
elif ldd /usr/local/bin/system-dashboard | grep -q 'not found'; then bad "system-dashboard has missing libraries"
elif ! grep -qa set_sleep_minutes /usr/local/bin/system-dashboard; then bad "system-dashboard is an old build without the sleep control"
else ok "system-dashboard, with the sleep control"; fi
check "quickshell starts" timeout 20 /usr/local/bin/quickshell --version
check "touchpad-mode" test -x /usr/local/bin/touchpad-mode

section "Scripts and configs match this clone ($(git -C "$REPO" log -1 --format='%h' 2>/dev/null || echo '?'))"
diffs=()
for f in "$REPO"/bin/*; do cmp -s "$f" "$LBIN/${f##*/}" || diffs+=("${f##*/}"); done
if [ ${#diffs[@]} -eq 0 ]; then ok "all $(find "$REPO/bin" -type f | wc -l) scripts in ~/.local/bin"
else bad "scripts missing or different in ~/.local/bin: ${diffs[*]}"; fi
notexec=$(find "$LBIN" -maxdepth 1 -type f ! -perm -u+x -printf '%f ')
if [ -z "$notexec" ]; then ok "scripts are executable"; else bad "not executable: $notexec"; fi
same "login prompt" greetd/greeter-prompt.sh /usr/local/bin/greeter-prompt
same "login screen power handling" greetd/greeter-power.sh /usr/local/bin/greeter-power
same "root's real-suspend" bin/real-suspend /usr/local/bin/real-suspend
same "session wrapper" greetd/sway-session.sh /usr/local/bin/sway-session
same "display wait for greetd" greetd/greetd-wait-display.sh /usr/local/bin/greetd-wait-display
same "login screen config" greetd/sway-config /etc/greetd/sway-config
same "display hook for waking" systemd/system-sleep/redetect-displays /usr/lib/systemd/system-sleep/redetect-displays
same "governor helper" sbin/set-cpu-governor /usr/local/sbin/set-cpu-governor
# Brave (kept on upgrade) and touchpad-mode both edit the sway config on purpose.
norm() { sed -e 's/brave-browser/brave-origin/' -e 's/^\( *dwtp\{0,1\}\) .*/\1/' "$1"; }
if cmp -s <(norm "$REPO/sway/config") <(norm "$CFG/sway/config" 2>/dev/null); then ok "sway config"
else warn "sway config differs from the repository (fine if you edited it)"; fi

# --- services --------------------------------------------------------------
section "System services"
for u in greetd greeter-power argon-fan seatd NetworkManager bluetooth; do
    if ! systemctl is-active -q $u; then bad "$u is not running"
    elif ! systemctl is-enabled -q $u 2>/dev/null; then bad "$u is running but not enabled at boot"
    else ok "$u"; fi
done
if [ "$(systemctl is-enabled power-profiles-daemon 2>/dev/null)" = enabled ]; then bad "power-profiles-daemon is enabled (it fights the governor switching)"; else ok "power-profiles-daemon is off"; fi
if systemctl is-active -q argononeupd; then bad "Argon's Python daemon is still running"; else ok "Argon's Python daemon is off"; fi
if systemctl is-active -q trackpad-guard || [ -e /etc/systemd/system/trackpad-guard.service ]; then bad "the retired trackpad-guard is still installed"; else ok "the retired trackpad-guard is gone"; fi
if [ "$(systemctl get-default)" = graphical.target ]; then ok "boots to the login screen"; else bad "default target is $(systemctl get-default)"; fi
failed=$(systemctl --failed --plain --no-legend | awk '{print $1}' | grep -v '^resize2fs_once' | tr '\n' ' ')
if [ -z "$failed" ]; then ok "no failed system services"; else bad "failed: $failed"; fi
logind=$(systemd-analyze cat-config systemd/logind.conf 2>/dev/null)
for s in HandleLidSwitch=ignore HandlePowerKey=ignore; do if grep -qx "$s" <<< "$logind"; then ok "logind $s"; else bad "logind does not have $s"; fi; done

section "Your services"
for u in argon-lid-monitor power-button-guard bt-a2dp-guard pipewire wireplumber; do
    if systemctl --user is-active -q $u; then ok "$u"; else bad "$u is not running"; fi
done
failed=$(systemctl --user --failed --plain --no-legend | awk '{print $1}' | tr '\n' ' ')
if [ -z "$failed" ]; then ok "no failed user services"; else bad "failed: $failed"; fi

section "Permissions"
for g in video audio input render i2c pipewire gpio; do
    if id -nG | grep -qw $g; then ok "group $g"
    elif id -nG "$USER" | grep -qw $g; then warn "group $g is assigned but not active: log out and back in"
    else bad "not in group $g"; fi
done
# -l asks whether the command would be allowed without a password; it runs nothing.
nopass=()
for c in "/usr/sbin/rfkill block wifi" "/usr/sbin/rfkill unblock wifi" "/usr/sbin/rfkill block bluetooth" "/usr/sbin/rfkill unblock bluetooth" \
         "/usr/local/sbin/set-cpu-governor ondemand" "/usr/bin/tee /sys/bus/usb/drivers/usb/unbind" "/usr/bin/tee /sys/bus/usb/drivers/usb/bind" "/usr/bin/tee /etc/argon-fan/config.json"; do
    # shellcheck disable=SC2086 # split into command and arguments on purpose
    sudo -n -l $c >/dev/null 2>&1 || nopass+=("$c")
done
if [ ${#nopass[@]} -eq 0 ]; then ok "passwordless sudo for the power commands"; else bad "sudo would ask for a password: $(printf '%s; ' "${nopass[@]}")"; fi
if [ "$(stat -c '%U %a' /usr/local/sbin/set-cpu-governor 2>/dev/null)" = "root 755" ]; then ok "governor helper belongs to root"; else bad "/usr/local/sbin/set-cpu-governor is not root-owned 755"; fi
if [ "$(getent passwd "$USER" | cut -d: -f7)" = /usr/bin/fish ]; then ok "fish is your shell"; else warn "your shell is not fish"; fi

# --- hardware --------------------------------------------------------------
section "Hardware"
battery=$(timeout 10 argon-battery-rs 2>/dev/null)
if pct=$(jq -er '.text' <<< "$battery" 2>/dev/null | grep -oE '[0-9]+%'); then ok "battery: $pct, $(jq -r .class <<< "$battery")"; else bad "battery cannot be read: ${battery:-no output}"; fi
fan=/dev/shm/argon-fan.json
if [ -f $fan ] && [ $(( $(date +%s) - $(stat -c %Y $fan) )) -lt 60 ]; then ok "fan: $(jq -rc '"\(.active_mode), \(.temp_c) C, PWM \(.pwm)"' $fan)"; else bad "argon-fan is not updating $fan"; fi
if timeout 30 ddcutil --bus 14 getvcp 10 -t 2>/dev/null | grep -q '^VCP 10'; then ok "display brightness control (DDC)"; else bad "the display does not answer on I2C bus 14"; fi
if pinctrl get 27 2>/dev/null | grep -q '| hi'; then ok "lid sensor says open"; else bad "lid sensor does not say open"; fi
check "power button found" grep -q 'Name="pwr_button"' /proc/bus/input/devices
check "touchpad found" grep -q 'AMIRA.*Touchpad' /proc/bus/input/devices
if journalctl -b -k -g 'controller is down|I/O error|EXT4-fs error' -q --no-pager 2>/dev/null | grep -q .; then bad "storage errors in the kernel log: journalctl -b -k -g 'controller is down|I/O error|EXT4-fs error'"; else ok "no storage errors since boot"; fi
if nmcli -t -f STATE general 2>/dev/null | grep -q '^connected'; then ok "network connected"; else warn "network not connected"; fi
if nmcli -t -f TYPE device | grep -qx wifi; then ok "Wi-Fi adapter"; else bad "no Wi-Fi adapter"; fi
if timeout 5 bluetoothctl show 2>/dev/null | grep -q Controller; then ok "Bluetooth adapter"; else bad "no Bluetooth adapter"; fi

section "Fonts"
for g in "f0079 battery icon" "f05da brain icon" "f04b2 sleep icon"; do
    if fc-list ":charset=${g%% *}" | grep -q .; then ok "${g#* }"; else bad "no font has the ${g#* }"; fi
done
check "emoji font" bash -c 'fc-list | grep -qi NotoColorEmoji'

section "Theme"
theme=$(cat "$CFG/sway-themes/current" 2>/dev/null)
if [ -n "$theme" ] && [ -f "$CFG/sway-themes/$theme" ]; then ok "current theme: $theme"; else bad "current theme '$theme' does not exist"; fi
raw=$(grep -rlE '@@[A-Z0-9_]+@@' "$CFG"/{waybar,mako,wofi,wob,swaylock,foot,system-dashboard,quickshell} 2>/dev/null | tr '\n' ' ')
if [ -z "$raw" ]; then ok "no unfilled template values"; else bad "unfilled template values in: $raw"; fi
check "dashboard colors" test -s "$CFG/system-dashboard/dashboard.css"

# --- the running desktop ---------------------------------------------------
section "Desktop session"
if ! running sway; then
    skip "sway is not running: log in on the laptop and run this again for the desktop checks"
else
    [ -n "${SWAYSOCK:-}" ] || SWAYSOCK=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'sway-ipc.*.sock' 2>/dev/null | head -n1)
    export SWAYSOCK
    for p in waybar mako wob swaybg quickshell bt-agent; do if running $p; then ok "$p"; else bad "$p is not running"; fi; done
    if pgrep -f polkit-ukui-authentication-agent >/dev/null; then ok "password prompt agent (polkit)"; else bad "polkit agent is not running"; fi
    out=$(swaymsg -t get_outputs -r 2>/dev/null | jq -r '[.[] | select(.active)][0] | "\(.name) \(.current_mode.width)x\(.current_mode.height), scale \(.scale*100|round/100)"')
    if [ -n "$out" ] && [[ "$out" != null* ]]; then ok "display: $out"; else bad "sway has no active display"; fi
    if swaymsg -t get_inputs -r | jq -e 'any(.[]; .type=="touchpad" and .libinput.dwt=="enabled")' >/dev/null; then ok "trackpad guard is on"; else warn "trackpad guard is off (or needs a re-login)"; fi
    if wpctl get-volume @DEFAULT_AUDIO_SINK@ >/dev/null 2>&1; then ok "sound output: $(wpctl inspect @DEFAULT_AUDIO_SINK@ | sed -n 's/.*node.description = "\(.*\)"/\1/p')"; else bad "no sound output"; fi
    if ps -eLo comm=,cls= | grep -qE '^(pipewire|data-loop\.0) +(RR|FF)'; then ok "PipeWire has realtime priority"; else warn "PipeWire has no realtime priority (sound may crackle; log out and back in)"; fi
fi

section "Sleep"
status=$("$LBIN/real-suspend" --status 2>/dev/null)
[ "$ONLY_BAD" = y ] || sed 's/^/        /' <<< "$status"
minutes=$("$LBIN/idle-sleep" get 2>/dev/null)
mode=$(cat /tmp/.idle-toggle-mode 2>/dev/null)
armed=n; pgrep -af '^swayidle' | grep -q 'idle-sleep arm' && armed=y
if ! running sway; then skip "idle sleep (no desktop session)"
elif [ "$mode" = off ]; then
    if running swayidle; then bad "auto-lock is disabled but swayidle is running"; else ok "auto-lock is disabled, so no idle sleep"; fi
elif [ "$mode" = claude ] && ! running swayidle; then ok "auto-lock paused while Claude works"
elif ! running swayidle; then bad "auto-lock is on but swayidle is not running"
elif "$LBIN/real-suspend" --check; then
    if [ "$minutes" = 0 ] && [ $armed = n ]; then ok "idle sleep: never"
    elif [ "$minutes" != 0 ] && [ $armed = y ]; then ok "idle sleep on battery after $minutes min"
    else bad "idle sleep setting ($minutes min) does not match the running swayidle"; fi
elif [ $armed = n ]; then ok "auto-lock on; no idle sleep without real sleep support"
else bad "idle sleep is armed although real sleep is not supported"; fi
if [ -r /sys/power/suspend_stats/fail ]; then
    s=$(cat /sys/power/suspend_stats/success) f=$(cat /sys/power/suspend_stats/fail)
    if [ "$f" -eq 0 ]; then ok "sleeps since boot: $s, failed: 0"; else bad "sleeps since boot: $s, failed: $f"; fi
fi

# --- result ----------------------------------------------------------------
printf '\n\033[1m%d ok, %d failed, %d warnings, %d skipped\033[0m\n' $pass $fail $warned $skipped
if [ ${#problems[@]} -gt 0 ]; then printf '  %s\n' "${problems[@]}"; fi
[ $fail -eq 0 ]
