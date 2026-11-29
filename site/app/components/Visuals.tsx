import type { ReactNode } from "react";
import { Icon } from "./Icon";

// Illustrations for each feature section, built from HTML and CSS.
// None of these are captures of the app.

function Stage({ children, label, className = "" }: { children: ReactNode; label: string; className?: string }) {
  return (
    <div className={`stage ${className}`} role="img" aria-label={label}>
      <div className="stage-bg" aria-hidden="true" />
      <div className="stage-inner" aria-hidden="true">
        {children}
      </div>
    </div>
  );
}

function Keys({ keys, note }: { keys: string[]; note?: string }) {
  return (
    <div className="keys">
      {keys.map((k) => (
        <kbd key={k}>{k}</kbd>
      ))}
      {note ? <span className="keys-note">{note}</span> : null}
    </div>
  );
}

export function LiveVisual() {
  const rows: { label: string; left: ReactNode; right: ReactNode; tone?: string }[] = [
    {
      label: "Now playing",
      left: <span className="mini-art art-midnight" />,
      right: (
        <span className="eq small">
          <i />
          <i />
          <i />
          <i />
        </span>
      ),
    },
    { label: "Timer", left: <Icon name="timer" size="1.15em" />, right: <b>04:59</b>, tone: "amber" },
    { label: "Charging", left: <Icon name="bolt" size="1.15em" />, right: <b>80%</b>, tone: "green" },
    { label: "Low battery", left: <Icon name="battery" size="1.2em" />, right: <b>10%</b>, tone: "red" },
    { label: "Shelf and AirDrop", left: <Icon name="tray" size="1.15em" />, right: <b>3 files</b>, tone: "violet" },
    {
      label: "Volume",
      left: <Icon name="volume" size="1.15em" />,
      right: (
        <span className="vol">
          <i />
        </span>
      ),
    },
    { label: "Bluetooth", left: <Icon name="headphones" size="1.15em" />, right: <b>Connected</b>, tone: "blue" },
    { label: "Event starting", left: <Icon name="calendar" size="1.1em" />, right: <b>Standup</b>, tone: "pink" },
  ];
  return (
    <Stage label="Illustration of eight live activities shown beside the closed notch" className="stage-live">
      <ul className="live-list">
        {rows.map((r, i) => (
          <li key={r.label} style={{ animationDelay: `${i * 0.9}s` }}>
            <span className={`live-pill ${r.tone ?? ""}`}>
              <span className="lp-wing">{r.left}</span>
              <span className="lp-gap" />
              <span className="lp-wing right">{r.right}</span>
            </span>
            <span className="live-label">{r.label}</span>
          </li>
        ))}
      </ul>
    </Stage>
  );
}

export function ShelfVisual() {
  const files = [
    { name: "Brief.pdf", tone: "f-red" },
    { name: "Moodboard.png", tone: "f-violet" },
    { name: "Notes.txt", tone: "f-blue" },
  ];
  return (
    <Stage label="Illustration of the file shelf holding three files, with AirDrop and expiry options">
      <div className="drag-file">
        <span className="doc f-amber">
          <span className="doc-fold" />
        </span>
        <Icon name="cursor" size="1.3em" className="drag-cursor" />
      </div>
      <div className="mock-panel">
        <div className="mp-head">
          <span>
            <Icon name="tray" size="1em" /> Shelf
          </span>
          <span className="chip-btn">
            <Icon name="airdrop" size="1em" /> AirDrop all
          </span>
        </div>
        <div className="shelf-grid">
          {files.map((f) => (
            <div className="shelf-file" key={f.name}>
              <span className={`doc ${f.tone}`}>
                <span className="doc-fold" />
              </span>
              <span>{f.name}</span>
            </div>
          ))}
          <div className="shelf-drop">
            <Icon name="download" size="1.2em" />
            <span>Drop here</span>
          </div>
        </div>
        <div className="mp-foot">
          <Icon name="timer" size="1em" /> Clears after 1 day
          <span className="seg">
            <i className="on">1 day</i>
            <i>1 week</i>
            <i>Keep</i>
          </span>
        </div>
      </div>
    </Stage>
  );
}

