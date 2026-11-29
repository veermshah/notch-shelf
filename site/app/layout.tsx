import type { Metadata } from "next";
import { APP_NAME, TAGLINE } from "./brand";
import "./globals.css";

export const metadata: Metadata = {
  title: `${APP_NAME}: ${TAGLINE}`,
  description:
    "A free Mac app that turns the notch into a file shelf, weather, battery time left, music controls, a timer and an optional Claude helper. Everything stays on your Mac.",
  icons: { icon: "/icon.png", apple: "/icon.png" },
  openGraph: {
    title: `${APP_NAME}: ${TAGLINE}`,
    description: "Drop files on your notch, see the weather and how long your battery will last, and ask Claude about your screen.",
    images: ["/icon.png"],
  },
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
