import { readFileSync } from "node:fs";
const { version } = JSON.parse(
  readFileSync(new URL("../package.json", import.meta.url), "utf8"),
);
import { test, expect, type Page } from "@playwright/test";
import { defaultSettings } from "../src/settings";
import type { SearchCover } from "../src/types";

const section = (page: Page, name: string) =>
  page
    .getByRole("navigation", { name: "Ayar bölümleri" })
    .getByRole("button", { name, exact: true })
    .click();

// Existing Turkish users keep their chosen language and their own rule names.
test.beforeEach(async ({ page }) => {
  const settings = defaultSettings();
  settings.language = "tr";
  settings.onboardingDone = true;
  settings.rules.at(-1)!.name = "Ders çalışma";
  await page.addInitScript((settings) => {
    if (!localStorage.getItem("deskody-preview-v1"))
      localStorage.setItem("deskody-preview-v1", JSON.stringify(settings));
  }, settings);
});

test("create, persist and delete a context rule through the interface", async ({
  page,
}) => {
  await page.goto("/");
  await expect(page.getByText("Web önizlemesi ·")).toBeVisible();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Yeni kural", exact: true }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Kural adı").fill("Araştırma");
  await dialog.getByLabel("Şu bağlamda").selectOption("domain");
  await dialog.getByLabel("Eşleşme", { exact: true }).fill("example.com");
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toHaveCount(0);
  await page.reload();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Araştırma düzenle" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Araştırma düzenle" }).click();
  await dialog.getByRole("button", { name: "Sil", exact: true }).click();
  await expect(dialog).toHaveCount(0);
  await page.reload();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Araştırma düzenle" }),
  ).toHaveCount(0);
});

test("playlist remains editable with another source and persists on Apply", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await page.getByRole("button", { name: "Diğer oynatıcılar" }).click();
  await page
    .getByLabel("Kontrol edilecek oynatıcı")
    .selectOption("browser:music.youtube.com");
  await page.getByRole("button", { name: "Değişiklikleri kaydet" }).click();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  const dialog = page.getByRole("dialog");
  const input = dialog.getByLabel("Müzik bağlantısı", { exact: false });
  await expect(input).toBeHidden();
  await dialog.getByText("Bağlantı yapıştır", { exact: true }).click();
  await expect(input).toBeEditable();
  await input.fill(
    "https://open.spotify.com/playlist/1234567890123456789012?si=test",
  );
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toHaveCount(0);
  await expect(
    page.getByRole("button", { name: "Değişiklikleri kaydet" }),
  ).toHaveCount(0);
  await page.reload();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  await expect(input).toBeHidden();
  await dialog.getByText("Bağlantıyı düzenle", { exact: true }).click();
  await expect(input).toHaveValue(
    "https://open.spotify.com/playlist/1234567890123456789012?si=test",
  );
  await expect(
    dialog.getByText("YouTube Music şarkı, liste, radyo", { exact: false }),
  ).toBeVisible();
});

test("failed save keeps the edited rule open for retry", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Yeni kural" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Kural adı").fill("Kaybolmamalı");
  await dialog.getByText("Listede olmayan bir uygulama ekle").click();
  await dialog.getByLabel("Uygulama adı veya kimliği").fill("Code");
  await dialog.getByRole("button", { name: "Ekle", exact: true }).click();
  await page.evaluate(() => {
    Storage.prototype.setItem = () => {
      throw new Error("Disk dolu");
    };
  });
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toBeVisible();
  await expect(dialog.getByLabel("Kural adı")).toHaveValue("Kaybolmamalı");
  await expect(dialog.getByRole("alert")).toContainText("kaydedilemedi");
});

test("Spotify shared track link saves and survives reopening the rule", async ({
  page,
}) => {
  const link =
    "https://open.spotify.com/track/4LhgwcTWwJQc6DFTkLXVEc?si=074c6afa0721455b";
  await page.goto("/");
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  const dialog = page.getByRole("dialog");
  const input = dialog.getByLabel("Müzik bağlantısı");
  await expect(input).toBeHidden();
  await dialog.getByText("Bağlantı yapıştır", { exact: true }).press("Enter");
  await input.fill("invalid");
  await dialog.getByText("Bağlantıyı düzenle", { exact: true }).click();
  await expect(input).toBeHidden();
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog.getByRole("alert")).toBeVisible();
  await expect(input).toBeFocused();
  await input.fill(link);
  await dialog.getByText("Bağlantıyı düzenle", { exact: true }).click();
  await expect(input).toBeHidden();
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toHaveCount(0);
  await page.reload();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  await expect(
    dialog.getByLabel("Müzik bağlantısı", { exact: false }),
  ).toHaveValue(link);
});

