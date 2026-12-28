//! Idle sleep timer: how long the desktop may sit idle on battery before
//! `bin/idle-sleep` puts the machine into real suspend. Reads the same file
//! that script writes; changes go through `idle-sleep set`, which also
//! restarts swayidle with the new timeout.

use serde::Serialize;
use std::fs;
use std::path::PathBuf;
use std::process::{Command, Stdio};

/// Must match DEFAULT and MAX in `bin/idle-sleep`.
const DEFAULT_MINUTES: u16 = 20;
const MAX_MINUTES: u16 = 1440;
const BOOTLOADER_FLAG: &str = "/proc/device-tree/chosen/bootloader/suspend-to-ram";

#[derive(Serialize, Clone, Debug)]
pub struct SleepState {
    /// The kernel and bootloader can really suspend.
    pub supported: bool,
    /// Minutes of idle before sleeping; 0 = never.
    pub minutes: u16,
}

fn config_path() -> Option<PathBuf> {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))?;
    Some(base.join("idle-sleep/minutes"))
}

/// Anything the script would reject reads as the default, as it does there.
fn parse_minutes(text: &str) -> u16 {
    text.trim()
        .parse()
        .ok()
        .filter(|m| *m <= MAX_MINUTES)
        .unwrap_or(DEFAULT_MINUTES)
}

pub fn read() -> SleepState {
    SleepState {
        supported: fs::read(BOOTLOADER_FLAG).is_ok_and(|v| v == [0, 0, 0, 1])
            && fs::read_to_string("/sys/power/state").is_ok_and(|s| s.contains("mem")),
        minutes: config_path()
            .and_then(|p| fs::read_to_string(p).ok())
            .map_or(DEFAULT_MINUTES, |s| parse_minutes(&s)),
    }
}

pub fn set(minutes: u16) -> Result<(), String> {
    let minutes = minutes.min(MAX_MINUTES).to_string();
    // The dashboard may be started without ~/.local/bin on its PATH.
    let bin = std::env::var_os("HOME")
        .map(|h| PathBuf::from(h).join(".local/bin/idle-sleep"))
        .filter(|p| p.exists())
        .unwrap_or_else(|| PathBuf::from("idle-sleep"));
    let status = Command::new(&bin)
        .args(["set", &minutes])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .status()
        .map_err(|e| format!("{} failed to spawn: {e}", bin.display()))?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("idle-sleep set {minutes} exited {status}"))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn minutes_parse_like_the_script() {
        assert_eq!(parse_minutes("45\n"), 45);
        assert_eq!(parse_minutes("0"), 0);
        assert_eq!(parse_minutes("1440"), 1440);
        for bad in ["", "abc", "-5", "1441", "99999"] {
            assert_eq!(parse_minutes(bad), DEFAULT_MINUTES, "{bad:?}");
        }
    }
}
