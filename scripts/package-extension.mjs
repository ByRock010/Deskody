// Writes the extension for each browser to dist-extensions/.
//   --store: also the ZIP to upload to the Chrome Web Store
import { spawnSync } from "node:child_process";
import { cp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const files = [
  "_locales",
  "background.js",
  "icons",
  "media-target.js",
  "music.js",
  "music-page.js",
  "options.html",
  "options.css",
  "options.js",
];
const manifest = JSON.parse(
  await readFile("browser-extension/manifest.json", "utf8"),
);
const store = process.argv.includes("--store");
for (const browser of ["chromium", "firefox", ...(store ? ["store"] : [])]) {
  const destination = resolve("dist-extensions", browser);
  // A file that an earlier version had must not stay in the package.
  await rm(destination, { recursive: true, force: true });
  await mkdir(destination, { recursive: true });
  const config = structuredClone(manifest);
  const included = [...files];
  if (browser === "firefox") {
    config.background = { scripts: ["background.js"], type: "module" };
    config.browser_specific_settings = {
      gecko: { id: "bridge@musicoptimizer.dev", strict_min_version: "128.0" },
    };
    delete config.minimum_chrome_version;
    // Only Chrome is known to keep the background script running without it.
    config.content_scripts.push({
      matches: ["http://*/*", "https://*/*"],
      js: ["heartbeat.js"],
    });
    included.push("heartbeat.js");
  }
  // The store replaces the whole extension, so the address needs no version.
  if (browser === "store") config.background.service_worker = "background.js";
  await Promise.all(
    included.map((file) =>
      cp(resolve("browser-extension", file), resolve(destination, file), {
        recursive: true,
        filter: (path) => !path.endsWith(".DS_Store"),
      }),
    ),
  );
  await writeFile(
    resolve(destination, "manifest.json"),
    JSON.stringify(config, null, 2) + "\n",
  );
  console.log(`${browser}: ${destination}`);
}
if (store) {
  const zip = resolve(
    "dist-extensions",
    `Deskody-Bridge-${manifest.version}-Web-Store.zip`,
  );
  await rm(zip, { force: true });
  const result = spawnSync("zip", ["-q", "-X", "-r", zip, "."], {
    cwd: resolve("dist-extensions/store"),
    stdio: "inherit",
  });
  if (result.status !== 0) throw new Error("zip failed");
  console.log(`Chrome Web Store: ${zip}`);
}