export function MusicVisual() {
  return (
    <Stage label="Illustration of the music panel with large album art, a lyric line and a tinted progress bar">
      <div className="mock-panel music-panel">
        <div className="music-row">
          <div className="art art-midnight big">
            <span className="art-ring" />
          </div>
          <div className="music-meta">
            <div className="np-title">Midnight Static</div>
            <div className="np-artist">Neon Harbor</div>
            <p className="lyric">and the radio hums in blue</p>
            <div className="scrub">
              <div className="np-bar static">
                <i />
                <b className="knob" />
              </div>
              <div className="scrub-times">
                <span>1:12</span>
                <span>3:48</span>
              </div>
            </div>
          </div>
        </div>
        <div className="music-controls">
          <Icon name="prev" size="1.3em" />
          <span className="np-play lg">
            <Icon name="pause" size="1.3em" />
          </span>
          <Icon name="next" size="1.3em" />
        </div>
      </div>
      <div className="source-chips">
        <span>
          <Icon name="music" size="1em" /> Music
        </span>
        <span>
          <Icon name="music" size="1em" /> Spotify
        </span>
      </div>
    </Stage>
  );
}

export function WeatherVisual() {
  return (
    <Stage label="Illustration of the weather panel showing 72 degrees, partly cloudy, high 78 and low 61">
      <div className="mock-panel weather-panel">
        <div className="wx-main">
          <Icon name="cloudSun" size="4.2em" strokeWidth={1.3} className="wx-icon" />
          <div>
            <div className="wx-temp">72°</div>
            <div className="wx-cond">Partly cloudy</div>
          </div>
        </div>
        <div className="wx-row">
          <div className="wx-stat">
            <span>High</span>
            <b>78°</b>
          </div>
          <div className="wx-stat">
            <span>Low</span>
            <b>61°</b>
          </div>
          <div className="wx-stat wide">
            <span>Location</span>
            <b>
              <Icon name="pin" size="0.95em" /> Rounded to about 1 km
            </b>
          </div>
        </div>
      </div>
      <div className="city-pick">
        <Icon name="pin" size="1em" />
        <span>Or pick a city instead</span>
        <span className="city-field">Lisbon</span>
      </div>
    </Stage>
  );
}

export function CalendarVisual() {
  const offset = 3;
  const days = Array.from({ length: 30 }, (_, i) => i + 1);
  return (
    <Stage label="Illustration of the calendar panel with a month grid, today's events and an event alert in the closed notch">
      <div className="mock-panel cal-panel">
        <div className="month">
          <div className="month-head">This month</div>
          <div className="month-grid">
            {["S", "M", "T", "W", "T", "F", "S"].map((d, i) => (
              <span key={`h${i}`} className="dow">
                {d}
              </span>
            ))}
            {Array.from({ length: offset }, (_, i) => (
              <span key={`e${i}`} />
            ))}
            {days.map((d) => (
              <span key={d} className={d === 18 ? "today" : d === 21 || d === 25 ? "dot" : undefined}>
                {d}
              </span>
            ))}
          </div>
        </div>
        <div className="agenda">
          <div className="month-head">Today</div>
          {[
            { t: "Standup", s: "9:30 AM", c: "c-blue" },
            { t: "Design review", s: "2:30 PM", c: "c-pink" },
            { t: "Gym", s: "6:00 PM", c: "c-green" },
          ].map((e) => (
            <div className={`ag-item ${e.c}`} key={e.t}>
              <i />
              <div>
                <div>{e.t}</div>
                <div className="np-dim small">{e.s}</div>
              </div>
            </div>
          ))}
        </div>
      </div>
      <div className="alert-pill">
        <span className="live-pill pink">
          <span className="lp-wing">
            <Icon name="calendar" size="1.1em" />
          </span>
          <span className="lp-gap" />
          <span className="lp-wing right">
            <b>Now</b>
          </span>
        </span>
        <span className="live-label">Design review is starting</span>
      </div>
    </Stage>
  );
}

