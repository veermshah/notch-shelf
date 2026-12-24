"use client";

import { useReducedMotion } from "motion/react";
import { useEffect, useRef, useState, type RefObject } from "react";
import { hidePointer, Stopped } from "./pointer";
import { clearPeek, set, useDemo, type State, type Tab } from "./store";

/** True while the element is the one in the middle of the window. */
export function useCentered(ref: RefObject<HTMLElement | null>): boolean {
  const [centered, setCentered] = useState(false);
  useEffect(() => {
    if (!ref.current) return;
    const watcher = new IntersectionObserver(([entry]) => setCentered(entry.isIntersecting), { rootMargin: "-50% 0px -49.9% 0px" });
    watcher.observe(ref.current);
    return () => watcher.disconnect();
  }, [ref]);
  return centered;
}

/**
 * Runs a scene over and over while its section is in the middle of the window. It stops at once when
 * the visitor scrolls on, pauses the demos or takes over. With reduced motion only `still` applies:
 * the scene's end state, with nothing moving.
 */
export function useScene(
  ref: RefObject<HTMLElement | null>,
  play: (signal: AbortSignal) => Promise<void>,
  options: { opens?: Tab; still?: Partial<State>; reset?: () => void; held?: boolean } = {},
): boolean {
  const centered = useCentered(ref);
  const reduced = useReducedMotion();
  const paused = useDemo((s) => s.paused);
  const latest = useRef({ play, options });
  useEffect(() => {
    latest.current = { play, options };
  });
  const held = options.held ?? false;

  // A new scene starts with the notch closed, whatever was left open in the one before.
  const opens = options.opens ?? "home";
  useEffect(() => {
    if (centered) set({ userTab: null, rest: opens });
  }, [centered, opens]);

  useEffect(() => {
    if (!centered) return;
    const { still, reset } = latest.current.options;
    if (reduced || paused) {
      if (still) set(still);
      return () => {
        set({ sceneTab: null });
        reset?.();
      };
    }
    if (held) return;
    const stop = new AbortController();
    (async () => {
      try {
        while (!stop.signal.aborted) await latest.current.play(stop.signal);
      } catch (error) {
        if (!(error instanceof Stopped)) throw error;
      }
    })();
    return () => {
      stop.abort();
      hidePointer();
      clearPeek();
      set({ sceneTab: null, dropping: false, clip: null, zone: null });
      reset?.();
    };
  }, [centered, reduced, paused, held]);

  return centered;
}
