import type { CSSProperties, ReactNode } from "react";

// Filled 24x24 glyphs in the weight macOS uses for its own symbols. Decorative: always aria-hidden.
const shapes: Record<string, ReactNode> = {
  house: <path d="M11.2 3.3a1.25 1.25 0 0 1 1.6 0l8 6.9c.8.7.3 2-.8 2h-.8v6.6c0 .9-.7 1.6-1.6 1.6h-3.1v-5.2c0-.5-.4-.9-.9-.9h-3.2c-.5 0-.9.4-.9.9v5.2H6.4c-.9 0-1.6-.7-1.6-1.6v-6.6H4c-1.1 0-1.6-1.3-.8-2z" />,
  tray: <path d="M6.6 4.6h10.8c.8 0 1.5.5 1.8 1.2l2.6 7c.1.3.2.7.2 1v3.6c0 1.2-1 2.2-2.2 2.2H4.2A2.2 2.2 0 0 1 2 17.4v-3.6c0-.3.1-.7.2-1l2.6-7c.3-.7 1-1.2 1.8-1.2zm.4 2L4.7 13h3.6c.4 0 .7.2.9.6l.5 1.1c.2.3.5.6.9.6h2.8c.4 0 .7-.3.9-.6l.5-1.1c.2-.4.5-.6.9-.6h3.6L17 6.6z" />,
  note: <path d="M19 3.2v11.9a3.1 3.1 0 1 1-1.9-2.85V7.9l-7.2 1.5v7.9a3.1 3.1 0 1 1-1.9-2.85V6.3c0-.5.3-.9.8-1l9.1-2c.6-.1 1.1.3 1.1.9z" />,
  calendar: <path d="M7.5 2.5c.6 0 1 .4 1 1v.9h7v-.9a1 1 0 1 1 2 0v.9h.7A2.8 2.8 0 0 1 21 7.2v10.9a2.8 2.8 0 0 1-2.8 2.8H5.8A2.8 2.8 0 0 1 3 18.1V7.2a2.8 2.8 0 0 1 2.8-2.8h.7v-.9c0-.6.4-1 1-1zM5 10v8c0 .5.4 1 1 1h12c.6 0 1-.5 1-1v-8zm2.2 1.8h2v2h-2zm3.8 0h2v2h-2zm3.8 0h2v2h-2zm-7.6 3.4h2v2h-2zm3.8 0h2v2h-2z" />,
  clipboard: <path d="M9.5 2.5h5c.7 0 1.3.5 1.5 1.1h1.7A2.3 2.3 0 0 1 20 5.9v13.3a2.3 2.3 0 0 1-2.3 2.3H6.3A2.3 2.3 0 0 1 4 19.2V5.9a2.3 2.3 0 0 1 2.3-2.3H8c.2-.6.8-1.1 1.5-1.1zM6.5 5.5c-.3 0-.6.3-.6.6v12.9c0 .3.3.6.6.6h11c.3 0 .6-.3.6-.6V6.1c0-.3-.3-.6-.6-.6H16v.6c0 .6-.5 1.1-1.1 1.1H9.1C8.5 7.2 8 6.7 8 6.1v-.6z" />,
  timer: <path d="M12 3a9 9 0 1 1-7.5 4 1 1 0 1 1 1.66 1.12A7 7 0 1 0 13 5.07V7.5a1 1 0 1 1-2 0V4a1 1 0 0 1 1-1zM8.1 8.1a.9.9 0 0 1 1.2-.1l3.7 2.7a1.7 1.7 0 1 1-2.3 2.4L8 9.3a.9.9 0 0 1 .1-1.2z" />,
  sliders: <path d="M4 6h8.2a2.6 2.6 0 0 1 5 0H20a1 1 0 1 1 0 2h-2.8a2.6 2.6 0 0 1-5 0H4a1 1 0 1 1 0-2zm0 5h1.8a2.6 2.6 0 0 1 5 0H20a1 1 0 1 1 0 2h-9.2a2.6 2.6 0 0 1-5 0H4a1 1 0 1 1 0-2zm0 5h9.2a2.6 2.6 0 0 1 5 0H20a1 1 0 1 1 0 2h-1.8a2.6 2.6 0 0 1-5 0H4a1 1 0 1 1 0-2z" />,
  code: <path d="M8.6 7.1a1 1 0 0 1 0 1.4L5 12l3.6 3.5a1 1 0 1 1-1.4 1.4l-4.3-4.2a1 1 0 0 1 0-1.4l4.3-4.2a1 1 0 0 1 1.4 0zm6.8 0a1 1 0 0 1 1.4 0l4.3 4.2a1 1 0 0 1 0 1.4l-4.3 4.2a1 1 0 0 1-1.4-1.4L19 12l-3.6-3.5a1 1 0 0 1 0-1.4zM13.7 5a.9.9 0 0 1 .7 1.1l-3 12.2a.9.9 0 1 1-1.8-.4l3-12.2a.9.9 0 0 1 1.1-.7z" />,
  play: <path d="M7 4.8c0-1.2 1.3-1.9 2.3-1.3l11 6.9c1 .6 1 2.1 0 2.7l-11 6.9c-1 .6-2.3-.1-2.3-1.3z" />,
  pause: <path d="M7.2 4h2.1c.7 0 1.2.5 1.2 1.2v13.6c0 .7-.5 1.2-1.2 1.2H7.2c-.7 0-1.2-.5-1.2-1.2V5.2C6 4.5 6.5 4 7.2 4zm7.5 0h2.1c.7 0 1.2.5 1.2 1.2v13.6c0 .7-.5 1.2-1.2 1.2h-2.1c-.7 0-1.2-.5-1.2-1.2V5.2c0-.7.5-1.2 1.2-1.2z" />,
  forward: <path d="M2.5 7.1c0-1 1.1-1.6 2-1.1l7 4.4V7.1c0-1 1.1-1.6 2-1.1l7.7 4.9c.8.5.8 1.7 0 2.2L13.5 18c-.9.5-2-.1-2-1.1v-3.3l-7 4.4c-.9.5-2-.1-2-1.1z" />,
  backward: <path d="M21.5 7.1c0-1-1.1-1.6-2-1.1l-7 4.4V7.1c0-1-1.1-1.6-2-1.1L2.8 10.9c-.8.5-.8 1.7 0 2.2l7.7 4.9c.9.5 2-.1 2-1.1v-3.3l7 4.4c.9.5 2-.1 2-1.1z" />,
  speaker: <><path d="M12 4.9v14.2c0 .9-1 1.3-1.6.8l-4.3-3.8H3.7c-.7 0-1.2-.5-1.2-1.2V9.1c0-.7.5-1.2 1.2-1.2h2.4l4.3-3.8c.6-.5 1.6-.1 1.6.8z" /><path d="M15.2 8.8a5 5 0 0 1 0 6.4M18 6.2a9 9 0 0 1 0 11.6" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" /></>,
  mute: <><path d="M12 4.9v14.2c0 .9-1 1.3-1.6.8l-4.3-3.8H3.7c-.7 0-1.2-.5-1.2-1.2V9.1c0-.7.5-1.2 1.2-1.2h2.4l4.3-3.8c.6-.5 1.6-.1 1.6.8z" /><path d="M15.7 9.5l5 5m0-5l-5 5" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" /></>,
  sun: <><circle cx="12" cy="12" r="4.6" /><path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.5 1.5M17.2 17.2l1.5 1.5M18.7 5.3l-1.5 1.5M6.8 17.2l-1.5 1.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></>,
  moon: <path d="M20.6 14.9A9 9 0 0 1 9.1 3.4c.3-.7-.3-1.4-1-1.1a10 10 0 1 0 13.6 13.6c.3-.7-.4-1.3-1.1-1z" />,
  bolt: <path d="M14.2 2.3 5 13.1c-.5.6-.1 1.5.7 1.5h4.9l-1.7 6.5c-.2.9.9 1.5 1.5.8L19.2 11c.5-.6.1-1.5-.7-1.5h-4.7l1.8-6.3c.3-.9-.8-1.6-1.4-.9z" />,
  airpods: <path d="M7.3 4a4 4 0 0 1 3.9 4v10.9a1.6 1.6 0 0 1-3.2 0v-6.4a4.3 4.3 0 1 1-.7-8.5zm9.4 0a4.3 4.3 0 1 1-.7 8.5v6.4a1.6 1.6 0 0 1-3.2 0V8a4 4 0 0 1 3.9-4zM6.1 6.9a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2zm11.8 0a1.1 1.1 0 1 0 0 2.2 1.1 1.1 0 0 0 0-2.2z" />,
  video: <path d="M4.5 6h9A2.5 2.5 0 0 1 16 8.5v7a2.5 2.5 0 0 1-2.5 2.5h-9A2.5 2.5 0 0 1 2 15.5v-7A2.5 2.5 0 0 1 4.5 6zm13 5 3-2.5c.6-.5 1.5-.1 1.5.7v5.6c0 .8-.9 1.2-1.5.7l-3-2.5z" />,
  record: <><circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" strokeWidth="2" /><circle cx="12" cy="12" r="5" /></>,
  down: <path d="M12 2.5a9.5 9.5 0 1 1 0 19 9.5 9.5 0 0 1 0-19zm0 4c-.6 0-1 .4-1 1v5.7l-2-2a1 1 0 0 0-1.4 1.4l3.7 3.7c.4.4 1 .4 1.4 0l3.7-3.7a1 1 0 0 0-1.4-1.4l-2 2V7.5c0-.6-.4-1-1-1z" />,
  check: <path d="M12 2.5a9.5 9.5 0 1 1 0 19 9.5 9.5 0 0 1 0-19zm4.6 6.3a1 1 0 0 0-1.4.1l-4.3 5-2-2.1a1 1 0 0 0-1.5 1.4l2.8 2.9c.4.4 1.1.4 1.5 0l5-5.9a1 1 0 0 0-.1-1.4z" />,
  hand: <path d="M12.7 2.4c.7 0 1.2.5 1.2 1.2v6.9h.8V5.1c0-.7.5-1.2 1.2-1.2s1.2.5 1.2 1.2v7.2l.2.1.6-1.6c.3-.8 1.2-1.2 1.9-.9.8.3 1.1 1.1.8 1.9l-2.5 6.3c-1 2.3-2.8 3.7-5.6 3.7-4 0-6.3-2.3-6.3-6.6V6.7c0-.7.5-1.2 1.2-1.2s1.2.5 1.2 1.2v4.5h.8V4.7c0-.7.5-1.2 1.2-1.2s1.2.5 1.2 1.2" />,
  plus: <path d="M12 4a1.1 1.1 0 0 1 1.1 1.1v5.8h5.8a1.1 1.1 0 1 1 0 2.2h-5.8v5.8a1.1 1.1 0 1 1-2.2 0v-5.8H5.1a1.1 1.1 0 1 1 0-2.2h5.8V5.1A1.1 1.1 0 0 1 12 4z" />,
  caps: <path d="M12.8 3.3 20.6 11c.7.7.2 1.9-.8 1.9H17v2.6c0 .6-.4 1-1 1H8c-.6 0-1-.4-1-1v-2.6H4.2c-1 0-1.5-1.2-.8-1.9l7.8-7.7c.4-.4 1.1-.4 1.6 0zM8 18.5h8a1.2 1.2 0 1 1 0 2.4H8a1.2 1.2 0 1 1 0-2.4z" />,
  window: <path d="M5 4h14a2.5 2.5 0 0 1 2.5 2.5v11A2.5 2.5 0 0 1 19 20H5a2.5 2.5 0 0 1-2.5-2.5v-11A2.5 2.5 0 0 1 5 4zm7.9 3v10H19c.3 0 .6-.3.6-.6V7.6c0-.3-.3-.6-.6-.6z" />,
  mug: <path d="M4 5h12.5c.6 0 1 .4 1 1v1h1a3.5 3.5 0 1 1 0 7h-1.2A5 5 0 0 1 12.5 18H8.2A5.2 5.2 0 0 1 3 12.8V6c0-.6.4-1 1-1zm13.5 4v3h1a1.5 1.5 0 1 0 0-3zM4 20a1 1 0 0 1 1-1h11a1 1 0 1 1 0 2H5a1 1 0 0 1-1-1z" />,
  keyboard: <path d="M4 6h16a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8c0-1.1.9-2 2-2zm1 2.5v1.8h1.8V8.5zm3.6 0v1.8h1.8V8.5zm3.6 0v1.8H14V8.5zm3.6 0v1.8h3.2V8.5zM5 13.7v1.8h1.8v-1.8zm3.6 0v1.8h6.8v-1.8zm8.6 0v1.8H19v-1.8z" />,
  bluetooth: <path d="M7 7.5 16.5 16 12 20.5v-17L16.5 8 7 16.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />,
  wifi: <path d="M12 18.8a1.5 1.5 0 1 1 0-3 1.5 1.5 0 0 1 0 3zM7.8 14.1a6 6 0 0 1 8.4 0M4.9 10.9a10.2 10.2 0 0 1 14.2 0M2 7.7a14.4 14.4 0 0 1 20 0" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />,
  link: <path d="M10 14a4 4 0 0 0 5.7 0l3-3A4 4 0 0 0 13 5.3l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3A4 4 0 0 0 11 18.7l1-1" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" />,
  doc: <path d="M7 2.8h5.7v5.4c0 .8.6 1.4 1.4 1.4H19v9.3c0 1.2-1 2.3-2.3 2.3H7c-1.2 0-2.3-1-2.3-2.3V5c0-1.2 1-2.2 2.3-2.2zm7.3.4 4.3 4.7h-4.3z" />,
  photo: <path d="M5 4.5h14A2.5 2.5 0 0 1 21.5 7v10a2.5 2.5 0 0 1-2.5 2.5H5A2.5 2.5 0 0 1 2.5 17V7A2.5 2.5 0 0 1 5 4.5zm3 3a1.8 1.8 0 1 0 0 3.6 1.8 1.8 0 0 0 0-3.6zm6.2 3.7-3.6 4-1.7-1.6a.9.9 0 0 0-1.2 0l-3 2.7v.4c0 .4.4.8.8.8h13c.4 0 .8-.4.8-.8v-1.6l-3.8-3.9a.9.9 0 0 0-1.3 0z" />,
  quote: <path d="M5 3.5h14A2.5 2.5 0 0 1 21.5 6v8.5A2.5 2.5 0 0 1 19 17h-6.5l-4.2 3.7c-.5.4-1.2.1-1.2-.5V17H5a2.5 2.5 0 0 1-2.5-2.5V6A2.5 2.5 0 0 1 5 3.5zm3.6 4a1.9 1.9 0 0 0-.3 3.8c-.2.6-.6 1-1.1 1.3-.4.3-.1.9.4.8 1.8-.4 2.9-1.9 2.9-3.9 0-1.2-.8-2-1.9-2zm6 0a1.9 1.9 0 0 0-.3 3.8c-.2.6-.6 1-1.1 1.3-.4.3-.1.9.4.8 1.8-.4 2.9-1.9 2.9-3.9 0-1.2-.8-2-1.9-2z" />,
  airdrop: <path d="M8.3 20.5 11 16.2a1.2 1.2 0 0 1 2 0l2.7 4.3M7.3 16.3a6 6 0 1 1 9.4 0M4.3 18.2a10 10 0 1 1 15.4 0" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />,
  finder: <path d="M4.5 3h15A1.5 1.5 0 0 1 21 4.5v15a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 19.5v-15A1.5 1.5 0 0 1 4.5 3z" />,
  star: <path d="m12 2.5 2.9 6 6.6.8-4.9 4.5 1.3 6.5L12 17.1l-5.9 3.2 1.3-6.5-4.9-4.5 6.6-.8z" />,
  apple: <path d="M15.7 2.2c.2 1.9-1.5 3.7-3.5 3.8-.2-1.8 1.6-3.6 3.5-3.8zM12.2 7.6c1-.5 2.3-1 3.7-.8 2.7.3 4.3 2.7 4.1 5.9-.3 4-2.7 8.7-5.2 8.7-1 0-1.6-.6-2.7-.6s-1.7.6-2.7.6c-2.5 0-4.9-4.7-5.2-8.7-.2-3.2 1.4-5.6 4.1-5.9 1.4-.2 2.7.3 3.9.8z" />,
};

