#!/bin/sh
# greeter-prompt: run gtkgreet, then end the greeter's sway (greetd/sway-config).
#
# gtkgreet quits when its last output goes away, which is what closing the lid
# does. Ending sway then would make greetd start the whole greeter over; instead
# wait for the panel to come back and show the prompt again. After a login the
# output is still there, so sway exits and greetd starts the session.
#
# -c runs sway-session rather than bare sway so the session gets XDG_CURRENT_DESKTOP
# and its log goes to `journalctl -t sway` (see greetd/sway-session.sh).

# Nobody touching anything: tell greeter-power, which suspends one minute later if
# on battery, and turn the display off after 10 minutes. Exits with sway.
idle_flag="$XDG_RUNTIME_DIR/greeter-idle"
rm -f "$idle_flag"
swayidle -w \
    timeout 240 "touch $idle_flag" resume "rm -f $idle_flag" \
    timeout 600 'swaymsg "output * power off"' resume 'swaymsg "output * power on"' &

have_output() { swaymsg -t get_outputs -r | grep -q '"active": *true'; }

while true; do
    gtkgreet -l -c /usr/local/bin/sway-session -s /etc/greetd/gtkgreet.css
    have_output && break
    echo "greeter-prompt: display went away (lid closed?), waiting for it"
    until have_output; do
        # sway itself is gone: nothing left to wait for.
        swaymsg -t get_version >/dev/null 2>&1 || exit 0
        sleep 1
    done
done
swaymsg exit
