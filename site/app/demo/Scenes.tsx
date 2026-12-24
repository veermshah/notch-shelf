"use client";

import { AnimatePresence, animate, motion, useMotionValue, useReducedMotion } from "motion/react";
import { useCallback, useEffect, useRef, useState, type PointerEvent as Press, type ReactNode } from "react";
import { zones } from "./Closed";
import { FileIcon, Glyph } from "./glyphs";
import { useNarrow } from "./Notch";
import { answer, takeClip } from "./Panels";
import { centerOf, hidePointer, movePointer, movePointerTo, pointer, press, showPointer, wait } from "./pointer";
import { clearPeek, clips, get, lyricAt, lyrics, onPaste, peek, set, useDemo, type Activity, type Clip, type ShelfFile } from "./store";
import { useScene } from "./useScene";

// Each scene is one screen tall and holds still while its feature plays in the notch above it. Every
// one can be used by hand too: the demo steps aside as soon as someone does.

function Scene({ id, time, className, title, children, prop, stage }: {
  id: string;
  time: "sunset" | "dusk" | "night";
  className?: string;
  title: string;
  children: ReactNode;
  prop?: ReactNode;
  stage: React.RefObject<HTMLElement | null>;
}) {
  return (
    <section id={id} ref={stage} className={`scene ${className ?? ""}`} data-time={time} aria-labelledby={`${id}-title`}>
      <div className="scene-view">
        <div className="scene-text">
          <h2 id={`${id}-title`}>{title}</h2>
          {children}
        </div>
        {prop}
      </div>
    </section>
  );
}

// MARK: Music

export function MusicScene() {
  const ref = useRef<HTMLElement>(null);
  const position = useDemo((s) => s.position);
  const track = useDemo((s) => s.track);
  const at = Math.min(Math.max(0, lyricAt(position)), lyrics.length - 2);
  const column = useRef<HTMLDivElement>(null);
  const [shift, setShift] = useState(0);
  useEffect(() => {
    // Lines wrap differently in every window, so the sung one is measured, not counted.
    const place = () => {
      const line = column.current?.children[at] as HTMLElement | undefined;
      if (line) setShift(-line.offsetTop - line.offsetHeight / 2);
    };
    place();
    window.addEventListener("resize", place);
    return () => window.removeEventListener("resize", place);
  }, [at]);
  useScene(
    ref,
    async (signal) => {
      set({ track: 0, playing: true });
      if (get().position > 100 || get().position < 62) set({ position: 63 });
      await wait(350, signal);
      set({ sceneTab: "music" });
      await wait(9000, signal);
      set({ sceneTab: null });
      peek("lyric", 9000);
      await wait(9000, signal);
    },
    { opens: "music", still: { sceneTab: "music" } },
  );
  return (
    <Scene
      id="music"
      time="sunset"
      stage={ref}
      className="music-scene"
      title="Sing along with your notch"
      prop={
        <div className="big-lyrics" data-off={track !== 0 || undefined}>
          <motion.div ref={column} animate={{ y: shift }} initial={false} transition={{ type: "spring", stiffness: 130, damping: 22 }}>
            {lyrics.slice(0, -1).map((line, i) => (
              <button key={line.at} type="button" className={i === at ? "on" : i < at ? "past" : ""} tabIndex={-1} onClick={() => set({ track: 0, position: line.at, playing: true })}>
                {line.text}
              </button>
            ))}
          </motion.div>
        </div>
      }
    >
      <p>
        Album art and a small equalizer sit beside the camera while something plays. Open the notch to skip, scrub or switch speakers, and turn
        on lyrics that keep up line by line. It works with Apple Music, Spotify and anything playing in your browser.
      </p>
    </Scene>
  );
}

// MARK: Clipboard

type Pasted = Clip & { key: number };

