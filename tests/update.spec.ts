import { test, expect, type Page } from "@playwright/test";
import { defaultSettings } from "../src/settings";
import type { Snapshot, UpdateStatus } from "../src/types";

const idle: UpdateStatus = {
  version: null,
  phase: "idle",
  progress: null,
  error: null,
};

/** Opens the main window with a desktop that answers for the updater. */
async function main(page: Page, update: UpdateStatus | null = idle) {
  const settings = defaultSettings();
  settings.language = "tr";
  settings.onboardingDone = true;
  const snapshot: Snapshot = {
    settings,
    status: {
      enabled: false,
      context: {
        app: "",
        appId: "",
        title: "",
        url: null,
        document: null,
        isBrowser: false,
        otherAudio: false,
        source: "native",
      },
      player: null,
      decision: "",
      activeRule: null,
      error: null,
      manualOverride: false,
      bridgeConnected: false,
      activity: [],
    },
    permissions: {
      accessibility: true,
      automation: "",
      platform: update ? "macOS" : "Windows",
      capabilities: [],
    },
    players: [],
  };
  await page.addInitScript(
    ({ snapshot, update }) => {
      const callbacks = new Map<number, (event: unknown) => void>();
      const listeners: { event: string; id: number }[] = [];
      let id = 0;
      const harness = {
        calls: [] as string[],
        found: null as string | null,
        fail: "",
        emit: (event: string, payload: unknown) =>
          listeners
            .filter((l) => l.event === event)
            .forEach((l) =>
              callbacks.get(l.id)?.({ event, id: l.id, payload }),
            ),
      };
      Object.assign(window, {
        isTauri: true,
        updateTest: harness,
        __TAURI_EVENT_PLUGIN_INTERNALS__: { unregisterListener: () => {} },
        __TAURI_INTERNALS__: {
          transformCallback: (fn: (event: unknown) => void) => {
            callbacks.set(++id, fn);
            return id;
          },
          invoke: async (cmd: string, args: any) => {
            if (cmd === "plugin:event|listen") {
              listeners.push({ event: args.event, id: args.handler });
              return args.handler;
            }
            if (cmd === "plugin:event|unlisten") return;
            if (cmd === "get_snapshot") return structuredClone(snapshot);
            if (cmd === "update_status") return update;
            harness.calls.push(cmd);
            if (cmd === "save_settings") return args.settings;
            if (cmd === "check_update") {
              if (harness.fail) throw harness.fail;
              return { ...update, version: harness.found };
            }
          },
        },
      });
    },
    { snapshot, update },
  );
  await page.goto("/");
  await expect(settingsLink(page)).toBeVisible();
}
const settingsLink = (page: Page) =>
  page
    .getByRole("navigation", { name: "Ana menü" })
    .getByRole("button", { name: "Ayarlar" });
const section = (page: Page, name: string) =>
  page
    .getByRole("navigation", { name: "Ayar bölümleri" })
    .getByRole("button", { name, exact: true })
    .click();
const emit = (page: Page, event: string, payload: unknown = null) =>
  page.evaluate(
    ([event, payload]) => (window as any).updateTest.emit(event, payload),
    [event, payload] as const,
  );
const installs = (page: Page) =>
  page.evaluate(
    () =>
      (window as any).updateTest.calls.filter(
        (cmd: string) => cmd === "install_update",
      ).length,
  );
const banner = (page: Page) => page.getByRole("region", { name: "Güncelleme" });

