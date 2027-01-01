import { test, expect, type Page } from "@playwright/test";
import { defaultSettings } from "../src/settings";
import type { LoginStart, Snapshot } from "../src/types";

/** Opens the main window with a desktop that answers for the login item. */
async function main(
  page: Page,
  login: LoginStart | null,
  { platform = "macOS", onboardingDone = true } = {},
) {
  const snapshot: Snapshot = {
    settings: { ...defaultSettings(), language: "tr", onboardingDone },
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
      platform,
      capabilities: [],
    },
    players: [],
  };
  await page.addInitScript(
    ({ snapshot, login }) => {
      const desk = {
        login,
        asked: [] as boolean[],
        saved: null as unknown,
        fail: "",
      };
      let id = 0;
      Object.assign(window, {
        isTauri: true,
        desk,
        __TAURI_EVENT_PLUGIN_INTERNALS__: { unregisterListener: () => {} },
        __TAURI_INTERNALS__: {
          transformCallback: () => ++id,
          invoke: async (cmd: string, args: any) => {
            if (cmd === "plugin:event|listen") return args.handler;
            if (cmd === "get_snapshot") return structuredClone(snapshot);
            if (cmd === "update_status")
              return snapshot.permissions.platform === "macOS"
                ? { version: null, phase: "idle", progress: null, error: null }
                : null;
            if (cmd === "login_start") return desk.login;
            if (cmd === "set_login_start") {
              desk.asked.push(args.enabled);
              if (desk.fail) throw desk.fail;
              if (desk.login !== "blocked")
                desk.login = args.enabled ? "on" : "off";
              return desk.login;
            }
            if (cmd === "save_settings") return (desk.saved = args.settings);
          },
        },
      });
    },
    { snapshot, login },
  );
  await page.goto("/");
}
const openSettings = async (page: Page, section = "Genel") => {
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await page
    .getByRole("navigation", { name: "Ayar bölümleri" })
    .getByRole("button", { name: section })
    .click();
};
const atLogin = (page: Page) =>
  page.getByRole("switch", { name: "Mac açılınca başlat" });
const desk = <T>(page: Page, read: (desk: any) => T) =>
  page.evaluate(`(${read})(window.desk)`) as Promise<T>;

test("starting at login is off until the person switches it on", async ({
  page,
}) => {
  await main(page, "off");
  await openSettings(page);
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "false");
  expect(await desk(page, (d) => d.asked)).toEqual([]);
  await atLogin(page).click();
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "true");
  await page.screenshot({ path: "test-results/login-settings.png" });
  // It is kept by macOS, so there is nothing left to save here.
  await expect(page.getByText("Kaydedilmemiş değişiklikler")).toHaveCount(0);
  await atLogin(page).click();
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "false");
  expect(await desk(page, (d) => d.asked)).toEqual([true, false]);
});

test("a change in System Settings shows after returning to the window", async ({
  page,
}) => {
  await main(page, "blocked");
  await openSettings(page);
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "false");
  await expect(page.getByText("Sistem Ayarları’nda kapatılmış.")).toBeVisible();
  await page.evaluate(() => {
    (window as any).desk.login = "on";
    window.dispatchEvent(new Event("focus"));
  });
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "true");
});

test("a refused change explains itself and keeps the switch where it was", async ({
  page,
}) => {
  await main(page, "off");
  await openSettings(page);
  await page.evaluate(() => {
    (window as any).desk.fail =
      "Önce Deskody’yi Uygulamalar klasörüne taşıyıp oradan aç.";
  });
  await atLogin(page).click();
  await expect(page.getByRole("alert")).toContainText("Uygulamalar klasörüne");
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "false");
});

test("Windows offers neither switch", async ({ page }) => {
  await main(page, null, { platform: "Windows" });
  await openSettings(page);
  await expect(page.getByLabel("Uygulama dili")).toBeVisible();
  await expect(atLogin(page)).toHaveCount(0);
  await openSettings(page, "Davranış");
  await expect(
    page.getByRole("switch", { name: "Diğer medya koruması" }),
  ).toBeVisible();
  await expect(
    page.getByRole("switch", { name: "Ekran kilitlenince duraklat" }),
  ).toHaveCount(0);
});

test("pausing on lock is off by default and saved with the other settings", async ({
  page,
}) => {
  await main(page, "off");
  await openSettings(page, "Davranış");
  const lock = page.getByRole("switch", {
    name: "Ekran kilitlenince duraklat",
  });
  await expect(lock).toHaveAttribute("aria-checked", "false");
  await lock.click();
  await lock.scrollIntoViewIfNeeded();
  await page.screenshot({ path: "test-results/lock-settings.png" });
  await page.getByRole("button", { name: "Değişiklikleri kaydet" }).click();
  await expect.poll(() => desk(page, (d) => d.saved?.pauseOnLock)).toBe(true);
});

test("the introduction offers starting at login on its last step", async ({
  page,
}) => {
  await main(page, "off", { onboardingDone: false });
  await page.setViewportSize({ width: 1100, height: 752 });
  await page.getByRole("button", { name: "Kuruluma başla" }).click();
  await page.getByRole("button", { name: "Devam" }).click();
  await page.getByRole("button", { name: "Sonra eklerim" }).click();
  await page.getByRole("button", { name: "Devam" }).click();
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "false");
  await atLogin(page).click();
  await expect(atLogin(page)).toHaveAttribute("aria-checked", "true");
  await page.screenshot({
    path: "test-results/login-onboarding.png",
    animations: "disabled",
  });
});