export function Glyph({ name, size = 16, className, style }: { name: string; size?: number | string; className?: string; style?: CSSProperties }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="currentColor" aria-hidden="true" focusable="false" className={className} style={style}>
      {shapes[name] ?? null}
    </svg>
  );
}

/** Album covers, drawn here. */
export function Art({ index, className }: { index: number; className?: string }) {
  return (
    <svg viewBox="0 0 100 100" className={className} aria-hidden="true" focusable="false" preserveAspectRatio="xMidYMid slice">
      {index === 0 && (
        <>
          <defs>
            <linearGradient id="art0" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stopColor="#ffb469" />
              <stop offset=".45" stopColor="#ff7389" />
              <stop offset=".62" stopColor="#b75b9b" />
            </linearGradient>
            <linearGradient id="art0b" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0" stopColor="#43256b" />
              <stop offset="1" stopColor="#241447" />
            </linearGradient>
          </defs>
          <rect width="100" height="100" fill="url(#art0)" />
          <circle cx="50" cy="41" r="18" fill="#ffd392" />
          {[50, 53, 56, 59].map((y) => (
            <rect key={y} y={y} width="100" height="1" fill="#ff7389" opacity=".55" />
          ))}
          <rect y="63" width="100" height="37" fill="url(#art0b)" />
        </>
      )}
      {index === 1 && (
        <>
          <rect width="100" height="100" fill="#0f3d49" />
          <circle cx="72" cy="24" r="9" fill="#f2f5d8" />
          <path d="M0 68q25-14 50 0t50 0v32H0z" fill="#1d6a70" />
          <path d="M0 80q25-14 50 0t50 0v20H0z" fill="#5fd0c5" />
          <path d="M30 34h12l3 9-3 9H30l-3-9z" fill="#ffb067" />
          <path d="M52 48h9l2 7-2 7h-9l-2-7z" fill="#ff8a5c" />
        </>
      )}
      {index === 2 && (
        <>
          <rect width="100" height="100" fill="#7a9a32" />
          <path d="M0 58 100 34v66H0z" fill="#55761f" />
          <circle cx="50" cy="54" r="24" fill="#ffc42e" />
          <path d="M51 31q3-12 14-14-1 12-14 14z" fill="#2f4712" />
          <circle cx="42" cy="46" r="6" fill="#ffe08a" />
        </>
      )}
    </svg>
  );
}

