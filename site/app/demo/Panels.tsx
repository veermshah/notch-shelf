"use client";

import { AnimatePresence, motion } from "motion/react";
import { useEffect, useState } from "react";
import { Bars } from "./Closed";
import { Art, ClaudeMark, Countdown, FileIcon, Glyph, Light } from "./glyphs";
import { clips, clock, get, lyricAt, lyrics, pasteClip, peek, set, skip, tracks, useDemo, type Clip, type Tab } from "./store";

const bar: [Tab, string, string][] = [
  ["home", "house", "Home"],
  ["shelf", "tray", "Shelf"],
  ["music", "note", "Music"],
  ["calendar", "calendar", "Calendar"],
  ["clipboard", "clipboard", "Clipboard"],
  ["timer", "timer", "Timer"],
  ["controls", "sliders", "Controls"],
  ["agents", "code", "Coding agents"],
];

export const panelWidth: Record<Tab, number> = {
  home: 780, shelf: 660, music: 700, calendar: 700, clipboard: 580, timer: 680, controls: 720, agents: 640, buddy: 580,
};

export function Panel({ tab }: { tab: Tab }) {
  const awake = useDemo((s) => s.awake);
  return (
    <>
      <div className="panel-bar">
        {[bar.slice(0, 4), bar.slice(4)].map((group, i) => (
          <div key={i} className="panel-tabs">
            {group.map(([id, icon, label]) => (
              <button key={id} type="button" aria-label={label} title={label} aria-pressed={tab === id} className="tab" onClick={() => set({ userTab: id })}>
                <Glyph name={icon} size={17} />
              </button>
            ))}
            {i === 1 && awake && (
              <span className="panel-status">
                <Glyph name="mug" size={15} /> Awake
              </span>
            )}
          </div>
        ))}
      </div>
      <AnimatePresence mode="popLayout" initial={false}>
        <motion.div
          key={tab}
          className="panel-body"
          initial={{ opacity: 0, filter: "blur(6px)", y: -4 }}
          animate={{ opacity: 1, filter: "blur(0px)", y: 0 }}
          exit={{ opacity: 0, filter: "blur(6px)", transition: { duration: 0.12 } }}
          transition={{ duration: 0.26 }}
        >
          {tab === "home" && <Home />}
          {tab === "shelf" && <Shelf />}
          {tab === "music" && <Music />}
          {tab === "calendar" && <Calendar />}
          {tab === "clipboard" && <Clipboard />}
          {tab === "timer" && <Timer />}
          {tab === "controls" && <Controls />}
          {tab === "agents" && <Agents />}
          {tab === "buddy" && <Buddy />}
        </motion.div>
      </AnimatePresence>
    </>
  );
}

function Progress() {
  const position = useDemo((s) => s.position);
  const track = tracks[useDemo((s) => s.track)];
  return (
    <div className="progress">
      <input
        type="range"
        min={0}
        max={track.length}
        value={Math.round(position)}
        aria-label="Song position"
        aria-valuetext={clock(position)}
        onChange={(e) => set({ position: Number(e.target.value) })}
        style={{ ["--at" as string]: `${(position / track.length) * 100}%`, ["--tint" as string]: track.tint }}
      />
      <div className="progress-times">
        <span>{clock(position)}</span>
        <span>-{clock(track.length - position)}</span>
      </div>
    </div>
  );
}

function Transport({ large }: { large?: boolean }) {
  const playing = useDemo((s) => s.playing);
  const size = large ? 24 : 20;
  return (
    <div className="transport">
      <button type="button" aria-label="Previous song" onClick={() => skip(-1)}>
        <Glyph name="backward" size={size} />
      </button>
      <button type="button" aria-label={playing ? "Pause" : "Play"} className="play" onClick={() => set({ playing: !playing })}>
        <Glyph name={playing ? "pause" : "play"} size={size} />
      </button>
      <button type="button" aria-label="Next song" onClick={() => skip(1)}>
        <Glyph name="forward" size={size} />
      </button>
    </div>
  );
}

