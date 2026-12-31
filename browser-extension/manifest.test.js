import { readFileSync } from "node:fs";
import { expect, it } from "vitest";

const manifest = JSON.parse(
  readFileSync(new URL("./manifest.json", import.meta.url), "utf8"),
);

it("gives every version its own background script address", () => {
  // Chrome keeps the previous background script when files are replaced at the
  // same address, while the page scripts are new.
  expect(manifest.background.service_worker).toBe(
    `background.js?v=${manifest.version}`,
  );
});

it("runs inside YouTube Music only", () => {
  // A script on every site would let the extension read and change all of them.
  expect(manifest.content_scripts.flatMap((script) => script.matches)).toEqual([
    "https://music.youtube.com/*",
    "https://music.youtube.com/*",
  ]);
  expect(manifest.host_permissions).toEqual(["http://127.0.0.1:43827/*"]);
});

it("has every text of the settings page in both languages", () => {
  const read = (path) =>
    readFileSync(new URL(path, import.meta.url), "utf8");
  const [en, tr] = ["en", "tr"].map((language) =>
    JSON.parse(read(`./_locales/${language}/messages.json`)),
  );
  const script = read("./options.js");
  const used = [
    ...[...read("./options.html").matchAll(/data-text="(\w+)"/g)].map((m) => m[1]),
    ...[...read("./manifest.json").matchAll(/__MSG_(\w+)__/g)].map((m) => m[1]),
  ];
  expect(Object.keys(tr)).toEqual(Object.keys(en));
  expect(Object.keys(en).filter((name) => !used.includes(name) && !script.includes(`"${name}"`))).toEqual([]);
  expect(used.filter((name) => !en[name]?.message || !tr[name]?.message)).toEqual([]);
  // The store refuses a longer description.
  for (const texts of [en, tr])
    expect(texts.description.message.length).toBeLessThanOrEqual(132);
});

it("translates every state that the background script stores", () => {
  const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
  const background = read("./background.js");
  const states = read("./options.js").match(/const states = \{([^}]+)\}/)[1];
  const texts = [...states.matchAll(/^\s+"?([^":]+)"?: "/gm)].map((m) => m[1]);
  expect(texts).toHaveLength(3);
  for (const text of texts) expect(background).toContain(`"${text}"`);
});
