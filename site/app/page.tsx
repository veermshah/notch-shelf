import { APP_NAME, DOWNLOAD_URL, VERSION } from "./brand";
import { Glyph } from "./demo/glyphs";
import { AgentsScene, BuddyScene, ClipboardScene, GlanceScene, KeysScene, MusicScene, ShelfScene, SnapScene } from "./demo/Scenes";
import Stage from "./demo/Stage";

const lists: { title: string; items: string[] }[] = [
  {
    title: "Your day",
    items: [
      "Weather, your next event and battery time left on one page",
      "Join a video call from the notch, after a look in the mirror",
      "Timers, a stopwatch, focus rounds and world clocks",
      "Notes, to-dos, and a teleprompter right under the camera",
      "Reminders to rest your eyes",
    ],
  },
  {
    title: "Files and screenshots",
    items: [
      "Watch a download fill up, then find it on the shelf",
      "AirDrop, zip or convert what’s on the shelf",
      "Your latest screenshots, ready to drag out",
      "Emails, card numbers and keys blacked out before you share one",
      "Copy text straight off the screen",
    ],
  },
  {
    title: "Around the Mac",
    items: [
      "One field for apps, files, commands and sums",
      "“Buddy, open Notes”, with no keys held",
      "A volume slider for each app that’s making sound",
      "Bluetooth devices with their battery",
      "Processor, memory, network and heat",
      "Keep the Mac awake while something runs",
    ],
  },
  {
    title: "How it feels",
    items: [
      "Swipe down to open, up to close, sideways to change songs",
      "Your sections, in the order you use them",
      "On every display, with or without a notch",
      "Text snippets and window shortcuts for the keyboard",
      "A player on the lock screen, still experimental",
    ],
  },
];

const online: { name: string; to: string; what: string; on: boolean }[] = [
  { name: "Weather", to: "Open-Meteo", what: "Your location rounded to about 1 km, or the city you typed instead.", on: true },
  { name: "Update check", to: "this website", what: "The app’s name and version, when it opens and every three hours.", on: true },
  { name: "Claude usage", to: "Anthropic", what: "The sign-in Claude Code keeps on your Mac, to read how much of your plan is left. Only if you use Claude Code.", on: true },
  { name: "Connection time", to: "1.1.1.1", what: "An empty connection, to time it, while you look at the System section.", on: true },
  { name: "Lyrics", to: "lrclib.net", what: "The song’s title, artist, album and length.", on: false },
  { name: "Spotify covers", to: "Spotify", what: "A request for the album’s picture.", on: false },
  { name: "Buddy", to: "Anthropic", what: "What you ask, your screen or the part you circled, and which app you’re in, with your own API key.", on: false },
  { name: "Autocomplete", to: "Anthropic", what: "The text just before your cursor, with your own API key.", on: false },
  { name: "Buddy’s ElevenLabs voice", to: "ElevenLabs", what: "The words Buddy says out loud, with your own key.", on: false },
  { name: "Buddy’s natural voice", to: "GitHub", what: "One download of the voice. After that it speaks on your Mac.", on: false },
];

const steps = [
  { title: "Open the download", body: `GoldenNotch-${VERSION}.dmg opens a small window.` },
  { title: "Drag it into Applications", body: "Drop GoldenNotch on the folder beside it." },
  {
    title: "Let it open the first time",
    body: "macOS stops it once, because this early version isn’t notarized by Apple yet. Go to System Settings, Privacy & Security and click Open Anyway.",
  },
  { title: "Pick what you want", body: "A short tour asks about the main permissions, and you can say no to all of them. Anything else asks when you first use it." },
];

const questions = [
  {
    q: "Which Macs does it work on?",
    a: "Any Mac with macOS 13 or later, Apple silicon or Intel. Without a notch, a thin black lip at the top of the screen does the same job. A few extras need more: a volume slider for each app needs macOS 14.2, letting Buddy see the screen needs macOS 14, and Buddy’s natural voice needs Apple silicon.",
  },
  {
    q: "Is it really free?",
    a: "Yes. There’s nothing to buy and no account to make. Buddy and autocomplete use your own Anthropic API key, so Anthropic bills you for what you ask. Both stay off until you turn them on and add a key.",
  },
  {
    q: "Why does it ask for Accessibility?",
    a: "macOS wants that permission before an app may press keys or move windows for you. GoldenNotch uses it to paste what you click, and, if you turn them on, for the volume and brightness keys, window snapping, snippets, autocomplete, Hold Command-Q and what Buddy reads or does. Without it, clicking a clipboard item copies it and you press Command-V yourself.",
  },
  {
    q: "Where does my clipboard history go?",
    a: "Into a file on your Mac that only your account can read. Keys and tokens are kept in your Keychain instead and shown masked. Copies from password managers are skipped, and you can add any app to that list. Clipboard history is off until you turn it on.",
  },
  {
    q: "Does the shelf copy my files?",
    a: "No. It remembers where each file is, so nothing is doubled and nothing moves until you drop it somewhere.",
  },
  {
    q: "Does it drain the battery?",
    a: "It’s built not to. The music bars don’t keep the processor busy, the system numbers are read only while you look at them, and the app keeps a log of its own energy use so a costly feature gets found.",
  },
];