function Home() {
  const index = useDemo((s) => s.track);
  const playing = useDemo((s) => s.playing);
  const track = tracks[index];
  return (
    <div className="home">
      <section className="card home-music">
        <div className="song">
          <Art index={index} className="art" />
          <div>
            <strong>
              {track.title} <Bars playing={playing} tint={track.tint} />
            </strong>
            <span>{track.artist}</span>
          </div>
        </div>
        <Progress />
        <Transport />
      </section>
      <section className="card home-weather">
        <span className="city">San Francisco</span>
        <Weather />
        <span className="degrees">64°</span>
        <span className="sky">Partly cloudy</span>
        <span className="range">High 68° Low 55°</span>
      </section>
      <section className="card home-event">
        <div>
          <Today />
          <span className="soft">Zoom in 4 min</span>
        </div>
        <strong>Design review</strong>
        <div className="event-buttons">
          <span className="mini blue">Join</span>
          <span className="mini">Check Camera</span>
        </div>
      </section>
      <section className="card home-battery">
        <Ring value={0.84} label="84" />
        <div>
          <strong>5h 10m left</strong>
          <span className="soft">Half full by late afternoon</span>
        </div>
      </section>
    </div>
  );
}

function Today() {
  const [date, setDate] = useState<Date | null>(null);
  useEffect(() => setDate(new Date()), []);
  return (
    <span className="today">
      {date ? date.toLocaleDateString("en-US", { weekday: "short" }) : "Today"} <b>{date?.getDate()}</b>
    </span>
  );
}

function Weather() {
  return (
    <svg viewBox="0 0 48 36" width="46" height="34" aria-hidden="true" className="weather-icon">
      <g stroke="#ffc42e" strokeWidth="2.4" strokeLinecap="round">
        <path d="M31 2v3M42 7l-2 2M46 17h-3M20 7l2 2M41 26l-1.5-1.5" />
      </g>
      <circle cx="31" cy="16" r="7.5" fill="#ffc42e" />
      <path d="M12 33a8 8 0 0 1-.5-16 11 11 0 0 1 21 2.5A6.8 6.8 0 0 1 32 33z" fill="#fff" />
    </svg>
  );
}

function Ring({ value, label }: { value: number; label: string }) {
  const round = 2 * Math.PI * 17;
  return (
    <svg viewBox="0 0 42 42" width="44" height="44" className="ring" aria-hidden="true">
      <circle cx="21" cy="21" r="17" fill="none" stroke="#333" strokeWidth="4" />
      <circle cx="21" cy="21" r="17" fill="none" stroke="#fff" strokeWidth="4" strokeLinecap="round" strokeDasharray={`${round * value} ${round}`} transform="rotate(-90 21 21)" />
      <text x="21" y="25" textAnchor="middle" fontSize="11.5" fontWeight="700" fill="#fff">
        {label}
      </text>
    </svg>
  );
}

function Shelf() {
  const shelf = useDemo((s) => s.shelf);
  const dropping = useDemo((s) => s.dropping);
  return (
    <div className={`shelf${dropping ? " dropping" : ""}`}>
      <div className="panel-head">
        <strong>File Shelf</strong>
        <span className="soft">{shelf.length === 1 ? "1 file" : `${shelf.length} files`}</span>
        <button type="button" className="mini push" onClick={() => set({ shelf: [] })}>
          Clear Shelf
        </button>
      </div>
      <div className="shelf-files" data-shelf>
        <AnimatePresence mode="popLayout" initial={false}>
          {shelf.slice(-5).map((file) => (
            <motion.button
              layout
              key={file.id}
              type="button"
              className="shelf-file"
              title={`Take ${file.name} off the shelf`}
              initial={{ opacity: 0, scale: 0.4, y: -26 }}
              animate={{ opacity: 1, scale: 1, y: 0 }}
              exit={{ opacity: 0, scale: 0.6 }}
              transition={{ type: "spring", stiffness: 460, damping: 26 }}
              onClick={() => set({ shelf: get().shelf.filter((f) => f.id !== file.id) })}
            >
              <FileIcon kind={file.kind} url={file.url} size={56} />
              <span>{file.name}</span>
            </motion.button>
          ))}
        </AnimatePresence>
        <div className="shelf-drop">
          <Glyph name={dropping ? "plus" : "tray"} size={20} />
          <span>{dropping ? "Let go" : "Drop here"}</span>
        </div>
      </div>
    </div>
  );
}

