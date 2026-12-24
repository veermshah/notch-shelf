"use client";

import { animate, motion, useMotionTemplate, useMotionValue, useMotionValueEvent, useReducedMotion, useScroll, useSpring, useTransform } from "motion/react";
import { useEffect, useLayoutEffect, useState } from "react";
import { APP_NAME, DOWNLOAD_URL } from "../brand";
import { Glyph } from "./glyphs";
import Notch, { Ticker, useNarrow } from "./Notch";
import { pointer } from "./pointer";
import { fileKind, get, peek, set, useDemo } from "./store";

// The MacBook and the desktop on its screen. The page starts with the laptop standing in the dunes;
// scrolling moves in until its screen is the window, and from then on its desktop, menu bar and notch
// are the page's own. Two fixed layers, one behind the page's text and one in front, share the same
// movement: the hardware and wallpaper in the back, the menu bar and notch in the front.

type Shape = { vw: number; vh: number; w: number; h: number; rest: number; x: number; y: number };

const ASPECT = 1.547; // a 14-inch MacBook Pro's screen
const useLayout = typeof window === "undefined" ? useEffect : useLayoutEffect;

function shapeFor(vw: number, vh: number): Shape {
  // The screen's size when it fills the window.
  const w = Math.max(vw, vh * ASPECT);
  const h = w / ASPECT;
  if (vw < 960) {
    const small = Math.min(vw * 0.79, 620, vh * 0.36 * ASPECT);
    return { vw, vh, w, h, rest: small / w, x: (vw - small) / 2, y: Math.max(vh * 0.5, vh - small / ASPECT - small * 0.27) };
  }
  const small = Math.min(vw * 0.5, vh * 0.95, 1040);
  return { vw, vh, w, h, rest: small / w, x: vw - small - Math.max(vw * 0.075, (vw - 1660) / 2), y: vh * 0.47 - small / ASPECT / 2 };
}

export type Time = "day" | "sunset" | "dusk" | "night";
const times: Time[] = ["day", "sunset", "dusk", "night"];

