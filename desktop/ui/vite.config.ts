import { svelte } from "@sveltejs/vite-plugin-svelte";
import { defineConfig } from "vitest/config";
import { strings } from "./strings";

export default defineConfig({
  plugins: [svelte(), strings()],
  base: "./",
  server: { port: 5183, strictPort: true, host: "127.0.0.1", fs: { allow: ["../.."] } },
  resolve: process.env["VITEST"] ? { conditions: ["browser"] } : {},
  build: { target: "safari17", assetsInlineLimit: 0, chunkSizeWarningLimit: 900 },
  test: {
    include: ["tests/**/*.test.ts"],
    environment: "./tests/client.ts",
  },
});