test("a new version appears by itself and one click installs it", async ({
  page,
}) => {
  await main(page);
  await expect(banner(page)).toHaveCount(0);
  await emit(page, "deskody://update", { ...idle, version: "9.8.7" });
  await expect(banner(page)).toContainText("Deskody 9.8.7 hazır");
  await page.screenshot({ path: "test-results/update-ready.png" });
  await banner(page).getByRole("button", { name: "Güncelle" }).click();
  await expect.poll(() => installs(page)).toBe(1);

  await emit(page, "deskody://update", {
    ...idle,
    version: "9.8.7",
    phase: "downloading",
    progress: 40,
  });
  await expect(banner(page)).toContainText("İndiriliyor… %40");
  await expect(banner(page).getByRole("progressbar")).toHaveAttribute(
    "aria-valuenow",
    "40",
  );
  await page.screenshot({ path: "test-results/update-downloading.png" });
  await expect(banner(page).getByRole("button")).toHaveCount(0);
  // A request from the menu during the download must not start another one.
  await emit(page, "deskody://update-requested");
  expect(await installs(page)).toBe(1);

  await emit(page, "deskody://update", {
    ...idle,
    version: "9.8.7",
    phase: "installing",
  });
  await expect(banner(page)).toContainText("Kuruluyor");
});

test("a version found before the window opened is offered", async ({
  page,
}) => {
  await main(page, { ...idle, version: "9.8.7" });
  await expect(banner(page)).toContainText("Deskody 9.8.7 hazır");
});

test("a failed update explains itself and can be repeated", async ({
  page,
}) => {
  await main(page, {
    ...idle,
    version: "9.8.7",
    error: "Güncelleme doğrulanamadı ve kurulmadı.",
  });
  await expect(banner(page).getByRole("alert")).toContainText(
    "Güncelleme doğrulanamadı ve kurulmadı.",
  );
  await banner(page).getByRole("button", { name: "Yeniden dene" }).click();
  await expect.poll(() => installs(page)).toBe(1);
});

test("unsaved settings are not lost to the restart", async ({ page }) => {
  await main(page, { ...idle, version: "9.8.7" });
  await settingsLink(page).click();
  await section(page, "Tarayıcı");
  await page.getByRole("switch", { name: "Tarayıcı köprüsü" }).click();
  await expect(page.getByText("Kaydedilmemiş değişiklikler")).toBeVisible();
  await banner(page).getByRole("button", { name: "Güncelle" }).click();
  await expect(page.getByRole("alert")).toContainText(
    "Güncellemeden önce değişikliklerini kaydet ya da vazgeç.",
  );
  expect(await installs(page)).toBe(0);
  await page.getByRole("button", { name: "Değişiklikleri kaydet" }).click();
  await expect(page.getByText("Kaydedilmemiş değişiklikler")).toHaveCount(0);
  await banner(page).getByRole("button", { name: "Güncelle" }).click();
  await expect.poll(() => installs(page)).toBe(1);
});

test("the menu starts the same update", async ({ page }) => {
  await main(page, { ...idle, version: "9.8.7" });
  await expect(banner(page)).toBeVisible();
  await emit(page, "deskody://update-requested");
  await expect.poll(() => installs(page)).toBe(1);
});

test("settings check for a new version on request", async ({ page }) => {
  await main(page);
  await settingsLink(page).click();
  await section(page, "Genel");
  const check = page.getByRole("button", { name: "Güncellemeleri denetle" });
  await check.click();
  await expect(page.getByRole("status")).toContainText("Deskody güncel.");
  await page.evaluate(() => {
    (window as any).updateTest.fail =
      "Güncelleme denetlenemedi. İnternet bağlantını kontrol edip yeniden dene.";
  });
  await check.click();
  await expect(page.getByRole("alert")).toContainText(
    "Güncelleme denetlenemedi",
  );
  await page.evaluate(() => {
    (window as any).updateTest.fail = "";
    (window as any).updateTest.found = "9.8.7";
  });
  await check.click();
  await expect(banner(page)).toContainText("Deskody 9.8.7 hazır");
});

test("systems without in-app updates show none of it", async ({ page }) => {
  await main(page, null);
  await settingsLink(page).click();
  await section(page, "Genel");
  await expect(page.getByLabel("Uygulama dili")).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Güncellemeleri denetle" }),
  ).toHaveCount(0);
  await expect(banner(page)).toHaveCount(0);
});