export default function Stage() {
  const reduced = useReducedMotion() ?? false;
  const narrow = useNarrow();
  const [shape, setShape] = useState<Shape | null>(null);
  const docked = useDemo((s) => s.docked);
  const awake = useDemo((s) => s.awakeScreen);
  const time = useTime();

  useLayout(() => {
    let width = 0;
    const measure = () => {
      const vw = document.documentElement.clientWidth;
      // Phones change their height as the address bar slides away; only a new width counts there.
      if (vw === width && matchMedia("(pointer: coarse)").matches) return;
      width = vw;
      setShape(shapeFor(vw, window.innerHeight));
    };
    measure();
    window.addEventListener("resize", measure);
    return () => window.removeEventListener("resize", measure);
  }, []);

  // How far in: 0 is the laptop, 1 is its screen filling the window.
  const { scrollY } = useScroll();
  const depth = useTransform(scrollY, (y) => {
    if (!shape) return 0;
    const t = Math.min(1, Math.max(0, y / (shape.vh * 1.15)));
    if (reduced) return t > 0.5 ? 1 : 0;
    return t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2;
  });
  useMotionValueEvent(depth, "change", (d) => set({ docked: d > 0.985 }));
  useEffect(() => set({ docked: depth.get() > 0.985 }), [depth, shape]);

  const scale = useTransform(depth, (d) => (shape ? shape.rest * (1 / shape.rest) ** d : 1));
  const along = useTransform(scale, (s) => (shape ? (s - shape.rest) / (1 - shape.rest || 1) : 1));
  const x = useTransform(along, (a) => (shape ? shape.x + ((shape.vw - shape.w) / 2 - shape.x) * a : 0));
  const y = useTransform(along, (a) => (shape ? shape.y * (1 - a) : 0));

  // The laptop turns a little toward the pointer while it's a laptop.
  const lookX = useSpring(0, { stiffness: 60, damping: 18 });
  const lookY = useSpring(0, { stiffness: 60, damping: 18 });
  const still = useTransform(along, (a) => Math.max(0, 1 - a * 2.2));
  const rotateY = useTransform([lookX, still], ([l, s]: number[]) => (l * 5 - (shape && shape.vw < 960 ? 2 : 5)) * s);
  const rotateX = useTransform([lookY, still], ([l, s]: number[]) => (l * -2.5 + 3) * s);
  useEffect(() => {
    if (reduced || matchMedia("(pointer: coarse)").matches) return;
    const move = (e: PointerEvent) => {
      if (get().docked) return;
      lookX.set((e.clientX / window.innerWidth) * 2 - 1);
      lookY.set((e.clientY / window.innerHeight) * 2 - 1);
    };
    window.addEventListener("pointermove", move);
    return () => window.removeEventListener("pointermove", move);
  }, [reduced, lookX, lookY]);

  // The lid opens once, when the page does.
  const lid = useMotionValue(-88);
  const ready = shape !== null;
  useEffect(() => {
    if (!ready) return;
    const wake = () => {
      set({ awakeScreen: true });
      if (!get().docked && !reduced) setTimeout(() => peek("track", 2600), 700);
    };
    if (reduced || get().docked) {
      lid.set(0);
      wake();
      return;
    }
    const run = animate(lid, 0, { duration: 1.5, delay: 0.25, ease: [0.3, 0.05, 0.12, 1] });
    const timer = setTimeout(wake, 1250);
    return () => {
      run.stop();
      clearTimeout(timer);
    };
  }, [ready]); // eslint-disable-line react-hooks/exhaustive-deps

  useFileDrops();

  // The page's own download shows up in its notch, like any other.
  useEffect(() => {
    const click = (e: MouseEvent) => {
      if ((e.target as Element).closest?.("a[download]")) peek("download", 5200);
    };
    document.addEventListener("click", click);
    return () => document.removeEventListener("click", click);
  }, []);

  // On a phone the notch would be tiny on the laptop, so it's drawn larger there until it's the page's.
  const grow = useTransform(scale, (s) => (shape && shape.vw < 960 ? Math.min(1 / s, 1 + (0.42 / shape.rest - 1) * Math.max(0, 1 - (s - shape.rest) / (1 - shape.rest))) : 1));

  // Opened on the laptop, the panel comes out bigger than the laptop would show it, so it can be read.
  const open = useDemo((s) => (s.userTab ?? s.sceneTab) !== null);
  const pop = useSpring(1, { stiffness: 380, damping: 32 });
  useEffect(() => pop.set(open ? 1 : 0), [open, pop]);
  const notchScale = useTransform([grow, pop, scale], ([g, p, s]: number[]) => g * (1 + Math.max(0, p) * (Math.min(1 / s, 1.45) - 1) * (shape && shape.vw >= 960 ? 1 : 0)));

  const size = shape ? { width: shape.w, height: shape.h } : { width: 0, height: 0 };
  // Depth scales too, or the laptop would look stretched toward the viewer while it's small.
  const transform = useMotionTemplate`translate3d(${x}px, ${y}px, 0) scale3d(${scale}, ${scale}, ${scale})`;
  const rig = { transform, ...size, ["--u" as string]: `${(shape?.w ?? 0) / 100}px` };
  // The camera looks from a little above the middle of the laptop's screen.
  const eye = shape
    ? { ["--eye-x" as string]: `${shape.x + (shape.w * shape.rest) / 2}px`, ["--eye-y" as string]: `${shape.y - shape.h * shape.rest * 0.3}px`, ["--far" as string]: `${shape.w * shape.rest * 5.2}px` }
    : undefined;
  const tilt = { rotateX, rotateY };

  return (
    <>
      <Ticker />
      <div className={`stage back${docked ? " docked" : ""}${ready ? " ready" : ""}`} style={eye} aria-hidden="true">
        <div className="outdoors" />
        <motion.div className="rig" style={rig}>
          <motion.div className="tilt" style={tilt}>
            <div className="ground-shadow" />
            <Deck />
            <motion.div className="lid" style={{ rotateX: lid }}>
              <div className="lid-back" />
              <div className="lid-front">
                <div className={`screen${awake ? " awake" : ""}`}>
                  {times.map((t) => (
                    <img key={t} className={t === time ? "wall on" : "wall"} src={`/wallpaper/${t}.webp`} srcSet={`/wallpaper/${t}-small.webp 1200w, /wallpaper/${t}.webp 2400w`} sizes="(max-width: 760px) 300vw, 110vw" alt="" loading={t === "day" ? "eager" : "lazy"} />
                  ))}
                  <Dim />
                </div>
              </div>
            </motion.div>
          </motion.div>
        </motion.div>
        <div className={`scrim${time === "day" ? "" : " on"}${time === "night" ? " starry" : ""}`} />
        <div className={time === "day" ? "scrim middle on" : "scrim middle"} />
      </div>

      <div className={`stage front${docked ? " docked" : ""}${ready ? " ready" : ""}`} style={eye}>
        <motion.div className="rig" style={rig}>
          <motion.div className="tilt" style={tilt}>
            <motion.div className="lid" style={{ rotateX: lid }}>
              <div className={`chrome${awake ? " awake" : ""}`} style={shape ? { left: (shape.w - shape.vw) / 2, width: shape.vw } : undefined}>
                <MenuBar narrow={narrow} />
                <motion.div className="notch-place" style={{ scale: notchScale }}>
                  <Notch room={shape?.vw ?? 1200} />
                </motion.div>
              </div>
            </motion.div>
          </motion.div>
        </motion.div>
        <motion.div className="pointer" aria-hidden="true" style={{ x: pointer.x, y: pointer.y, opacity: pointer.shown, scale: pointer.pressed }}>
          <svg viewBox="0 0 24 32" width="22" height="30">
            <path d="M3 2v22.5l5.4-5 3.5 8.3 3.9-1.7-3.5-8.1h7.2z" fill="#000" stroke="#fff" strokeWidth="1.8" strokeLinejoin="round" />
          </svg>
        </motion.div>
      </div>
    </>
  );
}

