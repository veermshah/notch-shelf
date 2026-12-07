import type { ReactNode } from "react";
import { APP_NAME, DOWNLOAD_URL, VERSION } from "./brand";
import HeroDevice from "./components/HeroDevice";
import { Icon } from "./components/Icon";
import RevealObserver from "./components/RevealObserver";
import SectionNav, { type SectionNavItem } from "./components/SectionNav";
import {
  BatteryVisual,
  BuddyVisual,
  CalendarVisual,
  CircleVisual,
  ControlsVisual,
  ExtrasVisual,
  FocusVisual,
  LiveVisual,
  MusicVisual,
  ShelfVisual,
  SnapVisual,
  WeatherVisual,
} from "./components/Visuals";

type Feature = {
  id: string;
  icon: string;
  badges: string[];
  title: string;
  sub: string;
  body: ReactNode;
  points: string[];
  visual: ReactNode;
  accent: [string, string];
};

const BYOK = "Bring your own key";

const features: Feature[] = [
  {
    id: "live",
    icon: "pill",
    badges: ["Free"],
    title: "Alive, even when it's closed.",
    sub: "Small live activities wrap around the notch.",
    body: "You don't have to open anything to know what's going on. GoldenNotch tucks tiny activities on either side of the notch, then gets out of the way when they're done.",
    points: [
      "Album art and a dancing equalizer while music plays",
      "A timer counting down, a flash when you plug in, a heads-up when battery runs low",
      "Shelf and AirDrop counts, volume, a Bluetooth device connecting, an event starting",
    ],
    visual: <LiveVisual />,
    accent: ["#7c5cff", "#ff6a3d"],
  },
  {
    id: "shelf",
    icon: "tray",
    badges: ["Free"],
    title: "A shelf for your files.",
    sub: "Drop it on the notch. Pick it up anywhere.",
    body: "Drag any file to the top of your screen and the notch opens to hold it. Later, drag one file out, or grab the whole stack and drop every file at once, like Dropover. Took something off by mistake? It's under Recently Removed. The shelf points to your file instead of copying it, so nothing is duplicated.",
    points: ["Drag every file out at once", "AirDrop, zip or copy paths for the whole shelf", "Recently Removed, with Restore"],
    visual: <ShelfVisual />,
    accent: ["#5b7cff", "#b14dff"],
  },
  {
    id: "music",
    icon: "music",
    badges: ["Free"],
    title: "Now playing, front and center.",
    sub: "Big art, real controls, colors that match.",
    body: "Hover the notch to see what's playing in Music, Spotify or YouTube in your browser, with large album art and a progress bar tinted to match the cover. Scrub to any point, skip or pause without switching apps.",
    points: ["Works with Music, Spotify and browser videos", "Drag the progress bar to scrub", "A line of lyrics for Apple Music when one is available"],
    visual: <MusicVisual />,
    accent: ["#ff4fa3", "#7c5cff"],
  },
  {
    id: "weather",
    icon: "cloudSun",
    badges: ["Free"],
    title: "Weather, one glance up.",
    sub: "No weather app, no browser tab.",
    body: "See the current temperature and conditions with today's high and low. GoldenNotch rounds your location to about 1 km before asking for the forecast, or you can pick a city and skip location entirely.",
    points: ["Current temperature and conditions", "Today's high and low", "Approximate location, or a city you choose"],
    visual: <WeatherVisual />,
    accent: ["#3fb6ff", "#ffb547"],
  },
  {
    id: "calendar",
    icon: "calendar",
    badges: ["Free"],
    title: "Know what's next.",
    sub: "Today's events and the whole month, under the notch.",
    body: "GoldenNotch shows the rest of today from your calendars, plus a month grid when you want the bigger picture. When an event starts, the closed notch gives you a quick heads-up so nothing sneaks past.",
    points: ["The rest of today's events", "A month grid", "A heads-up in the notch when an event begins"],
    visual: <CalendarVisual />,
    accent: ["#ff5c8a", "#5b7cff"],
  },
  {
    id: "battery",
    icon: "battery",
    badges: ["Free"],
    title: "Battery, in hours.",
    sub: "Not just a percent.",
    body: "See your battery percent next to the time left on battery, or the time until full while you charge, straight from macOS. Open the details for battery health and cycle count.",
    points: ["Percent and time left", "Time to full while charging", "Battery health and cycle count"],
    visual: <BatteryVisual />,
    accent: ["#2fd27a", "#5b7cff"],
  },
  {
    id: "buddy",
    icon: "sparkle",
    badges: ["Free", BYOK],
    title: "Ask Claude about your screen.",
    sub: "Hold a shortcut, say what you need, see where to click.",
    body: `Hold Control and Option (or Command and Option) and ask out loud, like "where do I turn on dark mode?" Buddy reads the answer aloud for the app and version you're using, and a cursor flies to the button you need and circles it. The notch stays closed while it talks; open it to read along. For longer tasks it walks you through each click, or does them for you with a pointer of its own.`,
    points: [
      "Off until you turn it on",
      "Walks you through steps, or does them for you if you allow it",
      "Picks the cheapest Claude model that fits each question",
      "Uses your own Anthropic API key, stored in your Keychain",
      "Your voice is transcribed on your Mac",
    ],
    visual: <BuddyVisual />,
    accent: ["#9b6bff", "#ff7a45"],
  },
  {
    id: "circle",
    icon: "lasso",
    badges: ["Free", BYOK],
    title: "Circle it. Get it explained.",
    sub: "Draw a loop around anything on screen.",
    body: "Hold Control, Option and Command, then drag around anything you see: a chart, an error message, a word you don't know. Buddy explains what you circled, right in the notch.",
    points: ["Works anywhere on screen", "Uses the same Buddy setup and your own key"],
    visual: <CircleVisual />,
    accent: ["#d24cff", "#ff7a45"],
  },
  {
    id: "snap",
    icon: "layout",
    badges: ["Free"],
    title: "Snap windows into place.",
    sub: "Halves, thirds or full screen, from the keyboard.",
    body: "Hold Control and Option and tap an arrow key to send the front window to a half, a third or the full screen. No dragging edges, no resizing by hand.",
    points: ["Halves, thirds and full screen", "Opt in. Needs the Accessibility permission"],
    visual: <SnapVisual />,
    accent: ["#3fb6ff", "#7c5cff"],
  },
  {
    id: "controls",
    icon: "sliders",
    badges: ["Free"],
    title: "Quick controls, one hover away.",
    sub: "The toggles you reach for, right in the notch.",
    body: "Keep your Mac awake with Caffeinate, connect paired Bluetooth devices, switch where your audio plays and run your Shortcuts, all without digging through menus.",
    points: ["Caffeinate keeps your Mac awake", "Quick connect for paired Bluetooth devices", "Switch audio output", "Run your Shortcuts"],
    visual: <ControlsVisual />,
    accent: ["#ffb547", "#7c5cff"],
  },
  {
    id: "focus",
    icon: "eye",
    badges: ["Free"],
    title: "Focus, then rest your eyes.",
    sub: "One-click timers and 20-20-20 reminders.",
    body: "Start a timer in one click and watch it count down beside the notch. Turn on eye breaks and every 20 minutes GoldenNotch reminds you to look about 20 feet away for 20 seconds.",
    points: ["One-click timers", "Eye breaks every 20 minutes"],
    visual: <FocusVisual />,
    accent: ["#2fd27a", "#ffb547"],
  },
  {
    id: "extras",
    icon: "note",
    badges: ["Free"],
    title: "The small stuff, handled.",
    sub: "Notes, clipboard history and a mirror.",
    body: "Jot a quick note without opening an app. Find something you copied an hour ago with clipboard history: search, pins, images and a shortcut you choose. It skips passwords and stays off until you turn it on. Check your hair before a call with the camera mirror.",
    points: ["Quick notes", "Clipboard history with search and pins, off by default", "Camera mirror"],
    visual: <ExtrasVisual />,
    accent: ["#ff5c8a", "#3fb6ff"],
  },
];

