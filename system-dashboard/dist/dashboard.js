// Dashboard renderer. Pulls a Snapshot from the Tauri backend every 2s
// while focused, every 10s while blurred. Click handlers shell out to
// existing scripts via Tauri commands. The theme stylesheet is reloaded
// when the backend emits "theme-stylesheet-changed".

const { invoke } = window.__TAURI__.core;
const { listen } = window.__TAURI__.event;

const POLL_FOCUS_MS = 2000;
const POLL_BLUR_MS = 10000;

const BATTERY_GLYPH_DISCHARGE = {
  100: "\u{F0079}",
  90: "\u{F0082}",
  80: "\u{F0081}",
  70: "\u{F0080}",
  60: "\u{F007F}",
  50: "\u{F007E}",
  40: "\u{F007D}",
  30: "\u{F007C}",
  20: "\u{F007B}",
  10: "\u{F007A}",
  0: "\u{F008E}", // battery-outline (near-empty)
};

const BATTERY_GLYPH_CHARGING = "\u{F0084}"; // battery-charging

function batteryIcon(percent, charging, full) {
  if (full) return BATTERY_GLYPH_DISCHARGE[100];
  if (charging) return BATTERY_GLYPH_CHARGING;
  const tier = Math.min(100, Math.max(0, Math.floor(percent / 10) * 10));
  return BATTERY_GLYPH_DISCHARGE[tier] || BATTERY_GLYPH_DISCHARGE[10];
}

const FAN_GLYPH = {
  silent: "\u{F0A9F}",
  normal: "\u{F0210}",
  turbo: "\u{F01FB}",
  full: "\u{F1A88}",
  offline: "\u{F020E}",
};

const IDLE_GLYPH = {
  on: "\u{F033E}", // lock
  off: "\u{F033F}", // lock-open
  "claude-active": "\u{F05DA}", // brain (working)
  "claude-idle": "\u{F04B2}", // sleep (idle)
};

const POWER_LABEL = {
  performance: "Performance",
  ondemand: "Balanced",
  powersave: "Powersave",
};

const POWER_GLYPH = {
  performance: "\u{F140B}", // lightning-bolt
  ondemand: "\u{F029A}",    // gauge / balanced
  powersave: "\u{F032A}",   // leaf / battery-save
};

let pollHandle = null;

async function refresh() {
  try {
    const s = await invoke("snapshot");
    renderBattery(s.battery);
    renderPower(s.power);
    renderIdle(s.idle);
    renderTheme(s.theme);
    renderFan(s.fan);
    renderBrightness(s.brightness);
    renderVolume(s.volume);
    renderSleep(s.sleep, s.idle.mode !== "off");
    renderTrackpad(s.trackpad);
  } catch (e) {
    console.error("snapshot failed", e);
  }
}

function renderBattery(b) {
  const card = document.getElementById("card-battery");
  const value = document.getElementById("battery-value");
  const sub = document.getElementById("battery-sub");
  const bar = document.getElementById("battery-bar");
  const icon = document.getElementById("battery-icon");

  if (!b.available) {
    // Gauge unreadable: say so rather than render the placeholder as 0%.
    card.classList.remove("warn", "crit", "charging");
    value.textContent = "?";
    bar.style.width = "0%";
    icon.textContent = batteryIcon(0, false, false);
    sub.textContent = "Battery status unavailable";
    return;
  }

  const full = b.percent >= 100;

  value.textContent = `${b.percent}%`;
  bar.style.width = `${b.percent}%`;
  icon.textContent = batteryIcon(b.percent, b.charging, full);

  card.classList.remove("warn", "crit", "charging");
  if (full) {
    // Fully charged: stay on the default green/good styling regardless
    // of the charging flag (CW2217 still reports charging=true on AC).
  } else if (b.charging) {
    card.classList.add("charging");
  } else if (b.percent < 20) {
    card.classList.add("crit");
  } else if (b.percent < 40) {
    card.classList.add("warn");
  }

  if (full) {
    sub.textContent = b.charging ? "Fully charged" : "Full";
  } else if (b.charging) {
    sub.textContent = "Charging";
  } else if (b.time_remaining_min != null) {
    const h = Math.floor(b.time_remaining_min / 60);
    const m = b.time_remaining_min % 60;
    sub.textContent = h > 0 ? `${h}h ${m}m remaining` : `${m}m remaining`;
  } else {
    sub.textContent = "On battery";
  }
}

function renderPower(p) {
  document.getElementById("power-value").textContent =
    POWER_LABEL[p.governor] || p.governor;
  document.getElementById("power-sub").textContent =
    p.on_ac == null
      ? p.governor
      : `${p.governor} · ${p.on_ac ? "on AC" : "on battery"}`;
  const icon = POWER_GLYPH[p.governor];
  if (icon) document.getElementById("power-icon").textContent = icon;
}