function Dim() {
  const brightness = useDemo((s) => s.brightness);
  return <div className="dim" style={{ opacity: (1 - brightness) * 0.8 }} />;
}

/** The time of day belongs to the section in the middle of the window. */
function useTime(): Time {
  const [time, setTime] = useState<Time>("day");
  useEffect(() => {
    const sections = document.querySelectorAll<HTMLElement>("[data-time]");
    const watcher = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) if (entry.isIntersecting) setTime((entry.target as HTMLElement).dataset.time as Time);
      },
      { rootMargin: "-45% 0px -54.9% 0px" },
    );
    sections.forEach((s) => watcher.observe(s));
    return () => watcher.disconnect();
  }, []);
  return time;
}

/** Files dragged in from the visitor's own desktop go on the shelf. They never leave this page. */
function useFileDrops() {
  useEffect(() => {
    let inside = 0;
    const hasFiles = (e: DragEvent) => e.dataTransfer?.types.includes("Files") ?? false;
    const enter = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      inside++;
      set({ userTab: "shelf", dropping: true });
    };
    const over = (e: DragEvent) => {
      if (hasFiles(e)) e.preventDefault();
    };
    const leave = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      inside = Math.max(0, inside - 1);
      if (inside === 0) set({ userTab: null, dropping: false });
    };
    const drop = (e: DragEvent) => {
      if (!hasFiles(e)) return;
      e.preventDefault();
      inside = 0;
      const added = [...(e.dataTransfer?.files ?? [])].slice(0, 5).map((file, i) => {
        const kind = fileKind(file.name);
        return { id: `${Date.now()}-${i}`, name: file.name, kind, url: kind === "image" ? URL.createObjectURL(file) : undefined };
      });
      set({ dropping: false, shelf: [...get().shelf, ...added] });
      setTimeout(() => set({ userTab: null }), 2600);
    };
    window.addEventListener("dragenter", enter);
    window.addEventListener("dragover", over);
    window.addEventListener("dragleave", leave);
    window.addEventListener("drop", drop);
    return () => {
      window.removeEventListener("dragenter", enter);
      window.removeEventListener("dragover", over);
      window.removeEventListener("dragleave", leave);
      window.removeEventListener("drop", drop);
    };
  }, []);
}