function Music() {
  const index = useDemo((s) => s.track);
  const playing = useDemo((s) => s.playing);
  const track = tracks[index];
  return (
    <div className="card music" style={{ ["--tint" as string]: track.tint }}>
      <Art index={index} className="art big" />
      <div className="music-main">
        <div className="music-title">
          <strong>
            {track.title} <Bars playing={playing} tint={track.tint} />
          </strong>
          <span>{track.artist}</span>
        </div>
        {index === 0 ? <MusicLyrics /> : <p className="soft music-none">No lyrics for this one.</p>}
        <Progress />
        <Transport large />
      </div>
    </div>
  );
}

function MusicLyrics() {
  const at = Math.max(0, lyricAt(useDemo((s) => s.position)));
  return (
    <div className="music-lyrics" aria-hidden="true">
      <div style={{ transform: `translateY(${-at * 25}px)` }}>
        {lyrics.map((line, i) => (
          <p key={i} className={i === at ? "on" : ""}>
            {line.text}
          </p>
        ))}
      </div>
    </div>
  );
}

function Calendar() {
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => setNow(new Date()), []);
  const days = now
    ? Array.from({ length: 7 }, (_, i) => new Date(now.getFullYear(), now.getMonth(), now.getDate() - now.getDay() + i))
    : [];
  return (
    <div className="calendar">
      <div className="card week">
        <strong>{now?.toLocaleDateString("en-US", { month: "long", year: "numeric" })}</strong>
        <div className="week-days">
          {days.map((d) => (
            <span key={d.getTime()} className={d.getDate() === now?.getDate() ? "on" : ""}>
              <small>{d.toLocaleDateString("en-US", { weekday: "narrow" })}</small>
              {d.getDate()}
            </span>
          ))}
        </div>
      </div>
      <div className="card events">
        {[
          ["#4a9dff", "Design review", "In 4 min, on Zoom"],
          ["#ffb13d", "Lunch with Sam", "12:30"],
          ["#b18cff", "Ship the release", "16:00"],
        ].map(([color, title, when]) => (
          <p key={title}>
            <i style={{ background: color }} />
            <b>{title}</b>
            <span className="soft">{when}</span>
          </p>
        ))}
      </div>
    </div>
  );
}

const clipIcon: Record<Clip["kind"], string> = { text: "doc", link: "link", image: "photo", color: "photo", code: "doc" };

export function takeClip(clip: Clip) {
  set({ userTab: null, sceneTab: null, clip: null });
  if (!pasteClip(clip)) peek("copied", 1600);
}