export function ClipboardScene() {
  const ref = useRef<HTMLElement>(null);
  const [pasted, setPasted] = useState<Pasted[]>([]);
  const [held, setHeld] = useState(false);
  const count = useRef(0);
  const scripted = useRef(false);

  const centered = useScene(
    ref,
    async (signal) => {
      setPasted([]);
      await wait(700, signal);
      for (const id of ["reply", "photo", "link"]) {
        const letter = centerOf("[data-letter]");
        if (letter && pointer.shown.get() < 0.5) showPointer(letter.x + 60, letter.y + 40);
        set({ sceneTab: "clipboard" });
        await wait(750, signal);
        if (!(await movePointerTo(`[data-clip="${id}"]`, signal))) return void (await wait(1500, signal));
        set({ clip: id });
        await wait(320, signal);
        await press(signal);
        scripted.current = true;
        takeClip(clips.find((c) => c.id === id)!);
        scripted.current = false;
        await wait(900, signal);
        const back = centerOf("[data-letter]");
        if (back) await movePointer(back.x + 90, back.y + 60, signal);
        await wait(700, signal);
      }
      hidePointer();
      await wait(2600, signal);
    },
    { opens: "clipboard", still: { sceneTab: "clipboard" }, held },
  );

  useEffect(() => {
    if (!centered) {
      setHeld(false);
      return;
    }
    onPaste((clip) => {
      if (!scripted.current) setHeld(true);
      setPasted((list) => [...list, { ...clip, key: ++count.current }].slice(-4));
    });
    return () => onPaste(null);
  }, [centered]);

  return (
    <Scene
      id="clipboard"
      time="sunset"
      stage={ref}
      title="Click it once and it’s pasted"
      prop={
        <Window title="New message" className="letter" data-letter>
          <p className="letter-to">
            <span>To</span> Maya
          </p>
          <div className="letter-body">
            <p>Hi Maya, good talking today.</p>
            <AnimatePresence initial={false}>
              {pasted.map((clip) => (
                <motion.div key={clip.key} className="pasted" initial={{ backgroundColor: "rgba(80,150,255,.42)" }} animate={{ backgroundColor: "rgba(80,150,255,0)" }} transition={{ duration: 1.1, delay: 0.25 }}>
                  {clip.kind === "image" ? <img src="/wallpaper/sunset-small.webp" alt="The pasted screenshot" /> : clip.text}
                </motion.div>
              ))}
            </AnimatePresence>
            <span className="caret" aria-hidden="true" />
          </div>
        </Window>
      }
    >
      <p>
        Turn on clipboard history and GoldenNotch keeps the text, links, pictures, files and colors you copy. Click one and it lands in the app
        you were using. Hold Shift to paste plain text, or Command to only copy.
      </p>
      <p className="try">Open the notch and click something. It goes in the message.</p>
    </Scene>
  );
}