function renderIdle(i) {
  const card = document.getElementById("card-idle");
  const value = document.getElementById("idle-value");
  const sub = document.getElementById("idle-sub");
  const icon = document.getElementById("idle-icon");

  card.classList.remove("on", "off", "claude");

  switch (i.mode) {
    case "on":
      card.classList.add("on");
      icon.textContent = IDLE_GLYPH.on;
      value.textContent = "Auto-lock on";
      sub.textContent = "Lock at 5m · display off at 10m";
      break;
    case "off":
      card.classList.add("off");
      icon.textContent = IDLE_GLYPH.off;
      value.textContent = "Disabled";
      sub.textContent = "No auto-lock or idle sleep";
      break;
    case "claude":
      card.classList.add("claude");
      if (i.claude_state === "active") {
        icon.textContent = IDLE_GLYPH["claude-active"];
        value.textContent = "Auto (Claude working)";
        sub.textContent = "Lock inhibited while Claude streams";
      } else {
        icon.textContent = IDLE_GLYPH["claude-idle"];
        value.textContent = "Auto (Claude idle)";
        sub.textContent = "Locks normally; pauses when Claude works";
      }
      break;
    default:
      value.textContent = i.mode || "unknown";
      sub.textContent = "";
  }
}

let lastThemeName = null;

function renderTheme(t) {
  document.getElementById("theme-value").textContent = pretty(t.name);
  applyThemeStylesheet(t.stylesheet);
  // Rebuild swatches from the actual stylesheet on every theme change so
  // the dots reflect whatever palette is currently rendered (not the
  // fallback baked into the bundled CSS).
  if (t.name !== lastThemeName) {
    renderSwatches(t.stylesheet);
    lastThemeName = t.name;
  }
}

function pretty(name) {
  if (!name) return "—";
  return name
    .split("-")
    .map((s) => s.charAt(0).toUpperCase() + s.slice(1))
    .join(" ");
}

function applyThemeStylesheet(css) {
  let el = document.getElementById("theme-stylesheet-inline");
  if (!el) {
    el = document.createElement("style");
    el.id = "theme-stylesheet-inline";
    document.head.appendChild(el);
  }
  el.textContent = css || "";
}

function renderSwatches(stylesheet) {
  const target = document.getElementById("theme-swatches");
  target.innerHTML = "";
  const vars = [
    "--accent",
    "--power",
    "--idle",
    "--battery-good",
    "--fan-turbo",
  ];
  for (const v of vars) {
    const re = new RegExp(`${v}:\\s*(#[0-9a-fA-F]+)`);
    const m = stylesheet && stylesheet.match(re);
    const color = m ? m[1] : null;
    const dot = document.createElement("span");
    dot.className = "swatch";
    dot.style.background = color || `var(${v})`;
    target.appendChild(dot);
  }
}

function renderFan(f) {
  const card = document.getElementById("card-fan");
  const icon = document.getElementById("fan-icon");
  const value = document.getElementById("fan-value");
  const sub = document.getElementById("fan-sub");

  // Only the built-in modes have a style. A custom mode name must not reach
  // classList.add(): one containing a space throws and aborts the refresh.
  const styled = ["silent", "normal", "turbo", "full", "offline"];
  card.classList.remove(...styled);
  if (styled.includes(f.mode)) card.classList.add(f.mode);

  icon.textContent = FAN_GLYPH[f.mode] || FAN_GLYPH.offline;

  if (!f.online) {
    value.textContent = "Offline";
    sub.textContent = "argon-fan daemon not running";
    return;
  }

  value.textContent = pretty(f.mode);
  sub.textContent = `${f.temp_c.toFixed(0)}°C · PWM ${f.pwm}/255 (${f.pwm_pct}%)`;
}

function renderBrightness(b) {
  const slider = document.getElementById("brightness-slider");
  if (!sliderIsBeingDragged(slider)) slider.value = String(b.percent);
  document.getElementById("brightness-value").textContent = `${b.percent}%`;
}

function renderVolume(v) {
  const card = document.getElementById("card-volume");
  const slider = document.getElementById("volume-slider");
  const icon = document.getElementById("volume-icon");
  card.classList.toggle("muted", !!v.muted);
  if (!sliderIsBeingDragged(slider)) slider.value = String(v.percent);
  document.getElementById("volume-value").textContent =
    v.muted ? "Muted" : `${v.percent}%`;
  icon.textContent = v.muted
    ? "\u{F075F}" // volume-mute
    : v.percent < 33
      ? "\u{F057F}" // volume-low
      : v.percent < 66
        ? "\u{F0580}" // volume-medium
        : "\u{F057E}"; // volume-high
}

// Choices for the idle sleep timer, in minutes. "Never" sits at the long end.
const SLEEP_STEPS = [5, 10, 15, 20, 30, 45, 60, 90, 120, 0];
let sleepMinutes = null;
let sleepPending = null;