test("escape closes modal and preview never pretends to control the OS", async ({
  page,
}) => {
  await page.goto("/");
  await expect(
    page.getByRole("switch", { name: "Otomasyonu etkinleştir" }),
  ).toBeDisabled();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Yeni kural" }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await section(page, "İzinler");
  await expect(page.getByRole("button", { name: "İzin ver" })).toBeDisabled();
});

test("responsive dashboard has no horizontal overflow", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "Şimdi" })).toBeVisible();
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
  await page.screenshot({ path: "test-results/mobile.png", fullPage: true });
});

test("desktop dashboard renders without browser errors", async ({ page }) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await page.setViewportSize({ width: 1280, height: 900 });
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "Şimdi" })).toBeVisible();
  await expect(page).toHaveTitle("Deskody");
  await page.screenshot({ path: "test-results/desktop.png", fullPage: true });
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await section(page, "Genel");
  await expect(page.locator(".version")).toHaveText(`Deskody ${version}`);
  expect(errors).toEqual([]);
});

test("the user's YouTube Music watch-plus-playlist link is accepted and persisted", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  const dialog = page.getByRole("dialog");
  const url =
    "https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg";
  await dialog.getByText("Bağlantı yapıştır", { exact: true }).click();
  await dialog.getByLabel("Müzik bağlantısı", { exact: false }).fill(url);
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toHaveCount(0);
  await page.reload();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  await expect(
    dialog.getByLabel("Müzik bağlantısı", { exact: false }),
  ).toHaveValue(url);
});