function Window({ title, className, children, ...rest }: { title: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  return (
    <div className={`window ${className ?? ""}`} {...rest}>
      <div className="window-bar">
        <i />
        <i />
        <i />
        <span>{title}</span>
      </div>
      {children}
    </div>
  );
}

// MARK: Shelf

const desk: (ShelfFile & { x: number; y: number })[] = [
  { id: "d1", name: "dunes.png", kind: "image", x: 14, y: 6 },
  { id: "d2", name: "Pitch deck.key", kind: "key", x: 58, y: 0 },
  { id: "d3", name: "contract.pdf", kind: "pdf", x: 34, y: 50 },
  { id: "d4", name: "brand-photos.zip", kind: "zip", x: 76, y: 48 },
];

export function ShelfScene() {
  const ref = useRef<HTMLElement>(null);
  const [gone, setGone] = useState<string[]>([]);
  const [held, setHeld] = useState(false);

  const stash = useCallback((file: ShelfFile) => {
    setGone((list) => [...list, file.id]);
    set({ dropping: false, shelf: [...get().shelf.filter((f) => f.id !== file.id), { id: file.id, name: file.name, kind: file.kind }] });
  }, []);
  const putBack = useCallback(() => {
    setGone([]);
    set({ shelf: get().shelf.filter((f) => !desk.some((d) => d.id === f.id)) });
  }, []);

  // A file taken off the shelf goes back to the desktop.
  const shelf = useDemo((s) => s.shelf);
  useEffect(() => setGone((list) => (list.every((id) => shelf.some((f) => f.id === id)) ? list : list.filter((id) => shelf.some((f) => f.id === id)))), [shelf]);

  const centered = useScene(
    ref,
    async (signal) => {
      putBack();
      await wait(800, signal);
      for (const file of [desk[0], desk[2]]) {
        const icon = document.querySelector<HTMLElement>(`[data-desk="${file.id}"]`);
        const from = icon && centerOf(icon);
        if (!icon || !from) return void (await wait(1500, signal));
        if (pointer.shown.get() < 0.5) showPointer(from.x - 130, from.y + 110);
        await movePointer(from.x + 6, from.y + 4, signal);
        await press(signal);
        const follow = () => {
          icon.style.transform = `translate(${pointer.x.get() - from.x - 6}px, ${pointer.y.get() - from.y - 4}px) scale(.86)`;
          icon.style.zIndex = "5";
        };
        const stops = [pointer.x.on("change", follow), pointer.y.on("change", follow)];
        try {
          const top = centerOf("[data-notch]")!;
          const travel = movePointer(top.x, 120, signal, 1.15);
          await wait(620, signal);
          set({ sceneTab: "shelf", dropping: true });
          await travel;
          await wait(260, signal);
          stash(file);
        } finally {
          stops.forEach((stop) => stop());
          icon.style.transform = "";
          icon.style.zIndex = "";
        }
        await wait(1200, signal);
        set({ sceneTab: null });
        await wait(300, signal);
      }
      hidePointer();
      await wait(1800, signal);
    },
    { opens: "shelf", still: { sceneTab: "shelf" }, reset: putBack, held },
  );
  useEffect(() => {
    if (!centered) setHeld(false);
  }, [centered]);

  return (
    <Scene
      id="shelf"
      time="dusk"
      stage={ref}
      title="Park files in the notch"
      prop={
        <div className="desk">
          {desk.map((file) => (
            <DeskFile key={file.id} file={file} gone={gone.includes(file.id)} onTake={() => setHeld(true)} onDrop={() => stash(file)} />
          ))}
        </div>
      }
    >
      <p>
        Drag something onto the notch and it opens to hold it. Go to another window, another desktop, another meeting, then drag
        it out again. The first tile carries everything at once.
      </p>
      <p className="try">Drag one of these up there, or a file from your own desktop. It stays on this page.</p>
    </Scene>
  );
}

function overNotch(y: number, x: number): boolean {
  const box = document.querySelector("[data-notch]")?.getBoundingClientRect();
  return !!box && y < Math.max(110, box.bottom + 16) && x > box.left - 80 && x < box.right + 80;
}

function DeskFile({ file, gone, onTake, onDrop }: { file: (typeof desk)[number]; gone: boolean; onTake: () => void; onDrop: () => void }) {
  const x = useMotionValue(0);
  const y = useMotionValue(0);
  const [taken, setTaken] = useState(false);
  return (
    <motion.button
      type="button"
      className="desk-file"
      data-desk={file.id}
      aria-label={`Put ${file.name} on the shelf`}
      style={{ left: `${file.x}%`, top: `${file.y}%`, x, y, zIndex: taken ? 5 : undefined }}
      animate={{ opacity: gone ? 0 : 1, scale: gone ? 0.5 : 1 }}
      transition={{ duration: gone ? 0 : 0.3 }}
      disabled={gone}
      drag
      dragMomentum={false}
      onDragStart={() => {
        setTaken(true);
        onTake();
      }}
      onDrag={(_, info) => {
        const over = overNotch(info.point.y - window.scrollY, info.point.x);
        if (over !== get().dropping) set({ dropping: over, userTab: over ? "shelf" : null });
      }}
      onDragEnd={() => {
        setTaken(false);
        if (get().dropping) {
          onDrop();
          x.set(0);
          y.set(0);
          setTimeout(() => set({ userTab: null }), 1600);
        } else {
          animate(x, 0, { type: "spring", stiffness: 300, damping: 26 });
          animate(y, 0, { type: "spring", stiffness: 300, damping: 26 });
        }
      }}
      onKeyDown={(e) => {
        if (e.key !== "Enter" && e.key !== " ") return;
        e.preventDefault();
        onTake();
        onDrop();
        set({ userTab: "shelf" });
        setTimeout(() => set({ userTab: null }), 2200);
      }}
    >
      <FileIcon kind={file.kind} url={file.url} size={76} />
      <span>{file.name}</span>
    </motion.button>
  );
}

// MARK: Volume and brightness keys

type Key = { id: string; icon?: string; small: string; label: string };
const functionKeys: Key[] = [
  { id: "dim", icon: "sun", small: "F1", label: "Brightness down" },
  { id: "bright", icon: "sun", small: "F2", label: "Brightness up" },
  { id: "back", icon: "backward", small: "F7", label: "Previous song" },
  { id: "play", icon: "play", small: "F8", label: "Play or pause" },
  { id: "next", icon: "forward", small: "F9", label: "Next song" },
  { id: "mute", icon: "mute", small: "F10", label: "Mute" },
  { id: "quiet", icon: "speaker", small: "F11", label: "Volume down" },
  { id: "loud", icon: "speaker", small: "F12", label: "Volume up" },
];

export function KeysScene() {
  const ref = useRef<HTMLElement>(null);
  const [down, setDown] = useState<string | null>(null);
  const [held, setHeld] = useState(false);
  const loud = useRef(0.5);

  const hit = useCallback((id: string) => {
    const s = get();
    const step = (value: number, by: number, low: number) => Math.round(Math.min(1, Math.max(low, value + by)) * 100) / 100;
    if (id === "loud" || id === "quiet") {
      set({ volume: step(s.volume, id === "loud" ? 0.0625 * 2 : -0.0625 * 2, 0) });
      peek("volume", 1700);
    } else if (id === "mute") {
      if (s.volume > 0) loud.current = s.volume;
      set({ volume: s.volume > 0 ? 0 : loud.current });
      peek("volume", 1700);
    } else if (id === "dim" || id === "bright") {
      set({ brightness: step(s.brightness, id === "bright" ? 0.125 : -0.125, 0.25) });
      peek("brightness", 1700);
    } else if (id === "play") set({ playing: !s.playing });
    else {
      const by = id === "next" ? 1 : -1;
      set({ track: (s.track + by + 3) % 3, position: 12, playing: true });
      peek("track", 2200);
    }
  }, []);

  const centered = useScene(
    ref,
    async (signal) => {
      const tap = async (id: string, times: number) => {
        for (let i = 0; i < times; i++) {
          setDown(id);
          hit(id);
          await wait(130, signal);
          setDown(null);
          await wait(190, signal);
        }
      };
      set({ volume: 0.25, brightness: 1 });
      await wait(900, signal);
      await tap("loud", 5);
      await wait(1300, signal);
      await tap("quiet", 3);
      await wait(1500, signal);
      await tap("dim", 5);
      await wait(1100, signal);
      await tap("bright", 5);
      await wait(2600, signal);
    },
    {
      opens: "controls",
      still: { activity: "volume" },
      reset: () => {
        setDown(null);
        clearPeek();
        set({ brightness: 1, volume: 0.5 });
      },
      held,
    },
  );
  useEffect(() => {
    if (!centered) setHeld(false);
  }, [centered]);

  return (
    <Scene
      id="keys"
      time="dusk"
      stage={ref}
      className="keys-scene"
      title="No more big square in the middle"
      prop={
        <div className="keys">
          {functionKeys.map((key) => (
            <button
              key={key.id}
              type="button"
              aria-label={key.label}
              className={`key key-${key.id}${down === key.id ? " down" : ""}`}
              onPointerDown={() => {
                setHeld(true);
                hit(key.id);
              }}
              onKeyDown={(e) => {
                if (e.key !== "Enter" && e.key !== " ") return;
                e.preventDefault();
                setHeld(true);
                hit(key.id);
              }}
            >
              <Glyph name={key.icon!} size="1em" />
              <small>{key.small}</small>
            </button>
          ))}
        </div>
      }
    >
      <p>
        Turn it on and the volume, brightness and keyboard light keys show their level beside the camera instead of covering what you’re looking
        at. Hold Option and Shift for smaller steps.
      </p>
      <p className="try">Press the keys. The brightness ones work on this page.</p>
    </Scene>
  );
}

// MARK: Snapping

export function SnapScene() {
  const ref = useRef<HTMLElement>(null);
  const [zone, setZone] = useState<number | null>(null);
  const [held, setHeld] = useState(false);
  const x = useMotionValue(0);
  const y = useMotionValue(0);
  const reduced = useReducedMotion();
  const narrow = useNarrow();
  const drag = useRef<{ x: number; y: number } | null>(null);

  const zoneAt = (px: number, py: number): number | null => {
    if (py > 150) return null;
    let best: number | null = null;
    document.querySelectorAll<HTMLElement>("[data-zone]").forEach((el) => {
      const box = el.getBoundingClientRect();
      if (px >= box.left - 4 && px <= box.right + 4) best = Number(el.dataset.zone);
    });
    return best;
  };
  const hold = (px: number, py: number) => {
    const near = py < (narrow ? 150 : 190);
    if (near && get().activity !== "snap") set({ activity: "snap" });
    if (!near && get().activity === "snap") set({ activity: null, zone: null });
    if (near) set({ zone: zoneAt(px, py) });
  };
  const letGo = () => {
    const to = get().zone;
    set({ activity: null, zone: null });
    animate(x, 0, { type: "spring", stiffness: 260, damping: 28 });
    animate(y, 0, { type: "spring", stiffness: 260, damping: 28 });
    if (to !== null) setZone(to);
  };

  const centered = useScene(
    ref,
    async (signal) => {
      setZone(null);
      await wait(900, signal);
      for (const target of [1, 5]) {
        const grip = centerOf("[data-grip]");
        const top = centerOf("[data-notch]");
        if (!grip || !top) return void (await wait(1500, signal));
        if (pointer.shown.get() < 0.5) showPointer(grip.x + 160, grip.y + 180);
        await movePointer(grip.x, grip.y, signal);
        await press(signal);
        setZone(null);
        const stops = [
          pointer.x.on("change", (v) => {
            x.set(v - grip.x);
            hold(v, pointer.y.get());
          }),
          pointer.y.on("change", (v) => y.set(v - grip.y)),
        ];
        try {
          await movePointer(top.x, 82, signal, 1.1);
          await wait(420, signal);
          const spot = centerOf(`[data-zone="${target}"]`);
          if (spot) await movePointer(spot.x, spot.y, signal, 0.6);
          await wait(420, signal);
        } finally {
          stops.forEach((stop) => stop());
          letGo();
        }
        await wait(1700, signal);
      }
      hidePointer();
      await wait(1400, signal);
    },
    {
      opens: "controls",
      still: { activity: "snap", zone: 1 },
      reset: () => {
        clearPeek();
        setZone(null);
        x.set(0);
        y.set(0);
      },
      held,
    },
  );
  useEffect(() => {
    if (!centered) setHeld(false);
  }, [centered]);

  const small = narrow ? { left: "7%", width: "86%", top: "31%", height: "69%" } : { left: "50%", width: "42%", top: "36%", height: "46%" };
  const place = zone === null ? small : { left: `${zones[zone][0] * 100}%`, width: `${zones[zone][1] * 100}%`, top: "0%", height: "100%" };

  return (
    <Scene
      id="snap"
      time="dusk"
      stage={ref}
      className="snap-scene"
      title="Drag a window up and pick its spot"
      prop={
        <div className="snap-area">
          <motion.div className="snap-window" style={{ x, y }} animate={place} initial={false} transition={reduced ? { duration: 0 } : { type: "spring", stiffness: 300, damping: 30 }}>
            <Window title="Trip notes" className="notes">
              <div
                className="grip"
                data-grip
                onPointerDown={(e: Press<HTMLDivElement>) => {
                  setHeld(true);
                  setZone(null);
                  e.currentTarget.setPointerCapture(e.pointerId);
                  drag.current = { x: e.clientX, y: e.clientY };
                }}
                onPointerMove={(e: Press<HTMLDivElement>) => {
                  if (!drag.current) return;
                  x.set(e.clientX - drag.current.x);
                  y.set(e.clientY - drag.current.y);
                  hold(e.clientX, e.clientY);
                }}
                onPointerUp={() => {
                  if (!drag.current) return;
                  drag.current = null;
                  letGo();
                }}
                onPointerCancel={() => {
                  drag.current = null;
                  letGo();
                }}
              />
              <div className="notes-body">
                <h3>Merzouga, three days</h3>
                <p>Camp is an hour in by camel. Leave the car in the village.</p>
                <p>Bring the wide lens, two batteries and a scarf for the wind.</p>
                <p>Best light on the big dune is the last forty minutes before sunset, then again at dawn.</p>
              </div>
            </Window>
          </motion.div>
        </div>
      }
    >
      <p>
        With window snapping on, eight layouts drop out of the notch when a window gets there: halves, thirds, two thirds or the whole screen.
        Control-Option shortcuts do the same from the keyboard.
      </p>
      <p className="try">Grab the notes by the title bar and take them to the top.</p>
    </Scene>
  );
}

// MARK: Coding agents

const build = ["Compiling GoldenNotch", "[412/412] Linking GoldenNotch", "Build complete! (38.21s)", "Created build/GoldenNotch.dmg"];

export function AgentsScene() {
  const ref = useRef<HTMLElement>(null);
  const asked = useDemo((s) => s.asked);
  const [lines, setLines] = useState(0);
  const centered = useScene(
    ref,
    async (signal) => {
      set({ asked: "waiting" });
      setLines(0);
      await wait(900, signal);
      set({ activity: "ask" });
      await wait(1700, signal);
      set({ activity: null, sceneTab: "agents" });
      const screen = centerOf("[data-terminal]");
      if (screen) showPointer(screen.x, screen.y);
      await wait(1500, signal);
      if (get().asked === "waiting") {
        if (await movePointerTo("[data-allow]", signal, 0.9)) {
          await wait(350, signal);
          await press(signal);
        }
        if (get().asked === "waiting") answer("allowed");
      }
      await wait(500, signal);
      hidePointer();
      await wait(6500, signal);
    },
    { opens: "agents", still: { sceneTab: "agents", asked: "waiting" }, reset: () => set({ asked: "waiting" }) },
  );

  useEffect(() => {
    if (asked !== "allowed") {
      setLines(0);
      return;
    }
    let n = 0;
    const tick = setInterval(() => {
      setLines(++n);
      if (n >= build.length) clearInterval(tick);
    }, 620);
    return () => clearInterval(tick);
  }, [asked]);

  return (
    <Scene
      id="agents"
      time="night"
      stage={ref}
      title="Answer your coding agent from anywhere"
      prop={
        <Window title="notch-shelf" className="terminal" data-terminal data-live={centered || undefined}>
          <pre>
            <span className="you">&gt; package the app so I can send it to Sam</span>
            {"\n\n"}I’ll build it for release and make the disk image.{"\n\n"}
            <b>Bash</b> swift build -c release &amp;&amp; ./scripts/make-dmg.sh{"\n"}
            {asked === "waiting" && <span className="waiting">Waiting for permission</span>}
            {asked === "denied" && <span className="denied">You said no. What should I do instead?</span>}
            {asked === "allowed" && build.slice(0, lines).map((line, i) => <span key={line} className={i >= 2 ? "good" : ""}>{line + "\n"}</span>)}
          </pre>
        </Window>
      }
    >
      <p>
        Connect Claude Code, and when it needs a yes the command shows up in the notch with Allow Once and Deny, whatever app you’re in. Your
        Claude and Codex usage is there too, so you see a limit coming.
      </p>
      <p className="try">You can press the buttons yourself.</p>
    </Scene>
  );
}

// MARK: Buddy

type Point = [number, number];

export function BuddyScene() {
  const ref = useRef<HTMLElement>(null);
  const view = useRef<HTMLDivElement>(null);
  const [path, setPath] = useState<Point[]>([]);
  const [held, setHeld] = useState(false);
  const [done, setDone] = useState(false);
  const drawing = useRef(false);
  const later = useRef<ReturnType<typeof setTimeout>[]>([]);

  const ask = useCallback((about: "sky" | "sand") => {
    later.current.forEach(clearTimeout);
    setDone(true);
    set({ buddy: { about, step: "looking" }, sceneTab: "buddy", activity: null });
    later.current = [setTimeout(() => set({ buddy: { about, step: "answered" } }), 1300)];
  }, []);

  const centered = useScene(
    ref,
    async (signal) => {
      setPath([]);
      setDone(false);
      set({ sceneTab: null });
      await wait(900, signal);
      const box = view.current?.getBoundingClientRect();
      if (!box) return void (await wait(1500, signal));
      for (const about of ["sky", "sand"] as const) {
        // The Milky Way sits right of the middle of the sky; the ripples are in the near dunes.
        const small = box.width < 960;
        const cx = box.width * (small ? 0.62 : about === "sky" ? 0.7 : 0.66);
        const cy = box.height * (about === "sky" ? (small ? 0.35 : 0.37) : small ? 0.88 : 0.8);
        const rx = small ? Math.min(box.width * 0.26, 180) : Math.min(box.width * 0.13, 190);
        const ry = small ? box.height * 0.07 : Math.min(box.height * 0.13, 120);
        const at = (t: number): Point => {
          const a = -2.3 + t * (Math.PI * 2 + 0.35);
          const wobble = 1 + 0.05 * Math.sin(a * 2 + 1) + t * 0.04;
          return [cx + Math.cos(a) * rx * wobble, cy + Math.sin(a) * ry * wobble];
        };
        const [sx, sy] = at(0);
        if (pointer.shown.get() < 0.5) showPointer(sx - 120, sy + 90);
        setPath([]);
        setDone(false);
        await movePointer(sx, sy, signal);
        await press(signal);
        for (let i = 0; i <= 46; i++) {
          const [px, py] = at(i / 46);
          pointer.x.set(px);
          pointer.y.set(py);
          setPath((list) => [...list, [px, py]]);
          await wait(18, signal);
        }
        await wait(250, signal);
        ask(about);
        await movePointer(sx + 40, sy + 120, signal);
        await wait(7200, signal);
        set({ sceneTab: null });
        await wait(600, signal);
      }
    },
    {
      still: { sceneTab: "buddy", buddy: { about: "sky", step: "answered" } },
      reset: () => {
        later.current.forEach(clearTimeout);
        setPath([]);
        setDone(false);
      },
      held,
    },
  );
  useEffect(() => {
    if (!centered) setHeld(false);
  }, [centered]);

  const spot = (e: Press<HTMLDivElement>): Point => {
    const box = e.currentTarget.getBoundingClientRect();
    return [e.clientX - box.left, e.clientY - box.top];
  };

  return (
    <section id="buddy" ref={ref} className="scene buddy-scene" data-time="night" aria-labelledby="buddy-title">
      <div
        className="scene-view"
        ref={view}
        onPointerDown={(e) => {
          if (e.pointerType === "touch" || (e.target as Element).closest("a, button")) return;
          setHeld(true);
          setDone(false);
          drawing.current = true;
          e.currentTarget.setPointerCapture(e.pointerId);
          setPath([spot(e)]);
        }}
        onPointerMove={(e) => {
          if (!drawing.current) return;
          // Read now: React lets go of the event before it gets to the update.
          const point = spot(e);
          setPath((list) => [...list, point]);
        }}
        onPointerUp={(e) => {
          if (!drawing.current) return;
          drawing.current = false;
          if (path.length < 8) return setPath([]);
          const middle = path.reduce((sum, p) => sum + p[1], 0) / path.length;
          ask(middle < e.currentTarget.clientHeight * 0.55 ? "sky" : "sand");
        }}
      >
        <svg className={`lasso${done ? " done" : ""}`} aria-hidden="true">
          <path d={smooth(path)} />
        </svg>
        <div className="scene-text">
          <h2 id="buddy-title">Circle anything and ask</h2>
          <p>
            Hold three keys, draw around what you mean, and Buddy answers in the notch. Or say what you want done: it clicks and types with its own
            pointer, waits when you touch the mouse, and asks before it sends anything. Buddy is Claude with your own API key, off until you turn it on.
          </p>
          <p className="try with-mouse">Draw around the sky or the sand with your mouse.</p>
        </div>
      </div>
    </section>
  );
}

function smooth(points: Point[]): string {
  if (points.length < 2) return "";
  let d = `M${points[0][0].toFixed(1)} ${points[0][1].toFixed(1)}`;
  for (let i = 1; i < points.length - 1; i++) {
    const mx = (points[i][0] + points[i + 1][0]) / 2;
    const my = (points[i][1] + points[i + 1][1]) / 2;
    d += `Q${points[i][0].toFixed(1)} ${points[i][1].toFixed(1)} ${mx.toFixed(1)} ${my.toFixed(1)}`;
  }
  return d;
}

// MARK: Everything the closed notch says

const says: [Activity, string][] = [
  ["airpods", "Your AirPods connect"],
  ["track", "the song changes"],
  ["meeting", "a call is about to start"],
  ["timer", "a timer is running"],
  ["charging", "you plug in"],
  ["download", "a download is on its way"],
  ["downloaded", "then it’s done"],
  ["focus", "Focus turns on"],
  ["recording", "your screen is being recorded"],
  ["caps", "Caps Lock is on"],
];

export function GlanceScene() {
  const ref = useRef<HTMLElement>(null);
  const [at, setAt] = useState<Activity | null>(null);
  const [held, setHeld] = useState(false);
  const show = useCallback((activity: Activity, ms: number) => {
    setAt(activity);
    if (activity === "timer") set({ timer: 17 * 60 + 42 });
    peek(activity, ms);
  }, []);
  const centered = useScene(
    ref,
    async (signal) => {
      await wait(700, signal);
      for (const [activity] of says) {
        show(activity, 2300);
        await wait(2300, signal);
      }
      setAt(null);
      await wait(1600, signal);
    },
    { still: { activity: "airpods" }, reset: () => setAt(null), held },
  );
  useEffect(() => {
    if (!centered) setHeld(false);
  }, [centered]);
  return (
    <section id="glance" ref={ref} className="scene glance-scene" data-time="night" aria-labelledby="glance-title">
      <div className="scene-view">
        <h2 id="glance-title">It tells you when</h2>
        <p
          className="says"
          onPointerLeave={(e) => {
            if (e.pointerType !== "mouse") return;
            setAt(null);
            clearPeek();
          }}
        >
          {says.map(([activity, text], i) => (
            <span key={activity}>
              <button
                type="button"
                className={at === activity ? "on" : ""}
                onPointerEnter={(e) => {
                  if (e.pointerType !== "mouse") return;
                  setHeld(true);
                  show(activity, 60_000);
                }}
                onClick={() => {
                  setHeld(true);
                  show(activity, 4000);
                }}
                onFocus={(e) => {
                  if (!e.currentTarget.matches(":focus-visible")) return;
                  setHeld(true);
                  show(activity, 4000);
                }}
              >
                {text}
                {i < says.length - 1 ? "," : "."}
              </button>{" "}
            </span>
          ))}
        </p>
        <p className="try">Pick one and look up. You choose which ones you want.</p>
      </div>
    </section>
  );
}