export default function Home() {
  return (
    <>
      <a className="skip" href="#features">
        Skip to the features
      </a>
      <Stage />
      <main id="top">
        <header className="hero" data-time="day">
          <div className="hero-top">
            <img src="/icon.png" alt="" width={34} height={34} />
            {APP_NAME}
          </div>
          <div className="hero-text">
            <h1>Give your notch something to do</h1>
            <p>
              GoldenNotch puts your music, clipboard, files, timers and coding agents around the camera on your Mac. Point at the notch and it opens.
              Try it on this one.
            </p>
            <a className="get" href={DOWNLOAD_URL} download>
              <Glyph name="apple" size={20} />
              Download for Mac
            </a>
            <p className="fine">Free, for macOS 13 or later</p>
          </div>
        </header>

        <div id="features">
          <MusicScene />
          <ClipboardScene />
          <ShelfScene />
          <KeysScene />
          <SnapScene />
          <AgentsScene />
          <BuddyScene />
          <GlanceScene />
        </div>

        <section className="sheet" id="more" data-time="night" aria-labelledby="more-title">
          <h2 id="more-title">There’s more in there</h2>
          <p>Turn on what you’ll use and leave the rest off.</p>
          <div className="lists">
            {lists.map((list) => (
              <div key={list.title}>
                <h3>{list.title}</h3>
                <ul>
                  {list.items.map((item) => (
                    <li key={item}>{item}</li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
        </section>

        <section className="sheet privacy" id="privacy" data-time="night" aria-labelledby="privacy-title">
          <div>
            <h2 id="privacy-title">You decide what goes online</h2>
            <p>
              There’s no account, no analytics and no tracking. This is everything GoldenNotch can send, and how each one is set when you install it.
              Your files, notes, clipboard, calendar and voice stay on your Mac.
            </p>
          </div>
          <div className="window settings">
            <div className="window-bar">
              <i />
              <i />
              <i />
              <span>What goes online</span>
            </div>
            <dl className="settings-rows">
              {online.map((row) => (
                <div key={row.name}>
                  <dt>
                    {row.name}
                    <span>to {row.to}</span>
                  </dt>
                  <dd>{row.what}</dd>
                  <dd className="state">
                    {row.on ? "On" : "Off"}
                    <span className={row.on ? "switch on" : "switch"} aria-hidden="true" />
                  </dd>
                </div>
              ))}
            </dl>
          </div>
        </section>

        <section className="sheet install" id="install" data-time="night" aria-labelledby="install-title">
          <div>
            <h2 id="install-title">Set up in about a minute</h2>
            <ol className="steps">
              {steps.map((step) => (
                <li key={step.title}>
                  <h3>{step.title}</h3>
                  <p>{step.body}</p>
                </li>
              ))}
            </ol>
          </div>
          <div className="window disk" aria-hidden="true">
            <div className="window-bar">
              <i />
              <i />
              <i />
              <span>{APP_NAME}</span>
            </div>
            <div className="disk-body">
              <div className="disk-app">
                <img src="/icon.png" alt="" width={96} height={96} />
                {APP_NAME}
              </div>
              <div>
                <svg className="folder" viewBox="0 0 96 96">
                  <path d="M8 22a8 8 0 0 1 8-8h19c3 0 5 1 7 3l5 5h33a8 8 0 0 1 8 8v8H8z" fill="#2f8fe0" />
                  <rect x="6" y="29" width="84" height="54" rx="8" fill="#5bb6f7" />
                  <path d="M6 37a8 8 0 0 1 8-8h68a8 8 0 0 1 8 8v2H6z" fill="#8ccffc" />
                  <path d="m48 40 6 28m-6-28-14 28m-3-9h34" fill="none" stroke="#2c86d3" strokeWidth="5" strokeLinecap="round" />
                </svg>
                Applications
              </div>
            </div>
          </div>
        </section>

        <section className="sheet questions" id="questions" data-time="night" aria-labelledby="questions-title">
          <h2 id="questions-title">Questions</h2>
          <div>
            {questions.map((item) => (
              <details key={item.q}>
                <summary>{item.q}</summary>
                <p>{item.a}</p>
              </details>
            ))}
          </div>
        </section>

        <section className="closing" data-time="day" aria-labelledby="closing-title">
          <img src="/icon.png" alt="" width={210} height={210} />
          <h2 id="closing-title">Good morning, notch</h2>
          <a className="get" href={DOWNLOAD_URL} download>
            <Glyph name="apple" size={20} />
            Download for Mac
          </a>
          <p>Version {VERSION}, free, for macOS 13 or later</p>
        </section>
      </main>
      <footer>
        <p>{APP_NAME} by Veer Shah. Not affiliated with Apple, Anthropic or any other notch app.</p>
        <nav aria-label="Footer">
          <a href="#features">Features</a>
          <a href="#privacy">Privacy</a>
          <a href="#install">Install</a>
          <a href="#questions">Questions</a>
        </nav>
      </footer>
    </>
  );
}
