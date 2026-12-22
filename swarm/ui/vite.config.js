import { copyFileSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { svelte } from "@sveltejs/vite-plugin-svelte";
import tailwindcss from "@tailwindcss/vite";
import { defineConfig, searchForWorkspaceRoot } from "vite";
import { replayCatalog } from "./replay_catalog.js";
import { tacticalAssets } from "../web/hosting.mjs";

const web = resolve(import.meta.dirname, "../web");
const staticFiles = ["manifest.webmanifest", "control-192.png", "control-512.png"];
const runtimeFiles = ["engine-version.json", "control_vm.mjs", "replay.mjs", "protocol.mjs", ...tacticalAssets];
const headers = {
  "Cross-Origin-Opener-Policy": "same-origin",
  "Cross-Origin-Embedder-Policy": "require-corp",
};

export default defineConfig({
  publicDir: false,
  plugins: [
    svelte(),
    tailwindcss(),
    {
      name: "swarm-shell",
      resolveId(id) {
        if (id === "virtual:replay-catalog") return "\0virtual:replay-catalog";
      },
      load(id) {
        if (id !== "\0virtual:replay-catalog") return;
        const source = resolve(import.meta.dirname, "../../rust/data/board_game_catalog.json");
        this.addWatchFile(source);
        const catalog = replayCatalog(JSON.parse(readFileSync(source, "utf8")));
        return `export default ${JSON.stringify(catalog)};`;
      },
      configureServer(server) {
        server.middlewares.use((request, response, next) => {
          const path = request.url.split("?")[0];
          if (["/control.html", "/swarm.html"].includes(path)) request.url = "/index.html";
          if (staticFiles.includes(path.slice(1))) {
            response.setHeader("Content-Type", path.endsWith(".png") ? "image/png" : "application/manifest+json");
            response.end(readFileSync(resolve(web, path.slice(1))));
            return;
          }
          next();
        });
      },
      writeBundle({ dir }) {
        const index = resolve(dir, "index.html");
        for (const page of ["control.html", "swarm.html"]) copyFileSync(index, resolve(dir, page));
        for (const asset of staticFiles) copyFileSync(resolve(web, asset), resolve(dir, asset));
      },
    },
  ],
  server: {
    headers,
    proxy: {
      "^/(rooms/|blobs/|turn-credentials$)": { target: "http://127.0.0.1:8787", ws: true },
      [`^/(?:out/|engine/|rust_wasm/|(?:${runtimeFiles.map((name) => name.replace(".", "\\.")).join("|")})(?:\\?|$))`]:
        { target: "http://127.0.0.1:8787" },
    },
    fs: { allow: [searchForWorkspaceRoot(import.meta.dirname), web] },
  },
  preview: { headers },
  build: {
    outDir: "../dist",
    emptyOutDir: false,
    rollupOptions: {
      input: {
        index: resolve(import.meta.dirname, "index.html"),
        observer: resolve(import.meta.dirname, "observer.html"),
        controller: resolve(import.meta.dirname, "controller.html"),
      },
    },
  },
});
