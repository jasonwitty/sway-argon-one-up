# Troubleshooting

Common issues and fixes for the Sway Argon ONE UP configuration.

## System is extremely slow / NVMe drive disappears

Some NVMe drives, mostly ones without their own DRAM cache, stall or drop off the CM5's PCIe bus when they or the link enter a power-saving state. The kernel log shows I/O timeouts or `controller is down`, and the filesystem can turn read-only.

The installer sets three kernel options against this when the laptop boots from NVMe. Check that they are active:

```bash
grep -oE '(nvme_core.default_ps_max_latency_us|pcie_aspm|pcie_port_pm)=[^ ]*' /proc/cmdline
```

You should see `nvme_core.default_ps_max_latency_us=0`, `pcie_aspm=off` and `pcie_port_pm=off`. If one is missing, add it to the end of the line in the file below (**keep everything on one line**) and reboot:

```bash
sudo nano /boot/firmware/cmdline.txt
```

If the drive still drops out, lower the PCIe speed in `sudo raspi-config` (Advanced Options > PCIe Speed).

## Brightness keys don't work

Check that the display is accessible over I2C bus 14:

```bash
sudo i2cdetect -y 14  # should show device at 0x37
ddcutil --bus 14 getvcp 10  # should return current brightness
```

The brightness script writes DDC/CI commands directly to `/dev/i2c-14`. Your user must be in the `i2c` group (the installer adds it; it takes effect at the next login).

## No sound / volume keys don't work

This config uses PipeWire with WirePlumber (`wpctl`), not PulseAudio (`pactl`):

```bash
wpctl status
wpctl get-volume @DEFAULT_AUDIO_SINK@
```

## Closing the lid does nothing

The lid switch is a GPIO line, not a standard ACPI lid, so sway `bindswitch` and `HandleLidSwitch` in `logind.conf` do not see it. `argon-lid-monitor` watches it and runs `~/.local/bin/lid-suspend`. (Argon's own Python daemon is disabled by the installer.)

```bash
systemctl --user status argon-lid-monitor
journalctl --user -b -u argon-lid-monitor
tail -20 ~/.local/state/lid-events.log
```

With [real sleep](Real_Sleep.md) a close logs `real suspend requested`. With the soft fallback a close and open look like this:

```
=== LID CLOSE 2026-04-03 10:01:06 ===
  display: off
  cpu governor: powersave
  wifi: Soft blocked: yes
  bluetooth: Soft blocked: yes
  webcam (1-1.4): unbound
=== LID OPEN 2026-04-03 10:04:45 ===
  display: on
  cpu governor: ondemand (battery_class=charging ac_reg=n/a)
  wifi: Soft blocked: no
  bluetooth: Soft blocked: no
  webcam (1-1.4): bound
```

If the service says `GPIO request failed`, your user is not in the `gpio` group yet: log out and back in. If the log shows `webcam: not found`, the webcam's ID may differ from `11cc:2812`; check with `lsusb` and change it in the script.

## Black screen after sleep or closing the lid

First close the lid, wait five seconds and open it again. That makes the system look for the panel once more. If that does not help, hold the power button until the laptop turns off.

Then check what the laptop supports:

```bash
real-suspend --status
```

- **`NOT available`:** nothing should be trying to really suspend. Without a new enough kernel and bootloader, `systemctl suspend` can hang the CM5. Run `real-suspend` or use the lid and power menu, which check first, never `systemctl suspend` directly. Make sure logind leaves the lid alone; every value here should be `ignore`:

  ```bash
  grep -r HandleLidSwitch /etc/systemd/logind.conf /etc/systemd/logind.conf.d/
  ```

- **`available`:** the panel is switched off by the lid, and a hook looks for it again after each wake. Check that it is there and ran:

  ```bash
  ls -l /usr/lib/systemd/system-sleep/redetect-displays
  journalctl -b -u systemd-suspend
  ```

More in [Real Sleep](Real_Sleep.md#if-something-goes-wrong).

## CPU stays slow after opening the lid on the charger

Look for the `battery_class=` field in `~/.local/state/lid-events.log`. `lid-suspend` asks `argon-battery-rs` for the power state, because a raw read of the fuel gauge returns `0xff` while it is asleep, which looks the same as "discharging". `battery_class=unknown` means the gauge is recovering, and the governor goes to `ondemand`.

## Waybar or wob missing after sway reload

These use `exec_always` and should survive reloads. If they don't appear, check the processes:

```bash
pgrep waybar
pgrep wob
```

And restart manually if needed: `swaymsg reload`
