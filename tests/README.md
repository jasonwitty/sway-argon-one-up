# Testing an install

Three parts: a script that checks what a computer can check, a list of things only you can judge, and a Claude Code skill that does the first and walks you through the second.

## 1. The script

Read-only: it changes nothing and never locks, sleeps or restarts anything. Log in on the laptop, open a terminal, and run it from a clone of the branch you installed:

```bash
git clone -b v.1.0_RC1 https://github.com/jasonwitty/sway-argon-one-up.git
cd sway-argon-one-up
tests/check-install.sh
```

It takes about ten seconds and ends with a summary; everything marked `FAIL` needs a look. `--failures` prints only the problems. It compares your installed scripts with this clone, so run `git pull` first if the branch has moved, and expect differences if you edited scripts yourself.

To keep a record: `tests/check-install.sh | tee ~/check-$(date +%F-%H%M).txt`

## 2. With Claude

In the same folder, start `claude` and type:

```
/verify-install
```

It runs the script, looks into anything that failed, and takes you through the list below.

## 3. By hand

Reboot first. "Fallback" means `real-suspend --status` says real sleep is **not** available.

**Login screen**
- [ ] The login screen appears after boot, with the wallpaper
- [ ] A wrong password is refused and you can try again
- [ ] Close the lid for 30 seconds and open it. *Real sleep:* press the power button; the login prompt comes back. *Fallback:* the prompt comes back by itself
- [ ] *Fallback only:* leave the lid closed at the login screen for 6 minutes. The laptop powers off
- [ ] *Real sleep only:* on battery, leave it alone for about 5 minutes. It sleeps, and the power button wakes it
- [ ] Logging in works

**Desktop**
- [ ] The bar shows everything, with no empty boxes instead of icons
- [ ] Mod+Enter opens a terminal, Mod+D the launcher, Mod+Shift+H the help
- [ ] Mod+T changes the theme: bar, terminal, wallpaper and panels all follow. After a reboot it is still the one you picked
- [ ] The network, Bluetooth and calendar panels open from the bar
- [ ] Wi-Fi: disconnect, reconnect, and join a network with a password
- [ ] Bluetooth: pair headphones; sound moves to them

**Keys and touchpad** (if the media keys do nothing, try them with Fn)
- [ ] Volume, mute and brightness keys work and show the bar on screen
- [ ] The battery key opens the dashboard
- [ ] Typing with a palm on the touchpad does not move the cursor; it works again right after

**Dashboard**
- [ ] Battery, power, theme and fan tiles show sensible values, and clicking them works
- [ ] Brightness and volume sliders work
- [ ] *Real sleep:* **Sleep on battery** changes with − and +, and turns to "Off" when Idle is **Disabled**. *Fallback:* it says "Unsupported"

**Power**
- [ ] A short press of the power button opens the power menu, also right after a reboot; Esc closes it
- [ ] Restart, Lock and Logout work from the menu
- [ ] Unplug the charger: brightness drops and the bar says so. Plug it in: it goes back

**Sleep**
- [ ] Close the lid for 30 seconds and open it. *Real sleep:* press the power button. *Fallback:* nothing to press. You get the lock screen
- [ ] Do it again straight away: it works a second time
- [ ] Do it with Idle set to **Disabled**: it still locks
- [ ] Suspend from the power menu; the power button wakes it
- [ ] Wi-Fi, Bluetooth, sound, touchpad and the webcam all still work afterwards
- [ ] If you turned Bluetooth off before closing the lid, it is still off afterwards
- [ ] *Real sleep:* **Sleep on battery** at 5 min, Idle on, unplugged and left alone: it sleeps, and the button wakes it
- [ ] *Fallback:* the same setup only locks and turns the screen off, and a key press brings it back

**Upgrade only**
- [ ] The theme you had is still selected
- [ ] Your old configs are in `~/.config/sway-argon-backup-<date>-<time>/`
- [ ] Mod+B opens the browser you chose

Run `tests/check-install.sh --failures` once more at the end: it also notices failed sleeps and storage errors.

## Release test plan

| | Start from | Kernel | Shows |
|---|---|---|---|
| **A. Upgrade** | the installer from `main`, then the one from this branch on top | stable | nothing is left behind, settings survive |
| **B. Fresh, without real sleep** | new Raspberry Pi OS Lite | stable | what most people get: the fallback |
| **C. Fresh, with real sleep** | B, then [Real_Sleep.md](../Real_Sleep.md) step 1 | 6.18.66 or newer | the kernel instructions, and sleep switching on by itself |

The bootloader is on the CM5, not the drive, so a laptop that already has the new one keeps it in all three. A and B then show "bootloader ok, kernel too old".
