"use client";

import { useSyncExternalStore } from "react";

// The working notch on this page. One small store, so the laptop's notch in the hero and the
// notch at the top of the page always show the same thing.

export type Tab = "home" | "shelf" | "music" | "calendar" | "clipboard" | "timer" | "controls" | "agents" | "buddy";

export type Activity =
  | "music" | "track" | "lyric" | "volume" | "brightness" | "timer" | "airpods" | "charging" | "download"
  | "downloaded" | "focus" | "recording" | "meeting" | "ask" | "allowed" | "denied" | "snap" | "buddy" | "caps" | "copied";

export type ShelfFile = { id: string; name: string; kind: "image" | "pdf" | "key" | "text" | "zip" | "other"; url?: string };

export type Clip = { id: string; text: string; from: string; kind: "text" | "link" | "image" | "color" | "code" };

export const tracks = [
  { title: "Midnight Static", artist: "Harbor Lights", length: 214, art: 0, tint: "#ff7389" },
  { title: "Paper Lanterns", artist: "Slow Ferry", length: 188, art: 1, tint: "#5fd0c5" },
  { title: "Orchard Road", artist: "June & the Tides", length: 241, art: 2, tint: "#ffc42e" },
];

export const lyrics: { at: number; text: string }[] = [
  { at: 64, text: "Static on the radio, the city's half asleep" },
  { at: 69, text: "I keep your frequency, the one I couldn't keep" },
  { at: 74, text: "Midnight on the overpass, the signal coming through" },
  { at: 79, text: "Every song is someone else, and every one is you" },
  { at: 84, text: "So turn it up, turn it up" },
  { at: 88, text: "Let the harbor lights come in" },
  { at: 92, text: "We were only ever noise until the chorus" },
  { at: 97, text: "And the chorus is where we begin" },
  { at: 103, text: "" },
];

export const clips: Clip[] = [
  { id: "reply", text: "I'll send the signed contract by Friday.", from: "Mail", kind: "text" },
  { id: "photo", text: "Image, 1440 by 900", from: "Screenshot", kind: "image" },
  { id: "link", text: "https://goldennotch.veermickey.com", from: "Safari", kind: "link" },
  { id: "color", text: "#FFC42E", from: "Figma", kind: "color" },
  { id: "git", text: "git push -u origin release", from: "Terminal", kind: "code" },
];

const files: ShelfFile[] = [
  { id: "a", name: "Q4 roadmap.pdf", kind: "pdf" },
  { id: "b", name: "invoice-1142.pdf", kind: "pdf" },
  { id: "c", name: "notes.md", kind: "text" },
];

export type State = {
  /** The laptop's screen fills the page, so the page's own notch takes over. */
  docked: boolean;
  /** What a scene, or the visitor, has open. The visitor wins. */
  sceneTab: Tab | null;
  userTab: Tab | null;
  /** The section the notch opens on: what the scene on screen is about, then whatever the visitor looked at last. */
  rest: Tab;
  activity: Activity | null;
  playing: boolean;
  position: number;
  track: number;
  volume: number;
  brightness: number;
  shelf: ShelfFile[];
  dropping: boolean;
  /** The clipboard row a scene's pointer is on. */
  clip: string | null;
  asked: "waiting" | "allowed" | "denied";
  awake: boolean;
  timer: number;
  timerRunning: boolean;
  /** The visitor stopped the demos. */
  paused: boolean;
  /** The snap layout under the pointer while a window is held at the notch. */
  zone: number | null;
  /** What was circled, and how far Buddy has got with it. */
  buddy: { about: "sky" | "sand"; step: "looking" | "answered" };
  /** The laptop's lid is open and its screen is on. */
  awakeScreen: boolean;
};

const initial: State = {
  docked: false,
  sceneTab: null,
  userTab: null,
  rest: "home",
  activity: null,
  playing: true,
  position: 66,
  track: 0,
  volume: 0.5,
  brightness: 1,
  shelf: files,
  dropping: false,
  clip: null,
  asked: "waiting",
  awake: false,
  timer: 25 * 60,
  timerRunning: false,
  paused: false,
  zone: null,
  buddy: { about: "sky", step: "looking" },
  awakeScreen: false,
};

let state = initial;
const listeners = new Set<() => void>();

export function get(): State {
  return state;
}

export function set(patch: Partial<State>) {
  let changed = false;
  for (const key of Object.keys(patch) as (keyof State)[]) if (state[key] !== patch[key]) changed = true;
  if (!changed) return;
  state = { ...state, ...patch };
  listeners.forEach((l) => l());
}

function subscribe(l: () => void) {
  listeners.add(l);
  return () => void listeners.delete(l);
}

export function useDemo<T>(pick: (s: State) => T): T {
  return useSyncExternalStore(subscribe, () => pick(state), () => pick(initial));
}

let peekTimer: ReturnType<typeof setTimeout> | undefined;

/** Shows something in the closed notch for a moment, like the app does. */
export function peek(activity: Activity, ms = 2600) {
  clearTimeout(peekTimer);
  set({ activity });
  peekTimer = setTimeout(() => {
    if (state.activity === activity) set({ activity: null });
  }, ms);
}

export function clearPeek() {
  clearTimeout(peekTimer);
  set({ activity: null });
}

export function skip(by: number) {
  const track = (state.track + by + tracks.length) % tracks.length;
  set({ track, position: track === 0 ? 62 : 12, playing: true });
}

/** What a click on a clipboard row does. A scene with a document open pastes into it. */
let paste: ((clip: Clip) => void) | null = null;
export function onPaste(handler: ((clip: Clip) => void) | null) {
  paste = handler;
}
export function pasteClip(clip: Clip): boolean {
  if (!paste) return false;
  paste(clip);
  return true;
}

export function lyricAt(position: number): number {
  let index = -1;
  for (let i = 0; i < lyrics.length; i++) if (lyrics[i].at <= position) index = i;
  return index;
}

export function clock(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
}

export function fileKind(name: string): ShelfFile["kind"] {
  const ext = name.split(".").pop()?.toLowerCase() ?? "";
  if (["png", "jpg", "jpeg", "heic", "gif", "webp", "svg"].includes(ext)) return "image";
  if (ext === "pdf") return "pdf";
  if (["key", "ppt", "pptx"].includes(ext)) return "key";
  if (["md", "txt", "doc", "docx", "pages", "rtf"].includes(ext)) return "text";
  if (["zip", "dmg", "gz"].includes(ext)) return "zip";
  return "other";
}
