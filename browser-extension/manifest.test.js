import { readFileSync } from "node:fs";
import { expect, it } from "vitest";

it("gives every version its own background script address", () => {
  const manifest = JSON.parse(
    readFileSync(new URL("./manifest.json", import.meta.url), "utf8"),
  );
  // Chrome keeps the previous background script when files are replaced at the
  // same address, while the page scripts are new.
  expect(manifest.background.service_worker).toBe(
    `background.js?v=${manifest.version}`,
  );
});
