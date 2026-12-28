#!/bin/bash
# greeter-power: power handling while nobody is logged in.
#
# The lid monitor, idle timer and power menu are all user services, so at the
# login screen (or while greetd is still waiting for a display) none of them
# run. Without this, closing the lid there leaves the machine awake in a bag.
#
#   lid closed          real suspend; where that is unsupported, power off
#                       after 5 minutes (nobody is logged in, nothing to lose)
#   idle 5 minutes      real suspend, on battery only
#
# Does nothing while any user session exists (ssh counts), and ignores a closed
# lid while an external display is connected. The power button wakes the machine;
# greetd/sway-config turns the display off after 10 minutes.
#
# Runs as root from greeter-power.service.

POLL=2               # seconds between checks at the login screen
CLOSE_DELAY=4        # lid seen closing: suspend after this long
CLOSED_DELAY=60      # already closed at boot or after a wake: be less hasty
POWEROFF_DELAY=300   # lid closed, real suspend not supported
IDLE_DELAY=60        # on battery and idle; comes on top of the 240 s in sway-config
IDLE_AGAIN=300       # woken, but still nobody touched anything
LID_GPIO=27

SESSIONS=${SESSIONS:-/run/systemd/sessions}
DRM=${DRM:-/sys/class/drm}
STATS=${STATS:-/sys/power/suspend_stats/success}
GREETER_RUN=${GREETER_RUN:-/run/user/$(id -u _greetd 2>/dev/null)}

user_present() {
    local f key value class state
    for f in "$SESSIONS"/*; do
        case "$f" in *.ref) continue ;; esac
        [ -f "$f" ] || continue
        class="" state="" remote=""
        while IFS='=' read -r key value; do
            case "$key" in CLASS) class=$value ;; STATE) state=$value ;; REMOTE) remote=$value ;; esac
        done < "$f"
        # closing = logged out with processes left behind. After a desktop session that
        # is debris; over ssh it is usually a tmux or nohup job somebody wants.
        [[ "$class" == user* && ( "$state" != closing || "$remote" == 1 ) ]] && return 0
    done
    return 1
}

# pinctrl reads the pad directly, so this never competes with argon-lid-monitor
# for the GPIO line. The sensor needs the pull-up, and nothing has set it yet if
# no user has logged in since boot. Low = closed.
lid_closed() {
    pinctrl set "$LID_GPIO" ip pu 2>/dev/null
    pinctrl get "$LID_GPIO" 2>/dev/null | grep -q '| lo'
}

# The lid cuts the internal panel's signal, so with it closed whatever is still
# connected is an external display.
display_connected() { grep -qx connected "$DRM"/card*-*/status 2>/dev/null; }

# Fuel gauge current register: bit 7 set = discharging. 0xff is also what a
# failed read gives, so it counts as unknown, and unknown as "on the charger".
on_battery() {
    local v
    v=$(i2cget -y 1 0x64 0x0e 2>/dev/null) || return 1
    [ "$v" != "0xff" ] && (( v & 0x80 ))
}

wake_display() {
    local sock
    for sock in "$GREETER_RUN"/sway-ipc.*.sock; do
        [ -S "$sock" ] && timeout 3 swaymsg -q -s "$sock" "output * power on" 2>/dev/null
    done
    return 0
}

go_to_sleep() {
    local before
    user_present && return
    echo "greeter-power: $1, suspending"
    before=$(cat "$STATS")
    real-suspend --no-lock
    # Returns before the machine is down; carry on once it has woken.
    for _ in {1..30}; do
        sleep 1
        if [ "$(cat "$STATS")" != "$before" ]; then
            echo "greeter-power: woke up"
            wake_display
            return
        fi
    done
    echo "greeter-power: suspend did not happen, will retry" >&2
}

closed=0 idle=0 seen_open=0

while true; do
    if user_present; then
        closed=0 idle=0 seen_open=1
        sleep 10
        continue
    fi
    sleep "$POLL"

    if ! lid_closed; then
        closed=0 seen_open=1
    elif display_connected; then
        closed=0
    else
        closed=$((closed + POLL))
        if real-suspend --check; then
            (( seen_open )) && limit=$CLOSE_DELAY || limit=$CLOSED_DELAY
            if (( closed >= limit )); then
                go_to_sleep "lid closed at the login screen"
                closed=0 seen_open=0 idle=$((IDLE_DELAY - IDLE_AGAIN))
                continue
            fi
        elif (( closed >= POWEROFF_DELAY )) && ! user_present; then
            echo "greeter-power: lid closed at the login screen, powering off"
            systemctl poweroff --check-inhibitors=yes
            closed=0
        fi
    fi

    # Written by swayidle in greetd/sway-config, removed again on activity.
    if [ -e "$GREETER_RUN/greeter-idle" ] && on_battery; then
        idle=$((idle + POLL))
        if (( idle >= IDLE_DELAY )) && real-suspend --check; then
            go_to_sleep "idle on battery at the login screen"
            closed=0 seen_open=0 idle=$((IDLE_DELAY - IDLE_AGAIN))
        fi
    else
        idle=0
    fi
done