export function BatteryVisual() {
  const pct = 84;
  const c = 2 * Math.PI * 42;
  return (
    <Stage label="Illustration of the battery panel: 84 percent, 5 hours 10 minutes left, health and cycle count">
      <div className="mock-panel batt-panel">
        <div className="batt-ring">
          <svg viewBox="0 0 100 100">
            <defs>
              <linearGradient id="battGrad" x1="0" y1="0" x2="1" y2="1">
                <stop offset="0" stopColor="#7ef0a6" />
                <stop offset="1" stopColor="#2fd27a" />
              </linearGradient>
            </defs>
            <circle cx="50" cy="50" r="42" className="ring-track" />
            <circle
              cx="50"
              cy="50"
              r="42"
              className="ring-fill"
              stroke="url(#battGrad)"
              strokeDasharray={`${(c * pct) / 100} ${c}`}
            />
          </svg>
          <div className="ring-label">
            <b>{pct}%</b>
            <span>5h 10m left</span>
          </div>
        </div>
        <div className="batt-stats">
          <div>
            <span>On battery</span>
            <b>5h 10m left</b>
          </div>
          <div>
            <span>When charging</span>
            <b>Full in 45m</b>
          </div>
          <div>
            <span>Health</span>
            <b>92%</b>
          </div>
          <div>
            <span>Cycle count</span>
            <b>214</b>
          </div>
        </div>
      </div>
      <div className="alert-pill">
        <span className="live-pill green">
          <span className="lp-wing">
            <Icon name="bolt" size="1.1em" />
          </span>
          <span className="lp-gap" />
          <span className="lp-wing right">
            <b>84%</b>
          </span>
        </span>
        <span className="live-label">A flash when you plug in</span>
      </div>
    </Stage>
  );
}

export function BuddyVisual() {
  return (
    <Stage label="Illustration of Buddy answering a spoken question in the notch while a cursor moves to the right setting">
      <div className="mock-panel buddy-panel">
        <div className="bd-q">
          <Icon name="mic" size="1em" />
          <span>Where do I turn on dark mode?</span>
        </div>
        <div className="bd-a">
          <span className="bd-orb" />
          <p>Open Appearance in the sidebar, then choose Dark at the top.</p>
        </div>
        <div className="bd-speaking">
          <span className="wave">
            <i />
            <i />
            <i />
            <i />
            <i />
          </span>
          Reading aloud
        </div>
      </div>
      <div className="faux-window">
        <div className="fw-side">
          <span className="fw-item" />
          <span className="fw-item" />
          <span className="fw-item target">Appearance</span>
          <span className="fw-item" />
          <span className="fw-item" />
        </div>
        <div className="fw-main">
          <span className="dw-line w60" />
          <span className="dw-line w80" />
          <span className="dw-line w40" />
        </div>
        <span className="fly-cursor">
          <Icon name="cursor" size="1.4em" />
        </span>
      </div>
      <Keys keys={["⌃ Control", "⌥ Option", "Space"]} note="Hold and talk" />
    </Stage>
  );
}

export function CircleVisual() {
  return (
    <Stage label="Illustration of circling a chart on screen and getting an explanation in the notch">
      <div className="mock-panel circle-panel">
        <span className="bd-orb" />
        <p>
          This chart shows weekly sign-ups. The jump in week 6 lines up with the day the price changed.
        </p>
      </div>
      <div className="faux-window circle-window">
        <div className="fw-main full">
          <span className="dw-line w40" />
          <div className="bars">
            {[30, 38, 34, 42, 40, 78, 72, 80].map((h, i) => (
              <i key={i} style={{ height: `${h}%` }} />
            ))}
          </div>
          <span className="dw-line w80" />
          <span className="dw-line w60" />
        </div>
        <svg className="lasso" viewBox="0 0 300 160" preserveAspectRatio="none">
          <defs>
            <linearGradient id="lassoGrad" x1="0" x2="1">
              <stop offset="0" stopColor="#8b6cff" />
              <stop offset="0.5" stopColor="#d24cff" />
              <stop offset="1" stopColor="#ff7a45" />
            </linearGradient>
          </defs>
          <path
            pathLength={1}
            d="M60 92 C 40 40, 150 18, 238 40 C 300 58, 280 128, 196 138 C 120 148, 52 136, 50 98 C 48 74, 80 58, 104 54"
          />
        </svg>
      </div>
      <Keys keys={["⌃ Control", "⌥ Option", "S"]} note="Then drag around it" />
    </Stage>
  );
}

