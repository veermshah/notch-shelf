import { APP_NAME, DOWNLOAD_URL, TAGLINE, VERSION } from "./brand";

const features = [
  {
    icon: "📥",
    title: "A shelf in your notch",
    body: "Drag any file to the top of your screen and the notch holds it. Drag it out into another app or folder later, AirDrop it, or let it expire after a day.",
  },
  {
    icon: "⛅",
    title: "Weather at a glance",
    body: "Current temperature, conditions and today's high and low. Uses a rough location (about 1 km) or a city you pick.",
  },
  {
    icon: "🔋",
    title: "How long your battery will last",
    body: "Battery percent with the time left on battery, or the time until full while charging. A quick flash when you plug in or run low.",
  },
  {
    icon: "🎵",
    title: "Now playing",
    body: "Music or Spotify, with play, pause, skip and a progress bar. A little equalizer dances beside the notch while something plays.",
  },
  {
    icon: "📅",
    title: "What's next today",
    body: "The rest of today's events from your Calendar, right under the notch.",
  },
  {
    icon: "⏱️",
    title: "Timers and more",
    body: "One-click timers that count down beside the notch, clipboard history that skips passwords, and a camera mirror for a quick check before a call.",
  },
];

const steps = [
  { title: "Download", body: "Get the .dmg and open it." },
  { title: "Drag to Applications", body: "Drop the app on the Applications folder." },
  { title: "First open", body: "Open it, then in System Settings, Privacy & Security, click Open Anyway. You only do this once." },
  { title: "Follow the tour", body: "A short welcome walks you through each permission. Every one is optional." },
];

const faqs = [
  {
    q: "Can I drag files onto my notch?",
    a: "Yes. Drag a file to the notch and it opens and holds it. It's a reference to your file, not a copy, so nothing is duplicated.",
  },
  {
    q: "Does it show how many hours my battery will last?",
    a: "Yes. It shows the time left on battery straight from macOS, or the time until full when you're charging.",
  },
  {
    q: "What leaves my Mac?",
    a: "Only a rough location for the weather (sent to the free Open-Meteo service), and, if you turn on Buddy, your question and a screenshot sent to Anthropic when you ask. No accounts, analytics or tracking.",
  },
  {
    q: "What if my Mac doesn't have a notch?",
    a: "It still works. A thin bar at the top center of the screen stands in for the notch.",
  },
  {
    q: "Why does macOS warn me the first time?",
    a: "This early version isn't notarized by Apple yet. Use Open Anyway in System Settings, Privacy & Security once and it opens normally after that.",
  },
];

export default function Home() {
  return (
    <main>
      <nav className="nav">
        <div className="brand">
          <img src="/icon.png" alt="" width={28} height={28} />
          <span>{APP_NAME}</span>
        </div>
        <a className="btn small" href={DOWNLOAD_URL} download>
          Download
        </a>
      </nav>

      <section className="hero">
        <div className="screen">
          <div className="notch">
            <div className="panel">
              <div className="tile">
                <span className="big">72°</span>
                <span className="muted">Sunny</span>
              </div>
              <div className="tile">
                <span className="big">84%</span>
                <span className="muted">5h 10m left</span>
              </div>
              <div className="tile files">
                <span className="file f1" />
                <span className="file f2" />
                <span className="file f3" />
              </div>
            </div>
          </div>
        </div>
        <h1>{TAGLINE}</h1>
        <p className="lead">
          {APP_NAME} turns the notch into a tiny command center. Hover to open it. Drop files on it. See the weather, how long
          your battery will last, what's playing and what's next.
        </p>
        <div className="cta">
          <a className="btn" href={DOWNLOAD_URL} download>
            Download for Mac
          </a>
          <span className="muted">Free. Version {VERSION}. macOS 13 or later, Apple silicon and Intel.</span>
        </div>
      </section>

      <section className="grid">
        {features.map((f) => (
          <article key={f.title} className="card">
            <div className="icon">{f.icon}</div>
            <h3>{f.title}</h3>
            <p>{f.body}</p>
          </article>
        ))}
      </section>

      <section className="buddy">
        <div>
          <span className="pill">Optional</span>
          <h2>Ask Claude about your screen</h2>
          <p>
            Hold Control, Option and Space and ask out loud, like "how do I turn on dark mode here?" Claude sees the screen
            under your pointer, answers in the notch, reads it aloud, and a cursor flies to the button you need.
          </p>
          <p className="muted">
            Off until you turn it on. Bring your own Anthropic API key, stored in your Mac's Keychain. Your voice is transcribed
            on your Mac.
          </p>
        </div>
        <div className="chat">
          <div className="bubble you">How do I share this file with Sam?</div>
          <div className="bubble claude">Click Share at the top right of the window, then pick Messages and type Sam's name.</div>
          <div className="pointer">↖ Share</div>
        </div>
      </section>

      <section className="privacy">
        <h2>Private by design</h2>
        <ul>
          <li>No account, no analytics, no tracking.</li>
          <li>Your shelf, settings and history stay on your Mac.</li>
          <li>Weather uses a location rounded to about 1 km.</li>
          <li>Buddy only sends anything when you ask it something.</li>
        </ul>
      </section>

      <section className="install" id="install">
        <h2>Install in a minute</h2>
        <ol>
          {steps.map((s, i) => (
            <li key={s.title}>
              <span className="num">{i + 1}</span>
              <div>
                <h3>{s.title}</h3>
                <p>{s.body}</p>
              </div>
            </li>
          ))}
        </ol>
      </section>

      <section className="faq">
        <h2>Questions</h2>
        {faqs.map((f) => (
          <details key={f.q}>
            <summary>{f.q}</summary>
            <p>{f.a}</p>
          </details>
        ))}
      </section>

      <footer>
        <span>
          {APP_NAME} by Veer Shah. Not affiliated with Apple or Anthropic.
        </span>
        <a href={DOWNLOAD_URL} download>
          Download
        </a>
      </footer>
    </main>
  );
}