const moreRowA = [
  { icon: "note", label: "Quick notes" },
  { icon: "clipboard", label: "Clipboard history" },
  { icon: "grid", label: "Month calendar" },
  { icon: "camera", label: "Camera mirror" },
  { icon: "cloudSun", label: "Live weather" },
  { icon: "bluetooth", label: "Bluetooth connect" },
  { icon: "bell", label: "Notch alerts" },
  { icon: "command", label: "Shortcuts" },
  { icon: "grid", label: "Graphing calculator" },
  { icon: "pulse", label: "Claude and OpenAI usage" },
];

const moreRowB = [
  { icon: "eye", label: "Eye breaks" },
  { icon: "coffee", label: "Caffeinate" },
  { icon: "speaker", label: "Audio output" },
  { icon: "volume", label: "Volume HUD" },
  { icon: "pulse", label: "Battery health" },
  { icon: "columns", label: "Window snapping" },
  { icon: "airdrop", label: "AirDrop" },
  { icon: "power", label: "Launch at login" },
  { icon: "key", label: "Text snippets" },
  { icon: "cursor", label: "Autocomplete as you type" },
  { icon: "bolt", label: "System monitor" },
  { icon: "check", label: "App uninstaller" },
];

const steps = [
  { title: "Download", body: "Get the .dmg and open it." },
  { title: "Drag to Applications", body: "Drop GoldenNotch on the Applications folder." },
  {
    title: "Open it once",
    body: "macOS will warn you the first time because this early version isn't notarized yet. Go to System Settings, Privacy & Security and click Open Anyway.",
  },
  { title: "Take the tour", body: "A short welcome walks you through each permission. Every one is optional." },
];