const sheet: Record<string, [string, string]> = { image: ["#4aa3ff", "PNG"], pdf: ["#ff5147", "PDF"], key: ["#2f8cff", "KEY"], text: ["#8c929b", "TXT"], zip: ["#b98d54", "ZIP"], other: ["#8c929b", "FILE"] };

/** A document icon like Finder's. Pictures show themselves. */
export function FileIcon({ kind, url, size = 54 }: { kind: string; url?: string; size?: number }) {
  const [color, label] = sheet[kind] ?? sheet.other;
  if (kind === "image") {
    return (
      <span className="file-photo" style={{ width: size, height: size * 0.78 }}>
        <img src={url ?? "/wallpaper/sunset-small.webp"} alt="" draggable={false} />
      </span>
    );
  }
  return (
    <svg viewBox="0 0 48 60" height={size} width={size * 0.8} aria-hidden="true" focusable="false" className="file-sheet">
      <path d="M6 1h24l13 13v41a4 4 0 0 1-4 4H6a4 4 0 0 1-4-4V5a4 4 0 0 1 4-4z" fill="#fbfbfc" />
      <path d="M30 1l13 13H33a3 3 0 0 1-3-3z" fill="#d6d9de" />
      <g stroke="#c9cdd3" strokeWidth="1.6" strokeLinecap="round">
        <path d="M10 22h25M10 27h25M10 32h17" />
      </g>
      <rect x="8" y="40" width="29" height="12" rx="3" fill={color} />
      <text x="22.5" y="48.8" textAnchor="middle" fontSize="8" fontWeight="700" fill="#fff" fontFamily="system-ui">{label}</text>
    </svg>
  );
}

