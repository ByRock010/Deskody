import { test, expect, type Page } from "@playwright/test";
import { defaultSettings } from "../src/settings";
import type { Snapshot } from "../src/types";

async function panel(page: Page, count = 4) {
  const settings = defaultSettings();
  settings.enabled = true;
  settings.language = "tr";
  settings.onboardingDone = true;
  settings.rules = Array.from({ length: count }, (_, index) => ({
    ...settings.rules[index % settings.rules.length],
    id: `rule-${index}`,
    name: index === 0 ? "Kodlama" : `Kural ${index}`,
  }));
  const snapshot: Snapshot = {
    settings,
    status: {
      enabled: true,
      context: {
        app: "Visual Studio Code",
        appId: "com.microsoft.VSCode",
        title: "",
        url: null,
        document: null,
        isBrowser: false,
        otherAudio: false,
        source: "native",
      },
      player: {
        id: "browser:music.youtube.com",
        name: "YouTube Music",
        playing: true,
        volume: 0.5,
        track: "A Walk Through the Quiet City",
        artist: "Sunday Study Sessions",
        canPlay: true,
        canPause: true,
        canOpenUri: true,
        trackId: "track-a", duration: 180, position: 30, sampledAt: Date.now()/1000,
        canSeek: true, canNext: true, canPrevious: true,
        artwork: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aDYsAAAAASUVORK5CYII=",
      },
      decision: "Kodlama",
      activeRule: "rule-0",
      error: null,
      manualOverride: false,
      bridgeConnected: true,
      activity: [],
    },
    permissions: {
      accessibility: true,
      automation: "",
      platform: "macOS",
      capabilities: [],
    },
    players: [],
  };
  await page.addInitScript((snapshot) => {
    const callbacks = new Map<number, (event: unknown) => void>();
    const listeners = new Set<number>();
    let id = 0;
    const state = {
      snapshot,
      calls: [] as { cmd: string; args: any }[],
      fail: false,
    };
    const publish = () =>
      listeners.forEach((id) =>
        callbacks.get(id)?.({
          event: "deskody://status",
          id,
          payload: structuredClone(state.snapshot),
        }),
      );
    Object.assign(window, {
      isTauri: true,
      trayTest: { ...state, publish },
      __TAURI_EVENT_PLUGIN_INTERNALS__: { unregisterListener: () => {} },
      __TAURI_INTERNALS__: {
        transformCallback: (fn: (event: unknown) => void) => {
          callbacks.set(++id, fn);
          return id;
        },
        invoke: async (cmd: string, args: any) => {
          if (cmd === "plugin:event|listen") {
            listeners.add(args.handler);
            return args.handler;
          }
          if (cmd === "plugin:event|unlisten") {
            listeners.delete(args.eventId);
            return;
          }
          if (cmd === "get_snapshot") return structuredClone(state.snapshot);
          state.calls.push({ cmd, args });
          if (cmd === "quick_change") {
            if ((window as any).trayTest.fail)
              throw new Error("Ayarlar kaydedilemedi: disk dolu");
            const change = args.change;
            if (change.kind === "enabled")
              snapshot.settings.enabled = change.enabled;
            else
              snapshot.settings.rules.find(
                (rule) => rule.id === change.id,
              )!.enabled = change.enabled;
            publish();
            return structuredClone(snapshot.settings);
          }
          if (cmd === "get_pairing_token") return "a".repeat(64);
          if (cmd === "renew_pairing_token") {
            if ((window as any).trayTest.fail) throw new Error("Anahtar yenilenemedi");
            return "b".repeat(64);
          }
          if (cmd === "media_transport") {
            if ((window as any).trayTest.fail) throw new Error("Oynatıcı medya komutunu reddetti");
            const action = args.request.action;
            const delay = (window as any).trayTest.transportDelay || 0;
            if (delay) {
              publish(); // An older status can arrive while the command is pending.
              await new Promise(resolve => setTimeout(resolve, delay));
            }
            if (action.kind === "seek") {
              if (action.trackId !== snapshot.status.player!.trackId) throw new Error("Parça değişti; tekrar deneyin");
              snapshot.status.player!.position = action.position;
            }
            else snapshot.status.player!.trackId = "track-b";
            snapshot.status.player!.sampledAt = Date.now() / 1000;
            publish();
          }
          if (cmd === "media_action") {
            snapshot.status.manualOverride = args.action === "pause";
            snapshot.status.player!.playing = args.action !== "pause";
            if (args.action === "play") snapshot.status.mediaInterrupted = false;
            publish();
          }
        },
      },
    });
  }, snapshot);
  await page.setViewportSize({ width: 380, height: 580 });
  await page.goto("/?panel=tray");
  await expect(
    page.getByRole("switch", { name: "Akış kontrolü", exact: true }),
  ).toBeChecked();
}