const faqs = [
  {
    q: "Can I drag files onto my notch?",
    a: "Yes. Drag a file to the top of your screen and the notch opens and holds it. The shelf keeps a reference to your file, not a copy, so nothing is duplicated. Drag it back out whenever you need it.",
  },
  {
    q: "Does it show how many hours my battery will last?",
    a: "Yes. It shows the time left on battery straight from macOS, or the time until full while you're charging, along with battery health and cycle count.",
  },
  {
    q: "What leaves my Mac?",
    a: "Only two things, and only when the feature is on. Weather sends a forecast request with your location rounded to about 1 km to Open-Meteo. Buddy, if you turn it on, sends your question, a screenshot and which app you're using to Anthropic with your own API key when you ask. There are no accounts, analytics or tracking.",
  },
  {
    q: "Which Macs does it work on?",
    a: "Any Mac on macOS 13 or later: Apple silicon or Intel, with a notch or without one. The download is one app for both kinds of processor. A few extras need newer hardware or software: Buddy's natural Kokoro voice needs Apple silicon (Intel Macs use the Mac's own voice or ElevenLabs), Buddy's screenshots need macOS 14, and per-app volume needs macOS 14.2.",
  },
  {
    q: "What if my Mac doesn't have a notch?",
    a: "It still works. A thin lip at the top center of the screen stands in for the notch and opens the same panel.",
  },
  {
    q: "Why does macOS warn me the first time?",
    a: "This early version isn't notarized by Apple yet, so macOS asks you to confirm. Open System Settings, Privacy & Security and click Open Anyway once. After that it opens normally.",
  },
  {
    q: "Does Buddy cost anything?",
    a: "GoldenNotch is free. Buddy and Circle to search use your own Anthropic API key, so any usage is billed to your Anthropic account. Both stay off until you turn them on.",
  },
];

const navItems: SectionNavItem[] = [
  { id: "top", label: "Top", icon: "home" },
  { id: "live", label: "Live activities", icon: "pill" },
  { id: "shelf", label: "File shelf", icon: "tray" },
  { id: "music", label: "Music", icon: "music" },
  { id: "weather", label: "Weather", icon: "cloudSun" },
  { id: "calendar", label: "Calendar", icon: "calendar" },
  { id: "battery", label: "Battery", icon: "battery" },
  { id: "buddy", label: "Buddy", icon: "sparkle" },
  { id: "snap", label: "Window snapping", icon: "layout" },
  { id: "controls", label: "Quick controls", icon: "sliders" },
  { id: "privacy", label: "Privacy", icon: "shield" },
  { id: "faq", label: "FAQ", icon: "help" },
];

