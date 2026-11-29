import type { NextConfig } from "next";
import { VERSION } from "./app/brand";

const nextConfig: NextConfig = {
  async redirects() {
    return [
      // The stable link always points at the newest build.
      { source: "/Brimstash.dmg", destination: `/Brimstash-${VERSION}.dmg`, permanent: false },
    ];
  },
  async headers() {
    return [
      {
        source: "/:file(Brimstash-.*\\.dmg)",
        headers: [
          { key: "Content-Type", value: "application/x-apple-diskimage" },
          { key: "Content-Disposition", value: "attachment" },
        ],
      },
    ];
  },
};

export default nextConfig;
