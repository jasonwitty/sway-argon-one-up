# Real Sleep

With a recent enough kernel and bootloader, the CM5 can really suspend: memory stays powered and almost everything else is off. Closing the lid, choosing **Suspend** in the power menu, or leaving the laptop idle on battery then puts it to sleep, and a short press of the power button wakes it.

| Lid closed on battery | Battery used per hour | Full battery lasts about |
|---|---|---|
| Soft fallback (no kernel or bootloader changes) | 6.4% | 16 hours |
| Real sleep | 0.9% | 4 to 5 days |

*Measured on one Argon ONE UP with a CM5 Lite and an NVMe drive.*

**This is optional.** Everything else in this setup works without it. Until your laptop has both parts, closing the lid uses the soft fallback: screen locked and off, radios off, CPU slowed down, but still running. Once both are in place the scripts notice and use real sleep; there is nothing to reinstall.

## Do I have it?

```bash
real-suspend --status
```

```
Real sleep: NOT available, using the soft fallback
  kernel      6.18.65+rpt-rpi-2712  (needs 6.18.66 or newer: TOO OLD)
  bootloader  2025-12-08  (needs 2026-12-02 or newer: TOO OLD)
```

| It says | Do this |
|---|---|
| `Real sleep: available` | Nothing, you are done |
| kernel `TOO OLD` | [Step 1](#step-1-the-kernel) |
| bootloader `TOO OLD` | [Step 2](#step-2-the-bootloader) |
| Both `ok`, but still not available | Reboot and check again. If it stays that way, do [Step 2](#step-2-the-bootloader): a normal bootloader update does not always replace the part that matters |

Without this setup installed, `uname -r` shows the kernel and `vcgencmd bootloader_version` the bootloader.

## Before you start

- As of December 2026 Raspberry Pi calls this a **preview**. The kernel comes from their beta channel.
- Back up anything you cannot lose.
- Do the kernel first, reboot, and make sure the laptop works normally before touching the bootloader.

## Step 1: The kernel

First see whether the normal channel already has it:

```bash
sudo apt update
apt-cache madison linux-image-rpi-2712
```

If a line ending in `trixie/main` shows **6.18.66 or newer**, a normal upgrade is all you need. Skip the rest of this step:

```bash
sudo apt full-upgrade
sudo reboot
```

Otherwise, add Raspberry Pi's beta channel, limited to the kernel so that nothing else on your system moves to beta:

```bash
echo "deb [signed-by=/usr/share/keyrings/raspberrypi-archive-keyring.pgp] http://archive.raspberrypi.com/debian/ trixie beta" \
    | sudo tee /etc/apt/sources.list.d/beta.list

sudo tee /etc/apt/preferences.d/rpi-kernel-beta > /dev/null <<'EOF'
Package: *
Pin: release o=Raspberry Pi Foundation, c=beta
Pin-Priority: 100

Package: linux-*
Pin: release o=Raspberry Pi Foundation, c=beta
Pin-Priority: 500
EOF

sudo apt update
sudo apt install linux-image-rpi-2712 raspi-firmware
sudo reboot
```

Afterwards `uname -r` should show 6.18.66 or newer. Use the laptop for a bit: display, Wi-Fi, sound, touchpad. When the normal channel catches up you can delete those two files.

### Going back to the previous kernel

Removing the package is not enough: the boot partition keeps the removed kernel until an older one is configured again. Put in the versions you see from `ls /boot/vmlinuz-*`:

```bash
sudo rm /etc/apt/sources.list.d/beta.list /etc/apt/preferences.d/rpi-kernel-beta
sudo apt remove linux-image-6.18.67+rpt-rpi-2712
sudo dpkg-reconfigure linux-image-6.18.65+rpt-rpi-2712
sudo reboot
```

## Step 2: The bootloader

> **Read this first.** The bootloader is the CM5's equivalent of a PC's BIOS. It lives in a small chip on the CM5 board, **not on the NVMe drive**. If writing it goes wrong and you reboot, the laptop will not start, and moving the drive to another computer cannot fix that. Repairing it takes a second computer, a USB-C cable and Raspberry Pi's [`rpiboot`](https://github.com/raspberrypi/usbboot) tool (its `recovery5` folder), with the laptop's internal `boot_mode` switch set to OTG. Failures are rare, but do not start unless you accept that.

Keep the charger plugged in and the lid open until you have finished.

Raspberry Pi's own method is the bootloader recovery image in [Raspberry Pi Imager](https://www.raspberrypi.com/software/), started from a microSD card. See their [forum announcement](https://forums.raspberrypi.com/viewtopic.php?t=402132). The steps below write the same bootloader from the running system instead, so no card is needed, and check it before you reboot.

**1. Get the tools and the new bootloader**

```bash
sudo apt update
sudo apt install rpi-eeprom flashrom
ls /usr/lib/firmware/raspberrypi/bootloader-2712/default/
ls /dev/spidev10.0
```

The first list must contain `pieeprom-2026-12-02.bin` or a later date. If `/dev/spidev10.0` does not exist, stop here and use the Imager method.

**2. Back up the current one.** Read it twice; the two copies must be identical.

```bash
mkdir -p ~/bootloader-backup && cd ~/bootloader-backup
CHIP="linux_spi:dev=/dev/spidev10.0,spispeed=16000"
sudo flashrom -p "$CHIP" -r old-1.bin
sudo flashrom -p "$CHIP" -r old-2.bin
cmp old-1.bin old-2.bin && echo "BACKUP OK"
```

Do not go on without `BACKUP OK`. Copy `old-1.bin` to another computer as well.

**3. Prepare the new one with your current settings**

```bash
NEW=$(ls /usr/lib/firmware/raspberrypi/bootloader-2712/default/pieeprom-*.bin | sort | tail -n1)
echo "$NEW"
sudo rpi-eeprom-config > settings.txt
rpi-eeprom-config --config settings.txt --out new.bin "$NEW"
rpi-eeprom-config new.bin
```

The last command should print your settings, including a `BOOT_ORDER` line if you had one.

**4. Write it and check it**

```bash
sudo flashrom -p "$CHIP" -w new.bin
sudo flashrom -p "$CHIP" -r check.bin
cmp new.bin check.bin && echo "SAFE TO REBOOT"
```

- **`SAFE TO REBOOT`**: run `sudo reboot`. The first start can take a little longer.
- **Anything else: do not reboot or power off.** While the laptop is running you can still put the old one back, then read and compare again:

  ```bash
  sudo flashrom -p "$CHIP" -w old-1.bin
  ```

## Step 3: Check and try it

```bash
real-suspend --status
```

It should say `Real sleep: available`. Save your work, then close the lid for half a minute, open it, and press the power button once, briefly. You should get the lock screen.

## How it behaves

| | |
|---|---|
| **Falling asleep** | Lid close, **Suspend** in the power menu, or idle on battery. It locks first, always |
| **Idle time** | Dashboard, **Sleep on battery**: 5 minutes to 2 hours, or never. 20 minutes by default. Never on the charger |
| **Auto-lock disabled** | The laptop does not go to sleep by itself. Closing the lid still works |
| **Waking up** | A short press of the power button. Opening the lid, the keyboard and the touchpad cannot wake it; they have no power during sleep |
| **Login screen** | Sleeps when the lid closes, or after about 5 idle minutes on battery |
| **While asleep** | Nothing runs: downloads, music and SSH sessions stop |

## If something goes wrong

**The screen stays black after waking.** Close the lid, wait five seconds and open it again. If that does not help, hold the power button until the laptop turns off.

**It does not sleep when idle.** Check that you are on battery, that Idle in the dashboard is not **Disabled**, and that **Sleep on battery** is not **Never**.

**Where to look:**

```bash
real-suspend --status
cat /sys/power/suspend_stats/success /sys/power/suspend_stats/fail
journalctl -b -k -g 'PM: suspend'
journalctl -b --user -u argon-lid-monitor -u idle-sleep-wait -u power-button-guard
journalctl -b -u greeter-power
```
