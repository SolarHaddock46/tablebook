import { loadEnv } from "@tablebook/db";
import type { NextConfig } from "next";

loadEnv();

const nextConfig: NextConfig = {
  transpilePackages: ["@tablebook/shared", "@tablebook/db"],
  output: "standalone",
  logging: { incomingRequests: false },
  async redirects() {
    return [
      { source: "/verify-email/:token", destination: "/mobile-link/verify-email?token=:token", permanent: false },
      { source: "/reset-password", destination: "/mobile-link/reset-password", permanent: false },
      { source: "/review", destination: "/mobile-link/review", permanent: false }
    ];
  }
};

export default nextConfig;