function Chip({ icon, label }: { icon: string; label: string }) {
  return (
    <li className="m-chip">
      <Icon name={icon} size={18} />
      <span>{label}</span>
    </li>
  );
}

function MarqueeRow({ items, reverse }: { items: { icon: string; label: string }[]; reverse?: boolean }) {
  return (
    <div className={`marquee${reverse ? " reverse" : ""}`}>
      <div className="marquee-track">
        <ul className="marquee-set">
          {items.map((c) => (
            <Chip key={c.label} {...c} />
          ))}
        </ul>
        <ul className="marquee-set" aria-hidden="true">
          {items.map((c) => (
            <Chip key={c.label} {...c} />
          ))}
        </ul>
      </div>
    </div>
  );
}

const screens = [
  { src: "/screens/home.jpg", w: 1864, h: 560, caption: "Home: what's playing, the weather, today and your battery.", alt: "The open notch on the Home tab with a music player, weather, the next event and battery time left" },
  { src: "/screens/live.jpg", w: 1640, h: 192, caption: "Live activities: a song change drops a banner from the notch.", alt: "The closed notch showing album art, an equalizer and the new song's title" },
  { src: "/screens/music.jpg", w: 1864, h: 560, caption: "Music: big art, a progress bar you can drag, lyrics and the output picker.", alt: "The Music tab with album art, a scrubber and playback controls" },
  { src: "/screens/calendar.jpg", w: 1864, h: 560, caption: "Calendar: a month you can click through and the day's events.", alt: "The Calendar tab with a month grid and a list of today's events" },
  { src: "/screens/shelf.jpg", w: 1864, h: 560, caption: "Shelf: drop files on the notch and drag them out later.", alt: "The File Shelf tab holding six files" },
  { src: "/screens/controls.jpg", w: 1864, h: 560, caption: "Controls: keep awake, sound, Bluetooth and your Shortcuts.", alt: "The Controls tab with keep awake, a volume slider, Bluetooth devices and Shortcuts" },
  { src: "/screens/buddy.jpg", w: 1864, h: 560, caption: "Buddy: ask Claude about your screen, with your own key.", alt: "The Buddy tab showing a short chat with Claude about a build error" },
  { src: "/screens/agents.jpg", w: 1864, h: 560, caption: "Claude Code: allow once or deny its requests from the notch, never automatically.", alt: "The Coding Agents tab showing a request to run a build command with Allow Once and Deny" },
  { src: "/screens/prompter.jpg", w: 1640, h: 400, caption: "Teleprompter: read your notes right under the camera, hidden from screen shares.", alt: "A teleprompter strip under the notch showing a script with playback controls" },
];