export function SnapVisual() {
  return (
    <Stage label="Illustration of a window snapping between half, third and full screen layouts">
      <div className="snap-screen">
        <span className="snap-guide g1" />
        <span className="snap-guide g2" />
        <div className="snap-win">
          <div className="dw-bar">
            <i />
            <i />
            <i />
          </div>
        </div>
      </div>
      <div className="snap-layouts">
        <span>
          <Icon name="layout" size="1.3em" /> Halves
        </span>
        <span>
          <Icon name="columns" size="1.3em" /> Thirds
        </span>
        <span>
          <Icon name="full" size="1.3em" /> Full
        </span>
      </div>
      <Keys keys={["⌃ Control", "⌥ Option", "← ↑ →"]} />
    </Stage>
  );
}

export function ControlsVisual() {
  return (
    <Stage label="Illustration of quick controls: Caffeinate, Bluetooth devices, audio output and Shortcuts">
      <div className="mock-panel ctl-panel">
        <div className="ctl-tile">
          <div className="ctl-head">
            <Icon name="coffee" size="1.2em" /> Caffeinate
            <span className="toggle on" />
          </div>
          <span className="np-dim small">Keeping your Mac awake</span>
        </div>
        <div className="ctl-tile">
          <div className="ctl-head">
            <Icon name="bluetooth" size="1.2em" /> Bluetooth
          </div>
          <div className="ctl-row">
            <Icon name="headphones" size="1em" /> Headphones <em className="ok">Connected</em>
          </div>
          <div className="ctl-row">
            <Icon name="command" size="1em" /> Keyboard <em>Connect</em>
          </div>
        </div>
        <div className="ctl-tile">
          <div className="ctl-head">
            <Icon name="speaker" size="1.2em" /> Output
          </div>
          <div className="ctl-row radio">
            <i /> MacBook speakers
          </div>
          <div className="ctl-row radio on">
            <i /> Headphones
          </div>
        </div>
        <div className="ctl-tile">
          <div className="ctl-head">
            <Icon name="command" size="1.2em" /> Shortcuts
          </div>
          <div className="sc-btns">
            <span>Start work mode</span>
            <span>Log water</span>
          </div>
        </div>
      </div>
    </Stage>
  );
}

export function FocusVisual() {
  const c = 2 * Math.PI * 42;
  return (
    <Stage label="Illustration of a focus timer counting down and an eye break reminder">
      <div className="focus-wrap">
        <div className="mock-card timer-card">
          <div className="timer-ring">
            <svg viewBox="0 0 100 100">
              <circle cx="50" cy="50" r="42" className="ring-track" />
              <circle cx="50" cy="50" r="42" className="ring-fill timer-fill" strokeDasharray={`${c} ${c}`} />
            </svg>
            <div className="ring-label">
              <b>24:59</b>
              <span>Focus</span>
            </div>
          </div>
          <div className="presets">
            <span>5m</span>
            <span>15m</span>
            <span className="on">25m</span>
            <span>50m</span>
          </div>
        </div>
        <div className="mock-card eye-card">
          <div className="eye-icon">
            <Icon name="eye" size="1.6em" />
          </div>
          <b>Eye break</b>
          <p>Look about 20 feet away for 20 seconds.</p>
          <div className="eye-bar">
            <i />
          </div>
          <span className="np-dim small">Every 20 minutes</span>
        </div>
      </div>
    </Stage>
  );
}

export function ExtrasVisual() {
  return (
    <Stage label="Illustration of quick notes, clipboard history and the camera mirror">
      <div className="extras-grid">
        <div className="mock-card">
          <div className="ctl-head">
            <Icon name="note" size="1.1em" /> Notes
          </div>
          <div className="note-lines">
            <span>Call the landlord</span>
            <span>Buy air filters</span>
            <span className="caret">Idea: weekend</span>
          </div>
        </div>
        <div className="mock-card">
          <div className="ctl-head">
            <Icon name="clipboard" size="1.1em" /> Clipboard
          </div>
          <div className="clip-list">
            <span>Meeting notes draft</span>
            <span>#7c5cff</span>
            <span className="locked">
              <Icon name="lock" size="0.95em" /> Password skipped
            </span>
          </div>
        </div>
        <div className="mock-card mirror-card">
          <div className="ctl-head">
            <Icon name="camera" size="1.1em" /> Mirror
          </div>
          <div className="mirror">
            <span className="mirror-head" />
            <span className="mirror-body" />
          </div>
        </div>
      </div>
    </Stage>
  );
}
