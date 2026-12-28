---
name: verify-install
description: Verify a sway-argon-one-up install on an Argon ONE UP laptop. Runs tests/check-install.sh, investigates failures, then walks the user through the manual checks and writes a report. Use after a fresh install or an upgrade, or when asked whether this laptop's setup is complete and working.
---

# Verify an install

You are on the laptop being tested. Find out whether the install is complete and working, and give the user a result they can act on.

## Rules

- Diagnose, do not repair. Do not edit configs, install packages, restart services or rerun `install.sh` unless the user asks for that specific fix: a repaired laptop no longer tests the installer.
- Never suspend, lock, log out, reboot, power off or close the session yourself. Ask the user to do it, and say what should happen.
- Never write to the bootloader chip, `config.txt` or `cmdline.txt`.
- What the user sees on the laptop is evidence. If it disagrees with a check, investigate the check.

## 1. Establish what is being tested

```bash
git log -1 --oneline; git status -sb | head -1
uname -r; ~/.local/bin/real-suspend --status
ls -d ~/.config/sway-argon-backup-* 2>/dev/null
```

Ask in one short message if it is not clear: fresh install or upgrade, and which optional apps they chose. A backup folder means the installer has run over existing configs. Say which column applies for sleep: **real sleep** or **fallback**. The fallback on a stable kernel is a correct result, not a fault.

## 2. Run the script

```bash
tests/check-install.sh
```

For every FAIL and warning, find the cause before reporting it. Read the matching part of `install.sh` to see what should have put it there, then the logs:

| Area | Look at |
|---|---|
| A system service | `systemctl status <unit>`, `journalctl -b -u <unit>` |
| A user service | `journalctl --user -b -u <unit>` |
| Login screen | `journalctl -b -t greeter-sway`, `journalctl -b -u greetd -u greeter-power` |
| Desktop | `journalctl -b -t sway` |
| Lid and sleep | `~/.local/state/lid-events.log`, `journalctl -b -k -g 'PM: suspend'`, `journalctl --user -b -u argon-lid-monitor -u idle-sleep-wait` |

Sort each one: a bug in the installer or project; something that only needs a reboot or a new login; a choice or edit of the user's; or a mistake in the check itself.

## 3. Manual checks

Take the user through "By hand" in `tests/README.md`, one group at a time. Leave out lines that do not apply (real sleep or fallback, upgrade only, no Bluetooth headphones at hand). Give the group, wait for what they saw, and check the logs for that moment before moving on, even when they say it worked. Closing the lid or rebooting interrupts this session, so before those tell them how to come back: `claude --continue` in this folder.

## 4. Report

Write `~/install-report-<date>.md` and show the summary:

- Commit, fresh or upgrade, kernel, bootloader, real sleep or fallback
- Counts from the script, and each failure with its cause and evidence
- Manual checks: passed, failed, not done. Never count one as passed that the user did not report
- A plain verdict: ready to release, or what has to be fixed first

Leave out Wi-Fi names, IP and MAC addresses, serial numbers and e-mail addresses. Offer to file GitHub issues for real bugs, but do not file any without being asked.
