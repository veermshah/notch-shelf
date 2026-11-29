import type { NextConfig } from "next";
import { VERSION } from "./app/brand";

const nextConfig: NextConfig = {
  async redirects() {
    return [
      // The old address moves to the new name, path and all.
      {
        source: "/:path*",
        has: [{ type: "host", value: "brimstash.veermickey.com" }],
        destination: "https://goldennotch.veermickey.com/:path*",
        permanent: true,
      },
      // The stable link always points at the newest build.
      { source: "/GoldenNotch.dmg", destination: `/GoldenNotch-${VERSION}.dmg`, permanent: false },
      // The app was called Brimstash before 0.8; old download links get the newest build.
      { source: "/:file(Brimstash.*\\.dmg)", destination: `/GoldenNotch-${VERSION}.dmg`, permanent: false },
    ];
  },
  async headers() {
    return [
      {
        source: "/:file(GoldenNotch-.*\\.dmg)",
        headers: [
          { key: "Content-Type", value: "application/x-apple-diskimage" },
          { key: "Content-Disposition", value: "attachment" },
        ],
      },
    ];
  },
};

export default nextConfig;
