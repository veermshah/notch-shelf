"use client";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { closedLook } from "./Closed";
import { Panel, panelWidth } from "./Panels";
import { get, set, tracks, useDemo, type Tab } from "./store";

// The notch: one black shape that grows out of the camera housing. Its size is a spring, like the
// app's. Hover, click or focus opens it; leaving closes it again.

const spring = { type: "spring", stiffness: 420, damping: 31, mass: 0.9 } as const;
const quick = { duration: 0 } as const;

export function useNarrow(): boolean {
  const [narrow, setNarrow] = useState(false);
  useEffect(() => {
    const query = window.matchMedia("(max-width: 760px)");
    const update = () => setNarrow(query.matches);
    update();
    query.addEventListener("change", update);
    return () => query.removeEventListener("change", update);
  }, []);
  return narrow;
}

export default function Notch({ room }: { room: number }) {
  const narrow = useNarrow();
  const reduced = useReducedMotion();
  const sceneTab = useDemo((s) => s.sceneTab);
  const userTab = useDemo((s) => s.userTab);
  const awake = useDemo((s) => s.awakeScreen);
  const activity = useDemo((s) => s.activity ?? (s.playing ? "music" : s.timerRunning ? "timer" : null));
  const tab: Tab | null = userTab ?? sceneTab;

  const camera = narrow ? 104 : 196;
  const closedHeight = narrow ? 32 : 36;
  const look = closedLook(activity, narrow);
  const panel = Math.min(panelWidth[tab ?? "home"], room - 16);

  // The open panel is as tall as what's in it.
  const inside = useRef<HTMLDivElement>(null);
  const [tall, setTall] = useState(220);
  useLayoutEffect(() => {
    const element = inside.current;
    if (!element) return;
    const measure = () => setTall(element.offsetHeight);
    measure();
    const watcher = new ResizeObserver(measure);
    watcher.observe(element);
    return () => watcher.disconnect();
  }, [tab !== null]); // eslint-disable-line react-hooks/exhaustive-deps

  const wings = look ? camera + look.wing * 2 : camera;
  const width = tab ? panel : awake ? Math.min(Math.max(wings, look?.line ? look.lineWidth ?? 0 : 0), room - 16) : camera;
  const height = tab ? tall : closedHeight + (awake && look?.line ? (activity === "snap" ? 62 : 32) : 0);

  // Opening and closing, for a mouse: a short rest opens it, and it waits a moment before closing.
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => {
    if (userTab) set({ rest: userTab });
  }, [userTab]);
  const opening = useRef(false);
  const open = useCallback((after: number) => {
    clearTimeout(timer.current);
    opening.current = true;
    timer.current = setTimeout(() => {
      opening.current = false;
      const now = get();
      const next = now.sceneTab ?? (now.activity === "ask" ? "agents" : now.activity === "timer" ? "timer" : now.activity === "volume" ? "controls" : now.rest);
      set({ userTab: next === "buddy" ? "home" : next });
    }, after);
  }, []);
  const close = useCallback((after: number) => {
    clearTimeout(timer.current);
    opening.current = false;
    timer.current = setTimeout(() => set({ userTab: null }), after);
  }, []);
  useEffect(() => () => clearTimeout(timer.current), []);

  const shell = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!userTab) return;
    const outside = (e: PointerEvent) => {
      if (!shell.current?.contains(e.target as Node)) close(0);
    };
    const escape = (e: KeyboardEvent) => {
      if (e.key === "Escape") close(0);
    };
    document.addEventListener("pointerdown", outside);
    document.addEventListener("keydown", escape);
    return () => {
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("keydown", escape);
    };
  }, [userTab, close]);

  return (
    <motion.div
      ref={shell}
      className={`notch${tab ? " open" : ""}`}
      style={{ x: "-50%" }}
      initial={false}
      animate={{ width, height, borderBottomLeftRadius: tab ? 28 : look?.line ? 20 : 12, borderBottomRightRadius: tab ? 28 : look?.line ? 20 : 12 }}
      transition={reduced ? quick : spring}
      data-notch
      // Only a mouse that moves counts: the notch also opens by itself, sometimes under a resting one.
      onPointerMove={(e) => {
        if (e.pointerType !== "mouse" || !awake) return;
        if (!inside.current || !userTab) {
          if (!opening.current) open(90);
        } else clearTimeout(timer.current);
      }}
      onPointerLeave={(e) => {
        if (e.pointerType === "mouse") close(420);
      }}
    >
      <span className="flare left" aria-hidden="true" />
      <span className="flare right" aria-hidden="true" />
      <AnimatePresence initial={false}>
        {!tab && awake && look && (
          <motion.div
            key={activity}
            className="closed"
            initial={{ opacity: 0, filter: "blur(8px)" }}
            animate={{ opacity: 1, filter: "blur(0px)" }}
            exit={{ opacity: 0, filter: "blur(8px)", transition: { duration: 0.12 } }}
            transition={{ duration: 0.24, delay: 0.06 }}
          >
            <div className="closed-row" style={{ height: closedHeight }}>
              <span className="closed-left">{look.left}</span>
              <span className="closed-right">{look.right}</span>
            </div>
            {look.line}
          </motion.div>
        )}
      </AnimatePresence>
      {!tab && (
        <button type="button" className="notch-button" aria-expanded={false} aria-label="Open the notch" onClick={() => open(0)} />
      )}
      {tab && (
        <motion.div
          ref={inside}
          className="panel"
          style={{ width: panel }}
          initial={reduced ? false : { opacity: 0, scale: 0.94, filter: "blur(10px)" }}
          animate={{ opacity: 1, scale: 1, filter: "blur(0px)" }}
          transition={{ duration: 0.28 }}
        >
          <Panel tab={tab} />
        </motion.div>
      )}
      <span className="camera" aria-hidden="true" style={{ top: closedHeight / 2 }} />
    </motion.div>
  );
}

/** Keeps the song and the timer moving. One clock for the page. */
export function Ticker() {
  const playing = useDemo((s) => s.playing && !s.paused);
  const timing = useDemo((s) => s.timerRunning);
  useEffect(() => {
    if (!playing && !timing) return;
    const tick = setInterval(() => {
      const s = get();
      if (document.hidden) return;
      const patch: Parameters<typeof set>[0] = {};
      if (playing) {
        const next = s.position + 0.5;
        // The first song goes back to where its lyrics start.
        if (s.track === 0 && next > 104) patch.position = 63;
        else if (next >= tracks[s.track].length) Object.assign(patch, { track: (s.track + 1) % tracks.length, position: 0 });
        else patch.position = next;
      }
      if (timing) {
        if (s.timer <= 0) patch.timerRunning = false;
        else patch.timer = s.timer - 0.5;
      }
      set(patch);
    }, 500);
    return () => clearInterval(tick);
  }, [playing, timing]);
  return null;
}

