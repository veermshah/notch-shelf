"use client";

import type { ReactNode } from "react";
import { Art, ClaudeMark, Countdown, Glyph, Light } from "./glyphs";
import { clock, lyricAt, lyrics, tracks, useDemo, type Activity } from "./store";

// What the closed notch shows: something left of the camera, something right of it, and for some
// things a line underneath. `wing` is how far it grows on each side.

export type ClosedLook = { wing: number; left: ReactNode; right: ReactNode; line?: ReactNode; lineWidth?: number };

export function Bars({ playing = true, tint }: { playing?: boolean; tint: string }) {
  return (
    <span className={`bars${playing ? "" : " still"}`} style={{ color: tint }} aria-hidden="true">
      <i />
      <i />
      <i />
      <i />
    </span>
  );
}

export function Meter({ value, tint = "#fff", label }: { value: number; tint?: string; label?: string }) {
  return (
    <span className="meter">
      <span className="meter-track">
        <span className="meter-fill" style={{ transform: `scaleX(${value})`, background: tint }} />
      </span>
      <b>{label ?? Math.round(value * 100)}</b>
    </span>
  );
}

function Side({ children, tint }: { children: ReactNode; tint?: string }) {
  return (
    <span className="side-text" style={{ color: tint }}>
      {children}
    </span>
  );
}

function NowPlaying({ art = true }: { art?: boolean }) {
  const track = useDemo((s) => s.track);
  const playing = useDemo((s) => s.playing);
  if (art) return <Art index={track} className="closed-art" />;
  return <Bars playing={playing} tint={tracks[track].tint} />;
}

function TrackLine() {
  const track = tracks[useDemo((s) => s.track)];
  return (
    <span className="closed-line">
      <b>{track.title}</b>
      <span>{track.artist}</span>
    </span>
  );
}

function LyricLine() {
  const index = lyricAt(useDemo((s) => s.position));
  return (
    <span className="closed-line lyric" key={index}>
      <b>{lyrics[Math.max(0, index)].text}</b>
    </span>
  );
}

function Level({ of }: { of: "volume" | "brightness" }) {
  const value = useDemo((s) => s[of]);
  return <Meter value={value} tint={of === "brightness" ? "#ffd23e" : "#fff"} />;
}

function VolumeIcon() {
  const volume = useDemo((s) => s.volume);
  return <Glyph name={volume === 0 ? "mute" : "speaker"} size={19} />;
}

function TimeLeft() {
  return <Side tint="#ffb13d">{clock(useDemo((s) => s.timer))}</Side>;
}

export function closedLook(activity: Activity | null, narrow: boolean): ClosedLook | null {
  const wide = narrow ? 84 : 104;
  switch (activity) {
    case null:
      return null;
    case "music":
      return { wing: 42, left: <NowPlaying />, right: <NowPlaying art={false} /> };
    case "track":
      return { wing: narrow ? 74 : 90, left: <NowPlaying />, right: <NowPlaying art={false} />, line: <TrackLine /> };
    case "lyric":
      return { wing: narrow ? 74 : 90, left: <NowPlaying />, right: <NowPlaying art={false} />, line: <LyricLine />, lineWidth: 400 };
    case "volume":
      return { wing: wide, left: <VolumeIcon />, right: <Level of="volume" /> };
    case "brightness":
      return { wing: wide, left: <Glyph name="sun" size={19} />, right: <Level of="brightness" /> };
    case "timer":
      return { wing: 66, left: <Glyph name="timer" size={18} style={{ color: "#ffb13d" }} />, right: <TimeLeft /> };
    case "airpods":
      return {
        wing: wide,
        left: <Glyph name="airpods" size={19} />,
        right: <Meter value={0.85} tint="#4cd964" label="85%" />,
        line: (
          <span className="closed-line">
            <b>AirPods Pro</b>
            <span>Left 85%, right 90%, case 70%</span>
          </span>
        ),
        lineWidth: 390,
      };
    case "charging":
      return { wing: 72, left: <Glyph name="bolt" size={18} style={{ color: "#4cd964" }} />, right: <Side tint="#4cd964">84%</Side> };
    case "download":
      return { wing: wide, left: <Glyph name="down" size={18} style={{ color: "#4a9dff" }} />, right: <Meter value={0.42} tint="#4a9dff" label="42%" /> };
    case "downloaded":
      return {
        wing: wide,
        left: <Glyph name="check" size={18} style={{ color: "#4cd964" }} />,
        right: <Side tint="#4cd964">Done</Side>,
        line: (
          <span className="closed-line">
            <b>brand-photos.zip</b>
            <span>in Downloads</span>
          </span>
        ),
      };
    case "focus":
      return { wing: wide - 6, left: <Glyph name="moon" size={18} style={{ color: "#b18cff" }} />, right: <Side tint="#b18cff">Focus on</Side> };
    case "recording":
      return { wing: wide, left: <Glyph name="record" size={18} style={{ color: "#ff4d4a" }} />, right: <Side tint="#ff4d4a">Recording</Side> };
    case "caps":
      return { wing: wide, left: <Glyph name="caps" size={18} />, right: <Side>Caps Lock</Side> };
    case "meeting":
      return {
        wing: wide,
        left: <Glyph name="video" size={19} style={{ color: "#4a9dff" }} />,
        right: <Side tint="#4a9dff">in 4 min</Side>,
        line: (
          <span className="closed-line">
            <b>Design review</b>
            <span>Click to join</span>
          </span>
        ),
      };
    case "ask":
      return {
        wing: wide - 16,
        left: (
          <Countdown>
            <ClaudeMark size={11} />
          </Countdown>
        ),
        right: <Side tint="#f0b95a">Allow?</Side>,
        line: (
          <span className="closed-line">
            <b>notch-shelf</b>
            <span>wants to run a command</span>
          </span>
        ),
        lineWidth: 390,
      };
    case "allowed":
      return { wing: wide - 8, left: <Glyph name="check" size={18} style={{ color: "#4cd964" }} />, right: <Side tint="#4cd964">Allowed</Side> };
    case "denied":
      return { wing: wide - 12, left: <ClaudeMark />, right: <Side>Denied</Side> };
    case "copied":
      return { wing: wide - 8, left: <Glyph name="clipboard" size={18} />, right: <Side>Copied</Side> };
    case "buddy":
      return { wing: wide - 6, left: <Light size={18} thinking />, right: <Side tint="#f0b95a">Looking</Side> };
    case "snap":
      return { wing: narrow ? 118 : 150, left: null, right: null, line: <SnapZones /> };
  }
}

/** Where each layout puts the window, as shares of the screen: left edge and width. */
export const zones: [number, number][] = [
  [0, 0.5],
  [0.5, 0.5],
  [0, 1],
  [0, 1 / 3],
  [1 / 3, 1 / 3],
  [2 / 3, 1 / 3],
  [0, 2 / 3],
  [1 / 3, 2 / 3],
];

function SnapZones() {
  const zone = useDemo((s) => s.zone);
  return (
    <span className="zones" aria-hidden="true">
      {zones.map(([x, w], i) => (
        <span key={i} data-zone={i} className={i === zone ? "zone on" : "zone"}>
          <i style={{ left: `${x * 100}%`, width: `${w * 100}%` }} />
        </span>
      ))}
    </span>
  );
}
