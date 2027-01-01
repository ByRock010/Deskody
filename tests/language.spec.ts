import { test, expect, type Page } from "@playwright/test";

const section = (page: Page, name: string) =>
  page
    .getByRole("navigation", { name: /^(Ayar bölümleri|Settings sections)$/ })
    .getByRole("button", { name, exact: true })
    .click();
/** The unsaved fade time must survive every change made elsewhere. */
async function setFade(page: Page, value: string) {
  await section(page, "Behavior");
  await page.locator('input[type="range"]').fill(value);
}
async function expectFade(page: Page, value: string, name = "Behavior") {
  await section(page, name);
  await expect(page.locator('input[type="range"]')).toHaveValue(value);
}

// The first test starts as a new installation; the others are existing users.
// A test that stores its own settings must not find these first.
const ownStart = ["fresh installation", "YouTube Music bars"];
test.beforeEach(async ({ page }, info) => {
  if (ownStart.some((title) => info.title.startsWith(title))) return;
  await page.addInitScript(() => {
    if (!localStorage.getItem("deskody-preview-v1"))
      localStorage.setItem("deskody-preview-v1", "{}");
  });
});

test("fresh installation is English; language changes immediately and survives reopening", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Skip introduction" }).click();
  await expect(page.getByRole("heading", { name: "Now" })).toBeVisible();
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "General");
  await page.getByLabel("App language").selectOption("tr");
  await expect(
    page.getByRole("button", { name: "Ayarlar", exact: true }),
  ).toBeVisible();
  await expect(page.locator("html")).toHaveAttribute("lang", "tr");
  await page.reload();
  await expect(page.getByRole("heading", { name: "Şimdi" })).toBeVisible();
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await section(page, "Genel");
  await page.getByLabel("Uygulama dili").selectOption("en");
  await expect(
    page.getByRole("button", { name: "Settings", exact: true }),
  ).toBeVisible();
  await page.reload();
  await expect(page.getByRole("heading", { name: "Now" })).toBeVisible();
  await page.screenshot({
    path: "test-results/english-dashboard.png",
    fullPage: true,
  });
});

test("language saves independently from unfinished settings and failed persistence is visible", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await setFade(page, "2300");
  await section(page, "General");
  await page.getByLabel("App language").selectOption("tr");
  await expectFade(page, "2300", "Davranış");
  const saved = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("deskody-preview-v1")!),
  );
  expect(saved.language).toBe("tr");
  expect(saved.fadeMs).toBe(600);
  await page.evaluate(() => {
    Storage.prototype.setItem = () => {
      throw new Error("Disk full");
    };
  });
  await section(page, "Genel");
  await page.getByLabel("Uygulama dili").selectOption("en");
  await expect(page.getByRole("alert")).toContainText("Disk full");
  await expect(page.getByLabel("Uygulama dili")).toHaveValue("tr");
  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("lang", "tr");
});

test("legacy settings without a language use English and preserve custom rule names", async ({
  page,
}) => {
  await page.addInitScript(() => {
    localStorage.setItem(
      "deskody-preview-v1",
      JSON.stringify({
        rules: [
          {
            id: "custom",
            name: "Ayarlar",
            enabled: true,
            priority: 50,
            matcher: { kind: "app", value: "Code" },
            action: { kind: "play", playlist: null },
          },
        ],
      }),
    );
  });
  await page.goto("/");
  await page.getByRole("button", { name: "Rules", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Edit Ayarlar" }),
  ).toBeVisible();
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
});

test("notch preference saves independently of draft playback settings and survives restart", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  const notch = page.getByRole("switch", {
    name: "Deskody Notch",
    exact: true,
  });
  await expect(notch).toBeChecked();
  await setFade(page, "2200");
  await section(page, "Notch");
  await notch.click();
  await expect(notch).not.toBeChecked();
  await expectFade(page, "2200");
  await section(page, "Notch");
  const saved = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("deskody-preview-v1")!),
  );
  expect(saved.notchEnabled).toBe(false);
  expect(saved.fadeMs).toBe(600);
  await page.reload();
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  await expect(notch).not.toBeChecked();
  await page.evaluate(() => {
    Storage.prototype.setItem = () => {
      throw new Error("Disk full");
    };
  });
  await notch.click();
  await expect(page.getByRole("alert")).toContainText("Disk full");
  await expect(notch).not.toBeChecked();
});