export default function Home() {
  return (
    <>
      <a className="skip" href="#features">
        Skip to features
      </a>

      <header className="topbar">
        <nav className="glass-nav" aria-label="Main">
          <a className="brand" href="#top">
            <img src="/icon.png" alt="" width={30} height={30} />
            <span>{APP_NAME}</span>
          </a>
          <ul className="nav-links">
            <li>
              <a href="#features">Features</a>
            </li>
            <li>
              <a href="#privacy">Privacy</a>
            </li>
            <li>
              <a href="#faq">FAQ</a>
            </li>
          </ul>
          <a className="btn btn-grad btn-sm" href={DOWNLOAD_URL} download>
            <Icon name="download" size={16} strokeWidth={2.2} />
            Download
          </a>
        </nav>
      </header>

      <main>
        <section className="hero" id="top">
          <div className="hero-glow" aria-hidden="true">
            <span className="g1" />
            <span className="g2" />
            <span className="g3" />
          </div>
          <p className="eyebrow">
            <span className="eyebrow-dot" aria-hidden="true" />A free notch app for Mac
          </p>
          <h1 className="display">
            <span>Your notch,</span>
            <span>put to work.</span>
          </h1>
          <p className="hero-sub">
            {APP_NAME} turns the MacBook notch into a drop-down panel for your music, files, weather, calendar and
            battery. Hover to open it, take a look, and get back to what you were doing.
          </p>
          <div className="hero-cta">
            <a className="btn btn-grad btn-lg" href={DOWNLOAD_URL} download>
              <Icon name="download" size={18} strokeWidth={2.2} />
              Download for Mac
            </a>
            <a className="btn btn-dark btn-lg" href="#features">
              See features
              <Icon name="arrowRight" size={18} strokeWidth={2} />
            </a>
          </div>
          <p className="hero-meta">
            Free. Version {VERSION}. macOS 13 or later, Apple silicon and Intel.
          </p>

          <HeroDevice />
        </section>

        <div id="features" className="features">
          <header className="section-head reveal">
            <span className="badge">
              <Icon name="sparkle" size={14} />
              Everything in the notch
            </span>
            <h2 className="display-md">One hover. Twelve kinds of useful.</h2>
            <p className="section-sub">
              Every feature below comes with the free app. Turn on the ones you want and leave the rest alone.
            </p>
          </header>

          {features.map((f, i) => (
            <section
              key={f.id}
              id={f.id}
              className={`feature reveal${i % 2 === 1 ? " flip" : ""}`}
              aria-labelledby={`${f.id}-title`}
              style={{ ["--a1" as string]: f.accent[0], ["--a2" as string]: f.accent[1] }}
            >
              <div className="feature-copy">
                <div className="badges">
                  {f.badges.map((b) => (
                    <span key={b} className={`badge${b === BYOK ? " badge-key" : ""}`}>
                      <Icon name={b === BYOK ? "key" : f.icon} size={14} />
                      {b}
                    </span>
                  ))}
                </div>
                <h2 id={`${f.id}-title`} className="feature-title">
                  {f.title}
                </h2>
                <p className="feature-sub">{f.sub}</p>
                <p className="feature-body">{f.body}</p>
                <ul className="points">
                  {f.points.map((p) => (
                    <li key={p}>
                      <Icon name="check" size={16} strokeWidth={2.4} />
                      {p}
                    </li>
                  ))}
                </ul>
              </div>
              <div className="feature-visual">{f.visual}</div>
            </section>
          ))}
        </div>

        <section className="screens reveal" id="screens" aria-labelledby="screens-title">
          <header className="section-head">
            <span className="badge">
              <Icon name="sparkle" size={14} />
              The real thing
            </span>
            <h2 id="screens-title" className="display-md">
              What it looks like.
            </h2>
            <p className="section-sub">
              Rendered from the app&apos;s own views with sample data, under a drawn menu bar.
            </p>
          </header>
          <div className="shots">
            {screens.map((s) => (
              <figure key={s.src} className="shot">
                <img src={s.src} alt={s.alt} loading="lazy" width={s.w} height={s.h} />
                <figcaption>{s.caption}</figcaption>
              </figure>
            ))}
          </div>
        </section>

        <section className="more reveal" id="more" aria-labelledby="more-title">
          <header className="section-head">
            <span className="badge">
              <Icon name="sparkle" size={14} />
              And then some
            </span>
            <h2 id="more-title" className="display-md">
              And so much more.
            </h2>
            <p className="section-sub">Little things that add up, all tucked into the same notch.</p>
          </header>
          <MarqueeRow items={moreRowA} />
          <MarqueeRow items={moreRowB} reverse />
        </section>

        <section className="privacy reveal" id="privacy" aria-labelledby="privacy-title">
          <div className="privacy-card">
            <div className="privacy-head">
              <span className="privacy-icon" aria-hidden="true">
                <Icon name="shield" size={30} strokeWidth={1.6} />
              </span>
              <span className="badge">
                <Icon name="lock" size={14} />
                Private by design
              </span>
              <h2 id="privacy-title" className="display-md">
                No account, no analytics, no tracking.
              </h2>
              <p className="section-sub">
                Your shelf, notes, clipboard, settings and history stay on your Mac. Only two features ever talk to the
                internet, and you can see exactly what they send.
              </p>
            </div>
            <div className="privacy-grid">
              <article className="pv-item">
                <div className="pv-top">
                  <Icon name="cloudSun" size={22} />
                  <h3>Weather</h3>
                  <span className="pv-to">to Open-Meteo</span>
                </div>
                <p>A forecast request with your location rounded to about 1 km. Pick a city instead and no location is used at all.</p>
              </article>
              <article className="pv-item">
                <div className="pv-top">
                  <Icon name="sparkle" size={22} />
                  <h3>Buddy</h3>
                  <span className="pv-to">to Anthropic</span>
                </div>
                <p>
                  Only if you turn it on, and only when you ask: your question, a screenshot and which app you're using, sent with your own API key.
                  Your voice is transcribed on your Mac.
                </p>
              </article>
              <article className="pv-item pv-stay">
                <div className="pv-top">
                  <Icon name="lock" size={22} />
                  <h3>Everything else</h3>
                  <span className="pv-to">stays on your Mac</span>
                </div>
                <p>Files on the shelf, notes, clipboard history, calendar, battery, timers and the camera mirror never leave it.</p>
              </article>
            </div>
          </div>
        </section>

        <section className="install reveal" id="install" aria-labelledby="install-title">
          <header className="section-head">
            <span className="badge">
              <Icon name="download" size={14} />
              Install
            </span>
            <h2 id="install-title" className="display-md">
              Up and running in a minute.
            </h2>
          </header>
          <ol className="steps">
            {steps.map((s, i) => (
              <li key={s.title} className="step">
                <span className="step-num" aria-hidden="true">
                  {i + 1}
                </span>
                <h3>{s.title}</h3>
                <p>{s.body}</p>
              </li>
            ))}
          </ol>
        </section>

        <section className="faq reveal" id="faq" aria-labelledby="faq-title">
          <header className="section-head">
            <span className="badge">
              <Icon name="help" size={14} />
              FAQ
            </span>
            <h2 id="faq-title" className="display-md">
              Questions, answered.
            </h2>
          </header>
          <div className="faq-list">
            {faqs.map((f) => (
              <details key={f.q}>
                <summary>
                  <span>{f.q}</span>
                  <Icon name="chevron" size={20} className="faq-chev" />
                </summary>
                <p>{f.a}</p>
              </details>
            ))}
          </div>
        </section>

        <section className="closing reveal" aria-labelledby="closing-title">
          <div className="closing-glow" aria-hidden="true" />
          <img className="closing-icon" src="/icon.png" alt="" width={96} height={96} />
          <h2 id="closing-title" className="display">
            <span>Give your notch</span>
            <span>something to do.</span>
          </h2>
          <p className="hero-sub">Free to download. No account to make. Every permission optional.</p>
          <div className="hero-cta">
            <a className="btn btn-grad btn-lg" href={DOWNLOAD_URL} download>
              <Icon name="download" size={18} strokeWidth={2.2} />
              Download for Mac
            </a>
          </div>
          <p className="hero-meta">
            Version {VERSION}. macOS 13 or later, Apple silicon and Intel.
          </p>
        </section>
      </main>

      <footer className="footer">
        <div className="footer-inner">
          <div className="footer-brand">
            <a className="brand" href="#top">
              <img src="/icon.png" alt="" width={30} height={30} />
              <span>{APP_NAME}</span>
            </a>
            <p>The notch, put to work. A free menu bar app for Mac.</p>
          </div>
          <nav className="footer-col" aria-label="Product">
            <h3>Product</h3>
            <ul>
              <li>
                <a href="#features">Features</a>
              </li>
              <li>
                <a href="#buddy">Buddy</a>
              </li>
              <li>
                <a href="#more">And more</a>
              </li>
            </ul>
          </nav>
          <nav className="footer-col" aria-label="Help">
            <h3>Help</h3>
            <ul>
              <li>
                <a href="#install">Install</a>
              </li>
              <li>
                <a href="#privacy">Privacy</a>
              </li>
              <li>
                <a href="#faq">FAQ</a>
              </li>
            </ul>
          </nav>
          <div className="footer-col">
            <h3>Get it</h3>
            <ul>
              <li>
                <a href={DOWNLOAD_URL} download>
                  Download for Mac
                </a>
              </li>
              <li className="muted">Version {VERSION}</li>
              <li className="muted">macOS 13 or later</li>
            </ul>
          </div>
        </div>
        <p className="footer-legal">
          {APP_NAME} by Veer Shah. Not affiliated with Apple, Anthropic or any other notch app.
        </p>
      </footer>

      <SectionNav items={navItems} />
      <RevealObserver />
    </>
  );
}