function MenuBar({ narrow }: { narrow: boolean }) {
  const paused = useDemo((s) => s.paused);
  const docked = useDemo((s) => s.docked);
  const open = useDemo((s) => (s.userTab ?? s.sceneTab) !== null);
  const [now, setNow] = useState<Date | null>(null);
  useEffect(() => {
    setNow(new Date());
    const tick = setInterval(() => setNow(new Date()), 5000);
    return () => clearInterval(tick);
  }, []);
  const off = docked ? undefined : -1;
  const does = paused ? "Play the demos" : "Pause the demos";
  const pause = (
    <button type="button" onClick={() => set({ paused: !paused })} tabIndex={off} title={does} aria-label={does}>
      <Glyph name={paused ? "play" : "pause"} size={13} />
    </button>
  );
  return (
    <div className={open ? "menubar covered" : "menubar"}>
      <nav aria-label="Page">
        <a href="#top" className="menubar-app" tabIndex={off}>
          <Glyph name="apple" size={16} />
          <b>{APP_NAME}</b>
        </a>
        {narrow && pause}
        {!narrow && (
          <>
            <a href="#features" tabIndex={off}>Features</a>
            <a href="#privacy" tabIndex={off}>Privacy</a>
            <a href="#install" className="roomy" tabIndex={off}>Install</a>
            <a href="#questions" className="roomy" tabIndex={off}>Questions</a>
          </>
        )}
      </nav>
      <div className="menubar-right">
        {!narrow && pause}
        {!narrow && (
          <>
            <Glyph name="wifi" size={16} />
            <span className="menubar-battery" aria-hidden="true">
              <i />
            </span>
            <time suppressHydrationWarning>
              {now?.toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric" }).replace(",", "")} {now?.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" })}
            </time>
          </>
        )}
        <a href={DOWNLOAD_URL} download className="menubar-get" tabIndex={off}>
          Download
        </a>
      </div>
    </div>
  );
}

const rows: [string, number][][] = [
  [["esc", 1.5], ...Array.from({ length: 12 }, (_, i) => [`F${i + 1}`, 1] as [string, number]), ["", 1]],
  [..."`1234567890-=".split("").map((k) => [k, 1] as [string, number]), ["delete", 1.5]],
  [["tab", 1.5], ..."QWERTYUIOP[]\\".split("").map((k) => [k, 1] as [string, number])],
  [["caps lock", 1.75], ..."ASDFGHJKL;'".split("").map((k) => [k, 1] as [string, number]), ["return", 1.75]],
  [["shift", 2.25], ..."ZXCVBNM,./".split("").map((k) => [k, 1] as [string, number]), ["shift", 2.25]],
  [["fn", 1], ["control", 1], ["option", 1], ["command", 1.25], ["", 5], ["command", 1.25], ["option", 1], ["", 1], ["", 1], ["", 1]],
];

/** The lower half: keyboard, speakers and trackpad, lying flat toward the viewer. */
function Deck() {
  return (
    <div className="deck">
      <div className="hinge" />
      <div className="speaker left" />
      <div className="speaker right" />
      <div className="keyboard">
        {rows.map((row, r) => (
          <div key={r} className={r === 0 ? "key-row top" : "key-row"}>
            {row.map(([label, span], i) => (
              <span key={i} style={{ flexGrow: span, flexBasis: `${span * 10}px` }}>
                {label}
              </span>
            ))}
          </div>
        ))}
      </div>
      <div className="trackpad" />
      <div className="deck-front">
        <i />
      </div>
    </div>
  );
}