test("search and select multiple installed apps, persist, edit and retain missing apps", async ({
  page,
}) => {
  await page.goto("/");
  // A fixture at the IPC boundary; the web preview never claims to scan installed apps.
  await page.evaluate(async () => {
    const path = "/src/bridge.ts";
    const { api } = await import(path);
    api.applications = async () => [
      { id: "com.microsoft.VSCode", name: "Visual Studio Code", aliases: [] },
      { id: "com.apple.Preview", name: "Preview", aliases: [] },
      { id: "com.microsoft.Word", name: "Microsoft Word", aliases: [] },
    ];
  });
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await page.getByRole("button", { name: "Yeni kural" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Kural adı").fill("Ortak çalışma");
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog.getByRole("alert")).toContainText("uygulama seçin");
  const search = dialog.getByRole("searchbox", { name: "Uygulamalarda ara" });
  await search.fill("code");
  await dialog.getByRole("checkbox", { name: "Visual Studio Code" }).check();
  await search.fill("preview");
  await dialog.getByRole("checkbox", { name: "Preview", exact: true }).check();
  await expect(dialog.getByText("2 seçili", { exact: true })).toBeVisible();
  await expect(dialog.getByRole("alert")).toHaveCount(0);
  await expect(
    dialog.getByRole("button", { name: "Visual Studio Code seçimini kaldır" }),
  ).toBeVisible();
  await dialog.getByText("Bağlantı yapıştır", { exact: true }).click();
  await dialog
    .getByLabel("Müzik bağlantısı", { exact: false })
    .fill("https://music.youtube.com/watch?v=LkoXilp7FPY");
  await page.screenshot({
    path: "test-results/app-picker.png",
    fullPage: true,
  });
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toHaveCount(0);
  await page.reload();
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  await expect(
    page.getByText("Visual Studio Code veya Preview açılınca", {
      exact: false,
    }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Ortak çalışma düzenle" }).click();
  // Discovery unavailable after reload: selected IDs and labels still survive.
  await expect(dialog.getByText("2 seçili", { exact: true })).toBeVisible();
  await dialog
    .getByRole("button", { name: "Preview seçimini kaldır", exact: true })
    .click();
  await expect(dialog.getByText("1 seçili", { exact: true })).toBeVisible();
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  const stored = await page.evaluate(() =>
    JSON.parse(localStorage.getItem("deskody-preview-v1")!).rules.find(
      (r: { name: string }) => r.name === "Ortak çalışma",
    ),
  );
  expect(stored.matcher.value.map((a: { id: string }) => a.id)).toEqual([
    "com.microsoft.VSCode",
  ]);
  expect(stored.action.playlist).toContain("LkoXilp7FPY");
});

test("Spotify search ignores late results and saves just the selected track and label", async ({
  page,
}) => {
  await page.goto("/");
  await page.evaluate(async () => {
    const path = "/src/bridge.ts";
    const { api } = await import(path);
    const cover = (sky: string, sun: string) => {
      const canvas = document.createElement("canvas");
      canvas.width = canvas.height = 80;
      const ctx = canvas.getContext("2d")!;
      const gradient = ctx.createLinearGradient(0, 0, 0, 80);
      gradient.addColorStop(0, sky);
      gradient.addColorStop(1, sun);
      ctx.fillStyle = gradient;
      ctx.fillRect(0, 0, 80, 80);
      ctx.fillStyle = sun;
      ctx.beginPath();
      ctx.arc(40, 36, 19, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = "#192330";
      for (let x = 0; x < 80; x += 4)
        ctx.fillRect(x, 47 + Math.sin(x) * 9, 4, 50);
      return canvas.toDataURL();
    };
    const first = "https://open.spotify.com/track/1234567890123456789012";
    const second = "https://open.spotify.com/track/abcdefghijklmnopqrstuv";
    api.searchTracks = async (
      source: string,
      kind: string,
      query: string,
      onCover: (event: SearchCover) => void,
    ) => {
      if (source !== "spotify") throw new Error("Wrong source");
      if (query === "old")
        return new Promise((resolve) => {
          Object.assign(window, {
            finishOld: () => {
              onCover({
                urls: [second],
                artwork: "data:image/png;base64,invalid",
              });
              resolve([
                { kind: "track", title: "Old", artist: "Old", url: "old" },
              ]);
            },
          });
        });
      // Covers can arrive on either side of the search response.
      onCover({ urls: [second], artwork: cover("#281942", "#ffa264") });
      Object.assign(window, {
        finishCover: () =>
          onCover({ urls: [first], artwork: cover("#10204f", "#64e1ec") }),
      });
      return [
        {
          kind: "track",
          title: "Midnight",
          artist: "City Lights",
          url: first,
        },
        {
          kind: "album",
          title: "Midnight (Live)",
          artist: "Ayarlar",
          url: second,
        },
      ];
    };
  });
  const open = async () => {
    await page.getByRole("button", { name: "Kurallar", exact: true }).click();
    await page.getByRole("button", { name: "Ders çalışma düzenle" }).click();
  };
  await open();
  const dialog = page.getByRole("dialog");
  const search = dialog.getByRole("combobox", {
    name: "Şarkı, albüm veya liste ara",
  });
  const link = dialog.getByLabel("Müzik bağlantısı");
  await expect(link).toBeHidden();
  await search.fill("old");
  await page.waitForFunction(() => "finishOld" in window);
  await search.fill("midnight");
  await expect(dialog.getByRole("listbox").getByRole("option")).toHaveCount(2);
  const rows = dialog.getByRole("listbox").getByRole("option");
  await expect(rows.first().locator("img")).toHaveCount(0);
  const initialHeight = await rows.first().evaluate((el) => el.clientHeight);
  expect(initialHeight).toBeLessThanOrEqual(60);
  await page.evaluate(() => {
    (window as any).finishOld();
    (window as any).finishCover();
  });
  for (const row of [rows.first(), rows.last()]) {
    await expect(row.locator("img")).toHaveJSProperty("naturalWidth", 80);
    await expect(row.locator("img")).toBeVisible();
  }
  expect(await rows.first().evaluate((el) => el.clientHeight)).toBe(
    initialHeight,
  );
  await expect(rows.last()).toContainText("Albüm · Ayarlar");
  const kinds = dialog.getByRole("group", { name: "Sonuç türü" });
  await expect(kinds.getByRole("button")).toHaveText([
    "Tümü",
    "Şarkılar",
    "Albümler",
    "Listeler",
  ]);
  await search.press("ArrowDown");
  await search.press("ArrowDown");
  await expect(
    dialog.getByRole("option", { selected: true, name: /Midnight/ }),
  ).toBeVisible();
  await page.screenshot({ path: "test-results/song-search.png" });
  await search.press("Enter");
  await expect(dialog).toBeVisible();
  await expect(link).toBeHidden();
  await expect(link).toHaveValue(
    "https://open.spotify.com/track/abcdefghijklmnopqrstuv",
  );
  await expect(search).toHaveValue("");
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  await expect(dialog).toHaveCount(0);
  expect(
    await page.evaluate(() => localStorage.getItem("deskody-preview-v1")),
  ).not.toContain("data:image");
  await page.reload();
  await open();
  await expect(dialog.getByText("Midnight (Live) · Ayarlar")).toBeVisible();
  await dialog
    .getByRole("button", { name: /Midnight .*seçimini kaldır/ })
    .click();
  await expect(link).toHaveValue("");
  await search.fill("test");
  await expect(dialog.getByRole("status")).toContainText(
    "masaüstü uygulamasını aç",
  );
  await search.press("Escape");
  await expect(dialog).toBeVisible();
  await expect(search).toHaveValue("");
  await dialog.getByLabel("Müzik ne yapsın?").selectOption("pause");
  await expect(search).toHaveCount(0);
});

test("YouTube Music search uses the selected service, supports retry and manual replacement", async ({
  page,
}) => {
  await page.goto("/");
  await page.evaluate(async () => {
    const path = "/src/bridge.ts";
    const { api } = await import(path);
    let retry = false;
    api.searchTracks = async (
      source: string,
      kind: string,
      query: string,
      onCover: (event: SearchCover) => void,
    ) => {
      if (source !== "youtubeMusic") throw new Error("Wrong source");
      if (query === "empty") return [];
      if (!retry) {
        retry = true;
        throw new Error("Şarkı araması tamamlanamadı.");
      }
      onCover({
        urls: ["https://music.youtube.com/watch?v=abcdefghijk"],
        artwork: "data:image/png;base64,broken",
      });
      return [
        {
          kind: kind === "all" ? "video" : kind,
          title: "Bir Şarkı",
          artist: "Bir Sanatçı",
          url: "https://music.youtube.com/watch?v=abcdefghijk",
        },
      ];
    };
  });
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await page.getByRole("button", { name: "Diğer oynatıcılar" }).click();
  await page
    .getByLabel("Kontrol edilecek oynatıcı")
    .selectOption("browser:music.youtube.com");
  await page.getByRole("button", { name: "Değişiklikleri kaydet" }).click();
  await section(page, "Genel");
  await page.getByLabel("Uygulama dili").selectOption("en");
  await page.getByRole("button", { name: "Rules", exact: true }).click();
  await page.getByRole("button", { name: "Edit Ders çalışma" }).click();
  const dialog = page.getByRole("dialog");
  const search = dialog.getByLabel("Search for a song, album or playlist");
  const link = dialog.getByLabel("Music link");
  const original = "https://music.youtube.com/watch?v=ZYXWVUTSRQP";
  await search.fill("empty");
  await expect(dialog.getByRole("status")).toContainText("No results found");
  await expect(link).toBeHidden();
  await dialog.getByText("Paste a link", { exact: true }).click();
  await link.fill(original);
  await search.fill("şarkı");
  await expect(dialog.getByRole("status")).toContainText("Could not complete");
  await expect(link).toHaveValue(original);
  await dialog.getByRole("button", { name: "Try again" }).click();
  const song = dialog.getByRole("option", { name: /Bir Şarkı/ });
  await expect(song).toContainText("Video · Bir Sanatçı");
  const videos = dialog.getByRole("button", { name: "Videos" });
  await videos.click();
  await expect(videos).toHaveAttribute("aria-pressed", "true");
  await expect(song).toContainText(/^Bir ŞarkıBir Sanatçı$/);
  await expect(song.locator("img")).toHaveJSProperty("hidden", true);
  await expect(song.locator("svg")).toBeVisible();
  await song.click();
  await expect(link).toBeHidden();
  await expect(link).toHaveValue(
    "https://music.youtube.com/watch?v=abcdefghijk",
  );
  await expect(dialog.getByText("Bir Şarkı · Bir Sanatçı")).toBeVisible();
  await dialog.getByText("Edit link", { exact: true }).click();
  await link.fill(original);
  await expect(dialog.getByText("Bir Şarkı · Bir Sanatçı")).toHaveCount(0);
  await dialog.getByRole("button", { name: "Apply rule" }).click();
  await expect(dialog).toHaveCount(0);
});
