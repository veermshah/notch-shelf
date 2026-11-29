import type { Metadata } from "next";
import { APP_NAME, SITE_URL, TAGLINE } from "./brand";
import "./globals.css";

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: `${APP_NAME}: ${TAGLINE}`,
  description:
    "A free Mac app that turns the notch into a file shelf, weather, battery time left, music controls, a timer and an optional Claude helper. Everything stays on your Mac.",
  icons: { icon: "/icon.png", apple: "/icon.png" },
  alternates: { canonical: "/" },
  openGraph: {
    type: "website",
    url: SITE_URL,
    siteName: APP_NAME,
    title: `${APP_NAME}: ${TAGLINE}`,
    description: "Drop files on your notch, see the weather and how long your battery will last, and ask Claude about your screen.",
    images: [{ url: "/og.png", width: 1200, height: 630, alt: `${APP_NAME}, a notch app for Mac` }],
  },
  twitter: {
    card: "summary_large_image",
    title: `${APP_NAME}: ${TAGLINE}`,
    description: "A free Mac app that turns the notch into a file shelf, weather, battery time left and more.",
    images: ["/og.png"],
  },
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