function Clipboard() {
  const at = useDemo((s) => s.clip);
  return (
    <div className="clipboard">
      <div className="clip-search">
        <Glyph name="clipboard" size={14} />
        <span>Search your clipboard</span>
      </div>
      <ul>
        {clips.map((clip) => (
          <li key={clip.id}>
            <button type="button" data-clip={clip.id} className={at === clip.id ? "clip on" : "clip"} onClick={() => takeClip(clip)}>
              <span className="clip-icon">
                {clip.kind === "image" && <img src="/wallpaper/sunset-small.webp" alt="" />}
                {clip.kind === "color" && <i style={{ background: clip.text }} />}
                {clip.kind !== "image" && clip.kind !== "color" && <Glyph name={clipIcon[clip.kind]} size={15} />}
              </span>
              <span className={clip.kind === "code" ? "clip-text code" : "clip-text"}>{clip.text}</span>
              <span className="soft">{clip.from}</span>
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}

function Timer() {
  const timer = useDemo((s) => s.timer);
  const running = useDemo((s) => s.timerRunning);
  return (
    <div className="timer">
      <section className="card">
        <span className="big-time">{clock(timer)}</span>
        <div className="event-buttons">
          {[5, 25, 50].map((m) => (
            <button key={m} type="button" className="mini" onClick={() => set({ timer: m * 60, timerRunning: true })}>
              {m} min
            </button>
          ))}
          <button type="button" className="mini white" onClick={() => set({ timerRunning: !running })}>
            {running ? "Pause" : "Start"}
          </button>
        </div>
      </section>
      <section className="card">
        <WorldClocks />
      </section>
    </div>
  );
}

function WorldClocks() {
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => {
    setNow(new Date());
    const tick = setInterval(() => setNow(new Date()), 10_000);
    return () => clearInterval(tick);
  }, []);
  return (
    <div className="clocks">
      {[
        ["London", "Europe/London"],
        ["Kolkata", "Asia/Kolkata"],
        ["Tokyo", "Asia/Tokyo"],
      ].map(([city, timeZone]) => {
        const hour = now ? Number(now.toLocaleString("en-US", { timeZone, hour: "numeric", hourCycle: "h23" })) : 12;
        const day = hour >= 7 && hour < 19;
        return (
          <p key={city}>
            <Glyph name={day ? "sun" : "moon"} size={14} style={{ color: day ? "#ffc42e" : "#8f8f95" }} />
            <span>{city}</span>
            <b>{now?.toLocaleTimeString("en-US", { timeZone, hour: "numeric", minute: "2-digit" })}</b>
          </p>
        );
      })}
    </div>
  );
}

function Controls() {
  const awake = useDemo((s) => s.awake);
  return (
    <div className="controls">
      <section className="card">
        <Level of="volume" icon="speaker" label="Volume" />
        <Level of="brightness" icon="sun" label="Brightness" />
        <button type="button" className="switch-row" role="switch" aria-checked={awake} onClick={() => set({ awake: !awake })}>
          <Glyph name="mug" size={16} />
          <span>Keep this Mac awake</span>
          <i />
        </button>
      </section>
      <section className="card devices">
        {[
          ["airpods", "AirPods Pro", "85%"],
          ["keyboard", "Magic Keyboard", "62%"],
          ["bluetooth", "Studio speaker", "Connect"],
        ].map(([icon, name, state]) => (
          <p key={name}>
            <Glyph name={icon} size={17} />
            <span>{name}</span>
            <span className="soft">{state}</span>
          </p>
        ))}
      </section>
    </div>
  );
}

function Level({ of, icon, label }: { of: "volume" | "brightness"; icon: string; label: string }) {
  const value = useDemo((s) => s[of]);
  return (
    <label className="level">
      <Glyph name={icon} size={17} />
      <input
        type="range"
        min={of === "brightness" ? 20 : 0}
        max={100}
        value={Math.round(value * 100)}
        aria-label={label}
        onChange={(e) => set({ [of]: Number(e.target.value) / 100 })}
        style={{ ["--at" as string]: `${of === "brightness" ? ((value - 0.2) / 0.8) * 100 : value * 100}%`, ["--tint" as string]: "#fff" }}
      />
    </label>
  );
}

export function answer(asked: "allowed" | "denied") {
  set({ asked, userTab: null, sceneTab: null });
  peek(asked, 1800);
}

function Agents() {
  const asked = useDemo((s) => s.asked);
  if (asked !== "waiting") {
    return (
      <div className="card agent">
        <p>
          <b>notch-shelf</b> <span className="soft">{asked === "allowed" ? "is running your command" : "is waiting for what to do instead"}</span>
        </p>
      </div>
    );
  }
  return (
    <div className="agent">
      <div className="agent-head">
        <span>
          <ClaudeMark size={17} />
        </span>
        <p>
          <b>Claude wants to run a command</b>
          <span className="soft">notch-shelf</span>
        </p>
        <Countdown size={18} />
      </div>
      <code>
        <b>swift</b> build -c release <i>&amp;&amp;</i>
        <br />
        <b>./scripts/make-dmg.sh</b>
      </code>
      <div className="event-buttons">
        <button type="button" className="mini gold" data-allow onClick={() => answer("allowed")}>
          Allow Once
        </button>
        <button type="button" className="mini" onClick={() => answer("denied")}>
          Deny
        </button>
        <span className="soft push">Session limit 42%, week 18%</span>
      </div>
    </div>
  );
}

const answers = {
  sky: {
    question: "What did I circle?",
    text: "That's the Milky Way: our own galaxy, seen from inside. The pale cloud is the light of stars too far away to tell apart.",
  },
  sand: {
    question: "Why is the sand striped?",
    text: "Those are wind ripples. Hopping grains pile up into small ridges across the wind, so the stripes show you which way it blew.",
  },
};

function Buddy() {
  const buddy = useDemo((s) => s.buddy);
  const { question, text } = answers[buddy.about];
  return (
    <div className="buddy">
      <p className="buddy-question">{question}</p>
      {buddy.step === "looking" ? (
        <p className="buddy-looking">
          <Light thinking /> Looking at what you circled
        </p>
      ) : (
        <p className="buddy-answer">
          <Light />
          <span>
            {text.split(" ").map((word, i) => (
              <motion.span key={i} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: i * 0.045, duration: 0.18 }}>
                {word}{" "}
              </motion.span>
            ))}
          </span>
        </p>
      )}
    </div>
  );
}
