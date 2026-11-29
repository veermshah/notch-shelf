import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  async headers() {
    return [
      {
        source: "/Brimstash.dmg",
        headers: [
          { key: "Content-Type", value: "application/x-apple-diskimage" },
          { key: "Content-Disposition", value: 'attachment; filename="Brimstash.dmg"' },
        ],
      },
    ];
  },
};

export default nextConfig;
