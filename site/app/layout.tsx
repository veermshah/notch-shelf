import type { Metadata, Viewport } from "next";
import { Gabarito, Inter } from "next/font/google";
import { APP_NAME, SITE_URL, TAGLINE } from "./brand";
import "./globals.css";

const display = Gabarito({
  subsets: ["latin"],
  weight: ["700"],
  display: "swap",
  variable: "--font-display",
});

// The page speaks in the Mac's own typeface. Inter stands in for it everywhere else.
const body = Inter({
  subsets: ["latin"],
  display: "swap",
  variable: "--font-body",
});

const description =
  "A free Mac app that gives your notch something to do: clipboard history that pastes in one click, a file shelf, music with lyrics, volume and brightness, timers, window snapping and your coding agents. No account, no tracking.";

const short = "One-click clipboard history, a file shelf, music with lyrics, volume and brightness, timers and more, all around your camera. Free.";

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
    description: short,
    images: [{ url: "/og.png", width: 1200, height: 630, alt: `${APP_NAME} on a MacBook standing in the dunes` }],
  },
  twitter: {
    card: "summary_large_image",
    title: `${APP_NAME}: ${TAGLINE}`,
    description: short,
    images: ["/og.png"],
  },
};

export const viewport: Viewport = {
  themeColor: "#101a38",
  colorScheme: "dark",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${display.variable} ${body.variable}`} data-scroll-behavior="smooth">
      <body>{children}</body>
    </html>
  );
}