test("quick switches persist through IPC; pause and resume work without opening main", async ({
  page,
}) => {
  await panel(page);
  await expect(page.getByText("A Walk Through the Quiet City")).toBeVisible();
  await page.getByRole("switch", { name: "Kodlama kuralı" }).click();
  await expect(
    page.getByRole("switch", { name: "Kodlama kuralı" }),
  ).not.toBeChecked();
  await page
    .getByRole("switch", { name: "Akış kontrolü", exact: true })
    .click();
  await expect(page.getByText("Otomasyon kapalı")).toBeVisible();
  await page
    .getByRole("switch", { name: "Akış kontrolü", exact: true })
    .click();
  await page.getByRole("button", { name: "Müziği duraklat" }).click();
  await page
    .getByRole("button", { name: "Elle duraklatıldı · Otomasyona dön" })
    .click();
  const commands = await page.evaluate(() => (window as any).trayTest.calls);
  expect(
    commands
      .filter((c: any) => c.cmd === "quick_change")
      .map((c: any) => c.args.change),
  ).toEqual([
    { kind: "rule", id: "rule-0", enabled: false },
    { kind: "enabled", enabled: false },
    { kind: "enabled", enabled: true },
  ]);
  expect(commands.some((c: any) => c.cmd === "open_main")).toBe(false);
  await page.getByRole("button", { name: "Deskody’yi aç" }).click();
  expect(
    await page.evaluate(() => (window as any).trayTest.calls.at(-1).cmd),
  ).toBe("open_main");
});

test("overview offers playback or silence through an interruption", async ({ page }) => {
  await panel(page);
  await page.setViewportSize({ width: 1150, height: 900 });
  await page.goto("/");
  await page.evaluate(() => {
    const { snapshot, publish } = (window as any).trayTest;
    snapshot.status.player.playing = false;
    snapshot.status.mediaInterrupted = true;
    snapshot.status.decision = "Arama sesi algılandı";
    publish();
  });
  await expect(page.locator(".now-words").getByRole("status")).toContainText("Arama sesi algılandı");
  await page.getByRole("button", { name: "Bu sefer devam et" }).click();
  await expect(page.getByRole("button", { name: "Müziği duraklat" })).toBeVisible();
  await page.evaluate(() => {
    const { snapshot, publish } = (window as any).trayTest;
    snapshot.status.player.playing = false;
    snapshot.status.mediaInterrupted = true;
    publish();
  });
  await page.getByRole("button", { name: "Sessiz kal" }).click();
  await expect(page.getByRole("button", { name: "Sessiz kal" })).toHaveCount(0);
  const calls = await page.evaluate(() => (window as any).trayTest.calls);
  expect(calls).toContainEqual({ cmd: "media_action", args: { action: "play" } });
  expect(calls).toContainEqual({ cmd: "media_action", args: { action: "pause" } });
});

test("failed quick save retains switch and renders actionable error; Escape dismisses", async ({
  page,
}) => {
  await panel(page);
  await page.evaluate(() => {
    (window as any).trayTest.fail = true;
  });
  await page.getByRole("switch", { name: "Kodlama kuralı" }).click();
  await expect(page.getByRole("alert")).toContainText("disk dolu");
  await expect(
    page.getByRole("switch", { name: "Kodlama kuralı" }),
  ).toBeChecked();
  await page.keyboard.press("Escape");
  expect(
    await page.evaluate(() => (window as any).trayTest.calls.at(-1).cmd),
  ).toBe("close_panel");
});

test("many rules scroll inside panel; main app button stays available and snapshot changes sync", async ({
  page,
}) => {
  await panel(page, 100);
  await expect(
    page.getByRole("button", { name: "Deskody’yi aç" }),
  ).toBeInViewport();
  const last = page.getByRole("switch", { name: "Kural 99 kuralı" });
  await last.scrollIntoViewIfNeeded();
  await expect(last).toBeInViewport();
  await expect(
    page.getByRole("button", { name: "Deskody’yi aç" }),
  ).toBeInViewport();
  expect(
    await page.evaluate(
      () =>
        document.documentElement.scrollWidth <= innerWidth &&
        document.documentElement.scrollHeight <= innerHeight,
    ),
  ).toBe(true);
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    state.snapshot.settings.rules[99].enabled = false;
    state.publish();
  });
  await expect(last).not.toBeChecked();
});

