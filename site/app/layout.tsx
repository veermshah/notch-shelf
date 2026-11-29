import type { Metadata, Viewport } from "next";
import { Inter, Plus_Jakarta_Sans } from "next/font/google";
import { APP_NAME, SITE_URL, TAGLINE } from "./brand";
import "./globals.css";

const display = Plus_Jakarta_Sans({
  subsets: ["latin"],
  weight: ["600", "700", "800"],
  display: "swap",
  variable: "--font-display",
});

const body = Inter({
  subsets: ["latin"],
  display: "swap",
  variable: "--font-body",
});

const description =
  "A free Mac app that turns the notch into a drop-down panel: a file shelf, music controls, weather, calendar, battery time left, timers and an optional Claude helper. No account, no tracking.";

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: `${APP_NAME}: ${TAGLINE}`,
  description,
  icons: { icon: "/icon.png", apple: "/icon.png" },
  alternates: { canonical: "/" },
  openGraph: {
    type: "website",
    url: SITE_URL,
    siteName: APP_NAME,
    title: `${APP_NAME}: ${TAGLINE}`,
    description:
      "Drop files on your notch, control your music, see the weather and how long your battery will last, and ask Claude about your screen.",
    images: [{ url: "/og.png", width: 1200, height: 630, alt: `${APP_NAME}, a notch app for Mac` }],
  },
  twitter: {
    card: "summary_large_image",
    title: `${APP_NAME}: ${TAGLINE}`,
    description: "A free Mac app that turns the notch into a file shelf, music controls, weather, battery time left and more.",
    images: ["/og.png"],
  },
};

export const viewport: Viewport = {
  themeColor: "#07070b",
  colorScheme: "dark",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${display.variable} ${body.variable}`}>
      <body>{children}</body>
    </html>
  );
}