const rays = [1, 0.82, 0.95, 0.78, 1, 0.86, 0.93, 0.8, 0.98, 0.84, 0.9, 0.79];

/** Claude's mark, as the app draws it: uneven rays around a small center. */
export function ClaudeMark({ size = 16 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="-10 -10 20 20" fill="#d97757" aria-hidden="true">
      {rays.map((length, i) => (
        <rect key={i} x="-1.1" y="0.8" width="2.2" height={9.2 * length} rx="1.1" transform={`rotate(${i * 30 + 180})`} />
      ))}
      <circle r="2" />
    </svg>
  );
}

/** Time left to answer: a thin gold ring that empties. */
export function Countdown({ size = 22, children }: { size?: number; children?: ReactNode }) {
  return (
    <span className="countdown" style={{ width: size, height: size }}>
      <svg width={size} height={size} viewBox="0 0 22 22" aria-hidden="true">
        <circle cx="11" cy="11" r="9.8" />
        <circle cx="11" cy="11" r="9.8" pathLength="100" />
      </svg>
      {children}
    </span>
  );
}

/** Buddy: the light behind the notch in the icon. */
export function Light({ size = 16, thinking = false }: { size?: number; thinking?: boolean }) {
  return <i className={thinking ? "light thinking" : "light"} style={{ width: size, height: size }} aria-hidden="true" />;
}