test("panel renders at actual window dimensions and preview controls stay disabled", async ({
  page,
}) => {
  await panel(page);
  await page.screenshot({ path: "test-results/tray-panel.png" });
  const preview = await page
    .context()
    .browser()!
    .newPage({ viewport: { width: 380, height: 580 } });
  await preview.goto("http://127.0.0.1:1420/?panel=tray");
  await expect(
    preview.getByRole("switch", { name: "Flow control", exact: true }),
  ).toBeDisabled();
  await expect(
    preview.getByRole("button", { name: "Open Deskody" }),
  ).toBeDisabled();
  await preview.close();
});

test("language change from the main window updates the open panel without changing rule names", async ({
  page,
}) => {
  await panel(page);
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    state.snapshot.settings.language = "en";
    state.publish();
  });
  await expect(
    page.getByRole("switch", { name: "Flow control", exact: true }),
  ).toBeChecked();
  await expect(
    page.getByRole("switch", { name: "Kodlama rule" }),
  ).toBeChecked();
  await expect(
    page.getByRole("button", { name: "Open Deskody" }),
  ).toBeVisible();
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
});


test("artwork, targeted previous/next and keyboard seeking work without opening another app", async ({page}) => {
  await panel(page);
  await expect(page.getByRole("img", {name: "Albüm kapağı"})).toBeVisible();
  await page.getByRole("button", {name: "Sonraki parça"}).click();
  await page.getByRole("button", {name: "Önceki parça"}).click();
  const seek = page.getByRole("slider", {name: "Oynatma konumu"});
  await seek.focus();
  await seek.press("ArrowRight");
  const calls = await page.evaluate(() => (window as any).trayTest.calls.filter((c:any) => c.cmd === "media_transport"));
  expect(calls.map((c:any)=>c.args.request.action.kind)).toEqual(["next","previous","seek"]);
  expect(calls.every((c:any)=>c.args.request.playerId === "browser:music.youtube.com")).toBe(true);
  expect(calls[2].args.request.action.trackId).toBe("track-b");
  expect(calls[2].args.request.action.position).toBeGreaterThan(30);
  await page.screenshot({ path: "test-results/media-tray.png" });
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    state.snapshot.status.player.canSeek = false;
    state.snapshot.status.player.canNext = false;
    state.snapshot.status.player.duration = null;
    state.publish();
  });
  await expect(seek).toBeDisabled();
  await expect(page.getByRole("button", {name: "Sonraki parça"})).toBeDisabled();
  await page.evaluate(() => { (window as any).trayTest.fail = true; });
  await page.getByRole("button", {name: "Önceki parça"}).click();
  await expect(page.getByRole("alert")).toContainText("reddetti");
  expect(await page.evaluate(() => (window as any).trayTest.calls.some((c:any)=>c.cmd === "open_main"))).toBe(false);
});

test("main player cancels a seek when the track changes during the gesture", async ({page}) => {
  await panel(page);
  await page.setViewportSize({width: 1280, height: 860});
  await page.goto("/");
  await expect(page.locator(".disc img")).toBeVisible();
  const seek = page.getByRole("slider", {name: "Oynatma konumu"});
  await expect(seek).toBeEnabled();
  // The ring runs around the middle of the cover: left is a fifth, the top a half.
  const box = (await page.locator(".disc").boundingBox())!;
  const ring = box.width / 2 * 141 / 124;
  const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
  await page.mouse.move(x - ring, y);
  await page.mouse.down();
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    state.snapshot.status.player.trackId = "new-track";
    state.snapshot.status.player.track = "New track during seek";
    state.snapshot.status.player.position = 0;
    state.publish();
  });
  await expect(page.getByText("New track during seek")).toBeVisible();
  await page.mouse.move(x, y - ring);
  await page.mouse.up();
  expect(await page.evaluate(() => (window as any).trayTest.calls.filter((c:any) => c.cmd === "media_transport"))).toHaveLength(0);
  await page.getByRole("button", {name: "Müziği duraklat", exact: true}).click();
  await expect(page.getByRole("button", {name: "Müziği çal", exact: true})).toBeVisible();
  await seek.focus();
  await seek.press("ArrowRight");
  expect(await page.evaluate(() => (window as any).trayTest.calls.filter((c:any) => c.cmd === "media_transport")[0].args.request.action.trackId)).toBe("new-track");
  await expect(page.getByRole("button", {name: "Müziği çal", exact: true})).toBeVisible();
  await page.screenshot({path: "test-results/media-main.png"});
});