function sleepLabel(minutes) {
  if (minutes === 0) return "Never";
  if (minutes < 60) return `${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m ? `${h}h ${m}m` : `${h} h`;
}

// Position on the scale; a hand-edited value lands on the nearest step above.
function sleepIndex(minutes) {
  const exact = SLEEP_STEPS.indexOf(minutes);
  if (exact !== -1) return exact;
  const above = SLEEP_STEPS.findIndex((s) => s > minutes);
  return above === -1 ? SLEEP_STEPS.length - 1 : above;
}

// Idle sleep rides on the auto-lock timer, so with auto-lock disabled the
// machine never sleeps by itself and the control is switched off with it.
function renderSleep(s, autoLock) {
  const usable = s.supported && autoLock;
  // Don't overwrite a choice that has not been saved yet.
  if (sleepPending === null) sleepMinutes = s.minutes;
  const i = sleepIndex(sleepMinutes);
  const card = document.getElementById("card-sleep");
  card.classList.toggle("off", !usable || sleepMinutes === 0);
  document.getElementById("sleep-value").textContent = !s.supported
    ? "Unsupported"
    : autoLock
      ? sleepLabel(sleepMinutes)
      : "Off";
  document.getElementById("sleep-less").disabled = !usable || i === 0;
  document.getElementById("sleep-more").disabled =
    !usable || i === SLEEP_STEPS.length - 1;
}

function stepSleep(direction) {
  if (sleepMinutes === null) return;
  const last = SLEEP_STEPS.length - 1;
  const i = Math.min(last, Math.max(0, sleepIndex(sleepMinutes) + direction));
  sleepMinutes = SLEEP_STEPS[i];
  // Save once the clicking stops: each save restarts swayidle.
  if (sleepPending) clearTimeout(sleepPending);
  const mine = setTimeout(() => {
    invoke("set_sleep_minutes", { minutes: sleepMinutes })
      .catch((e) => console.error("set_sleep_minutes failed", e))
      .finally(() => {
        // Unless it was clicked again while this save was running.
        if (sleepPending === mine) sleepPending = null;
        refresh();
      });
  }, 600);
  sleepPending = mine;
  renderSleep({ supported: true, minutes: sleepMinutes }, true);
}

function renderTrackpad(t) {
  const card = document.getElementById("card-trackpad");
  const sw = document.getElementById("trackpad-switch");
  const value = document.getElementById("trackpad-value");
  card.classList.toggle("on", t.active);
  card.classList.toggle("off", !t.active);
  // Don't fight the user mid-toggle — if they just clicked the switch, the
  // optimistic state is reflected in `dataset.pending` until the next poll.
  if (sw.dataset.pending !== "1") sw.checked = t.active;
  // The older trackpad-guard daemon in use instead of libinput: say so.
  value.textContent = t.guard ? "Daemon" : t.active ? "On" : "Off";
}

// While the user is dragging the slider, don't fight them by overwriting
// the value from the poll loop.
function sliderIsBeingDragged(slider) {
  return slider.dataset.dragging === "1";
}

function bindSlider(id, action) {
  const slider = document.getElementById(id);
  let pending = null;
  const send = (value) => {
    pending = null;
    invoke(action, { level: value }).catch((e) =>
      console.error(`${action} failed`, e),
    );
  };
  slider.addEventListener("pointerdown", () => (slider.dataset.dragging = "1"));
  slider.addEventListener("pointerup", () => {
    slider.dataset.dragging = "0";
    // Force a refresh shortly after the user releases so the displayed
    // value re-syncs with the device-reported value.
    setTimeout(refresh, 200);
  });
  slider.addEventListener("input", () => {
    const value = Number(slider.value);
    document.getElementById(`${id.split("-")[0]}-value`).textContent =
      `${value}%`;
    // Coalesce: only send the most recent value every ~80ms while dragging.
    if (pending) clearTimeout(pending);
    pending = setTimeout(() => send(value), 80);
  });
}

function startPolling(intervalMs) {
  if (pollHandle) clearInterval(pollHandle);
  pollHandle = setInterval(refresh, intervalMs);
}

window.addEventListener("focus", () => startPolling(POLL_FOCUS_MS));
window.addEventListener("blur", () => startPolling(POLL_BLUR_MS));

document.querySelectorAll(".clickable").forEach((card) => {
  card.addEventListener("click", () => {
    const action = card.dataset.action;
    if (!action) return;
    invoke(action).catch((e) => console.error(`${action} failed`, e));
  });
});

bindSlider("brightness-slider", "set_brightness");
bindSlider("volume-slider", "set_volume");

document.getElementById("sleep-less").addEventListener("click", () => stepSleep(-1));
document.getElementById("sleep-more").addEventListener("click", () => stepSleep(1));

(function bindTrackpadSwitch() {
  const sw = document.getElementById("trackpad-switch");
  sw.addEventListener("change", () => {
    sw.dataset.pending = "1";
    invoke("toggle_touchpad_dwt")
      .catch((e) => {
        console.error("toggle_touchpad_dwt failed", e);
        sw.checked = !sw.checked; // revert
      })
      .finally(() => {
        // Re-sync from backend shortly after the switch has landed in sway.
        setTimeout(() => {
          sw.dataset.pending = "0";
          refresh();
        }, 400);
      });
  });
})();

// Register the theme-change listener but don't block startup on it.
listen("theme-stylesheet-changed", refresh).catch((e) =>
  console.error("listen failed", e),
);

// Start polling first so the dashboard catches up even if the very first
// refresh fires before Tauri's IPC bridge is ready.
startPolling(POLL_FOCUS_MS);
refresh();