test("collapsed now-playing preference is independent, persists, and preserves dirty fields", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  const toggle = page.getByRole("switch", {
    name: "Show now playing when collapsed",
    exact: true,
  });
  const notch = page.getByRole("switch", {
    name: "Deskody Notch",
    exact: true,
  });
  await expect(toggle).toBeChecked();
  await setFade(page, "2100");
  await section(page, "Notch");
  await toggle.click();
  await expect(toggle).not.toBeChecked();
  await expect(notch).toBeChecked();
  await expectFade(page, "2100");
  await section(page, "Notch");
  const saved = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("deskody-preview-v1")!),
  );
  expect(saved.notchNowPlaying).toBe(false);
  expect(saved.notchEnabled).toBe(true);
  expect(saved.fadeMs).toBe(600);
  await page.reload();
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  await expect(toggle).not.toBeChecked();
  await notch.click();
  await expect(toggle).toBeDisabled();
  await notch.click();
  await expect(toggle).toBeEnabled();
  await expect(toggle).not.toBeChecked();
  await section(page, "General");
  await page.getByLabel("App language").selectOption("tr");
  await section(page, "Notch");
  const translated = page.getByRole("switch", {
    name: "Kapalı notch’ta çalan müziği göster",
    exact: true,
  });
  await expect(translated).not.toBeChecked();
  await page.evaluate(() => {
    Storage.prototype.setItem = () => {
      throw new Error("Disk full");
    };
  });
  await translated.click();
  await expect(page.getByRole("alert")).toContainText("Disk full");
  await expect(translated).not.toBeChecked();
});

test("fullscreen notch is on by default, persists independently, and translates", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  const fullscreen = page.getByRole("switch", {
    name: "Show in fullscreen apps",
    exact: true,
  });
  const notch = page.getByRole("switch", {
    name: "Deskody Notch",
    exact: true,
  });
  await expect(fullscreen).toBeChecked();
  await setFade(page, "2300");
  await section(page, "Notch");
  await fullscreen.click();
  await expect(fullscreen).not.toBeChecked();
  await expectFade(page, "2300");
  await section(page, "Notch");
  const saved = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("deskody-preview-v1")!),
  );
  expect(saved.notchFullscreen).toBe(false);
  expect(saved.fadeMs).toBe(600);
  await page.reload();
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  await expect(fullscreen).not.toBeChecked();
  await notch.click();
  await expect(fullscreen).toBeDisabled();
  await notch.click();
  await expect(fullscreen).toBeEnabled();
  await expect(fullscreen).not.toBeChecked();
  await section(page, "General");
  await page.getByLabel("App language").selectOption("tr");
  await section(page, "Notch");
  const translated = page.getByRole("switch", {
    name: "Tam ekran uygulamalarda göster",
    exact: true,
  });
  await expect(translated).not.toBeChecked();
  await page.evaluate(() => {
    Storage.prototype.setItem = () => {
      throw new Error("Disk full");
    };
  });
  await translated.click();
  await expect(page.getByRole("alert")).toContainText("Disk full");
  await expect(translated).not.toBeChecked();
});

test("live notch bars require opt-in and visible compact controls", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  const live = page.getByRole("switch", { name: "Sync bars to music" });
  await expect(page.getByText(/Shows seven frequency bands/)).toBeVisible();
  const compact = page.getByRole("switch", {
    name: "Show now playing when collapsed",
  });
  await expect(live).not.toBeChecked();
  await setFade(page, "2100");
  await section(page, "Notch");
  await live.click();
  await expect(live).toBeChecked();
  await expectFade(page, "2100");
  await section(page, "Notch");
  await compact.click();
  await expect(live).toBeDisabled();
  await page.reload();
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  await expect(live).toBeChecked();
  await expect(live).toBeDisabled();
  await expectFade(page, "600");
  await section(page, "Notch");
  await compact.click();
  await section(page, "General");
  await page.getByLabel("App language").selectOption("tr");
  await section(page, "Notch");
  await expect(page.getByText(/yedi frekans bandını/)).toBeVisible();
  const translated = page.getByRole("switch", {
    name: "Çubukları müzikle eşleştir",
  });
  await expect(translated).toBeChecked();
  await translated.click();
  await expect(translated).not.toBeChecked();
});

test("YouTube Music bars need an explicit saved browser choice", async ({
  page,
}) => {
  await page.addInitScript(() => {
    if (!localStorage.getItem("deskody-preview-v1")) {
      localStorage.setItem(
        "deskody-preview-v1",
        JSON.stringify({
          provider: "system",
          targetPlayer: "browser:music.youtube.com",
          browserBridge: true,
        }),
      );
    }
  });
  await page.goto("/");
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  const browser = page.getByLabel("YouTube Music browser");
  await expect(browser).toBeHidden();
  await page.getByRole("switch", { name: "Sync bars to music" }).click();
  await expect(browser).toHaveValue("");
  await browser.selectOption("chrome");
  await page.reload();
  await page.getByRole("button", { name: "Settings", exact: true }).click();
  await section(page, "Notch");
  await expect(browser).toHaveValue("chrome");
  await section(page, "General");
  await page.getByLabel("App language").selectOption("tr");
  await section(page, "Notch");
  await page.getByLabel("YouTube Music tarayıcısı").selectOption("");
  await expect(page.getByLabel("YouTube Music tarayıcısı")).toHaveValue("");
});