test("near-end seek keeps its preview while an older paused snapshot arrives", async ({ page }) => {
  await panel(page);
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    state.transportDelay = 1200;
    state.snapshot.status.player.playing = false;
    state.snapshot.status.player.position = 30;
    state.publish();
  });
  const seek = page.getByRole("slider", { name: "Oynatma konumu", exact: true });
  await expect(seek).toHaveValue("30");
  await seek.press("End");
  await expect(seek).toHaveValue("179.95");
  await expect(page.locator(".media-times")).toContainText("2:59");
  await expect(page.locator(".media-times")).toContainText("3:00");
  await expect(seek).toBeDisabled();
  await expect(seek).toBeEnabled();
  await expect(seek).toHaveValue("179.95");
  const calls = await page.evaluate(() => (window as any).trayTest.calls.filter((c: any) => c.cmd === "media_transport"));
  expect(calls).toHaveLength(1);
  expect(calls[0].args.request.action.trackId).toBe("track-a");
});


test("2:38 tail preview cannot leak into the next 3:58 song", async ({ page }) => {
  await panel(page);
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    state.transportDelay = 1200;
    Object.assign(state.snapshot.status.player, { playing: false, duration: 158, position: 30 });
    state.publish();
  });
  const seek = page.getByRole("slider", { name: "Oynatma konumu", exact: true });
  await expect(seek).toHaveValue("30");
  await seek.fill("154");
  await seek.press("Tab");
  await expect(page.locator(".media-times")).toHaveText("2:342:38");
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    Object.assign(state.snapshot.status.player, { trackId: "track-b", track: "Next song", duration: 238, position: 1, sampledAt: Date.now()/1000 });
    state.publish();
  });
  await expect(page.getByText("Next song", { exact: true })).toBeVisible();
  await expect(page.locator(".media-times")).toHaveText("0:013:58");
  await expect(page.getByRole("alert")).toContainText("Parça değişti");
  await expect(seek).toHaveValue("1");
  await expect(page.locator(".media-times")).toHaveText("0:013:58");
});

test("total label matches YTM rounding while the seek limit retains exact seconds", async ({ page }) => {
  await panel(page);
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    Object.assign(state.snapshot.status.player, { playing: false, duration: 171.237097, position: 153 });
    state.publish();
  });
  const seek = page.getByRole("slider", { name: "Oynatma konumu", exact: true });
  await expect(seek).toHaveAttribute("aria-valuetext", "2:33 / 2:52");
  await expect(page.locator(".media-times")).toHaveText("2:332:52");
  expect(Number(await seek.getAttribute("max"))).toBeCloseTo(171.187097, 6);
  await page.evaluate(() => {
    const state = (window as any).trayTest;
    Object.assign(state.snapshot.status.player, { duration: 240.15, displayDuration: 240 });
    state.publish();
  });
  await expect(seek).toHaveAttribute("aria-valuetext", "2:33 / 4:00");
  expect(Number(await seek.getAttribute("max"))).toBeCloseTo(240.1, 6);
});

test("a leaked pairing key can be replaced from the settings", async ({ page }) => {
  await panel(page);
  await page.goto("/");
  await page.getByRole("button", { name: "Ayarlar", exact: true }).click();
  await page.getByRole("button", { name: "Tarayıcı", exact: true }).click();
  await page.getByRole("button", { name: "Eşleştirme anahtarını göster" }).click();
  const key = page.getByLabel("Eşleştirme anahtarı", { exact: true });
  await expect(key).toHaveValue("a".repeat(64));
  await page.evaluate(() => { (window as any).trayTest.fail = true; });
  await page.getByRole("button", { name: "Yeni anahtar oluştur" }).click();
  await expect(page.getByRole("alert")).toContainText("Anahtar yenilenemedi");
  await expect(key).toHaveValue("a".repeat(64));
  await page.evaluate(() => { (window as any).trayTest.fail = false; });
  await page.getByRole("button", { name: "Yeni anahtar oluştur" }).click();
  await expect(key).toHaveValue("b".repeat(64));
  await expect(page.getByText("Yeni anahtar hazır.", { exact: false })).toBeVisible();
});
