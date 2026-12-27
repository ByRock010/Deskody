import { test, expect, type Page } from "@playwright/test";
import { defaultSettings } from "../src/settings";
import type { Snapshot } from "../src/types";

/** Mock the desktop side of a first installation. */
async function firstLaunch(page: Page, platform = "macOS") {
  const snapshot: Snapshot = {
    settings: defaultSettings(),
    status: {
      enabled: false,
      context: {
        app: "",
        appId: "",
        title: "",
        url: null,
        document: null,
        isBrowser: false,
        otherAudio: null,
        source: "",
      },
      player: null,
      decision: "Otomasyon kapalı",
      activeRule: null,
      error: null,
      manualOverride: false,
      bridgeConnected: false,
      activity: [],
    },
    permissions: {
      accessibility: false,
      automation: "",
      platform,
      capabilities: [],
      grants:
        platform === "macOS"
          ? [
              { kind: "spotify", name: "Spotify", state: "undetermined" },
              { kind: "browser", name: "Google Chrome", state: "undetermined" },
              { kind: "audio", name: "", state: "undetermined" },
            ]
          : [],
    },
    players: [],
  };
  await page.addInitScript((initial) => {
    const callbacks = new Map<number, (event: unknown) => void>();
    const listeners = new Set<number>();
    let id = 0;
    // Like the desktop, settings outlive a reload of the window.
    const stored = sessionStorage.getItem("settings");
    if (stored) initial.settings = JSON.parse(stored);
    const state = {
      snapshot: initial,
      calls: [] as { cmd: string; args: any }[],
      failSave: false,
      publish: () => {},
    };
    state.publish = () =>
      listeners.forEach((listener) =>
        callbacks.get(listener)?.({
          event: "deskody://status",
          id: listener,
          payload: structuredClone(state.snapshot),
        }),
      );
    const commit = () => {
      sessionStorage.setItem(
        "settings",
        JSON.stringify(state.snapshot.settings),
      );
      state.publish();
      return structuredClone(state.snapshot.settings);
    };
    Object.assign(window, {
      isTauri: true,
      desk: state,
      __TAURI_EVENT_PLUGIN_INTERNALS__: { unregisterListener: () => {} },
      __TAURI_INTERNALS__: {
        transformCallback: (fn: (event: unknown) => void) => {
          callbacks.set(++id, fn);
          return id;
        },
        unregisterCallback: () => {},
        invoke: async (cmd: string, args: any) => {
          if (cmd === "plugin:event|listen") {
            listeners.add(args.handler);
            return args.handler;
          }
          if (cmd === "plugin:event|unlisten")
            return void listeners.delete(args.eventId);
          if (cmd === "get_snapshot") return structuredClone(state.snapshot);
          state.calls.push({ cmd, args });
          if (cmd === "save_settings" || cmd === "quick_change") {
            if (state.failSave)
              throw new Error("Ayarlar kaydedilemedi: disk dolu");
            if (cmd === "save_settings")
              state.snapshot.settings = args.settings;
            else if (args.change.kind === "language")
              state.snapshot.settings.language = args.change.language;
            else if (args.change.kind === "onboardingDone")
              state.snapshot.settings.onboardingDone = true;
            else if (args.change.kind === "notchLiveAudio")
              state.snapshot.settings.notchLiveAudio = args.change.enabled;
            return commit();
          }
          if (cmd === "list_applications")
            return [
              "Calculator",
              "Claude",
              "Figma",
              "Preview",
              "Visual Studio Code",
              "Zoom",
            ].map((name) => ({
              id: `test.${name}`,
              name,
              aliases: [],
            }));
          if (cmd === "search_tracks")
            return [
              {
                kind: "track",
                title: "Güzel Bir Gün",
                artist: "Teoman",
                url: "https://open.spotify.com/track/4LhgwcTWwJQc6DFTkLXVEc",
              },
            ];
        },
      },
    });
  }, snapshot);
  await page.setViewportSize({ width: 1100, height: 752 });
  await page.goto("/");
}
/** Answer a macOS permission prompt and let the next status report it. */
const answer = (page: Page, kind: string, value: string) =>
  page.evaluate(
    ({ kind, value }) => {
      const desk = (window as any).desk;
      const { permissions } = desk.snapshot;
      if (kind === "accessibility")
        permissions.accessibility = value === "granted";
      else permissions.grants.find((g: any) => g.kind === kind).state = value;
      desk.publish();
    },
    { kind, value },
  );
const requests = (page: Page) =>
  page.evaluate(() =>
    (window as any).desk.calls
      .filter((c: any) => c.cmd === "request_permission")
      .map((c: any) => c.args.kind),
  );
const settingsOf = (page: Page) =>
  page.evaluate(() => (window as any).desk.snapshot.settings);
const spotify = (page: Page, playing: boolean) =>
  page.evaluate((playing) => {
    const desk = (window as any).desk;
    const player = {
      id: "com.spotify.client",
      name: "Spotify",
      playing,
      volume: 1,
      track: "Paramparça",
      artist: "Teoman",
      canPlay: true,
      canPause: true,
      canOpenUri: true,
    };
    desk.snapshot.players = [player];
    desk.snapshot.status.player = player;
    desk.publish();
  }, playing);
const shot = (page: Page, name: string) =>
  page.screenshot({
    path: `test-results/onboarding-${name}.png`,
    animations: "disabled",
  });

test("a first installation goes from the demo to a working rule and never sees it again", async ({
  page,
}) => {
  await firstLaunch(page);
  await expect(
    page.getByRole("heading", {
      name: "Switch apps. Your music switches too.",
    }),
  ).toBeVisible();
  await shot(page, "1-welcome");
  // The demo changes the music with the application.
  await expect(
    page.getByRole("status", { name: "Playing: Deep focus" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Writing" }).click();
  await expect(
    page.getByRole("status", { name: "Playing: Rainy piano" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Türkçe" }).click();
  await expect(
    page.getByRole("heading", {
      name: "Uygulaman değişince müziğin de değişsin.",
    }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Tasarım" }).click();
  await shot(page, "1-welcome-tr");

  await page.getByRole("button", { name: "Kuruluma başla" }).click();
  await expect(
    page.getByRole("heading", { name: "Müziği nereden dinliyorsun?" }),
  ).toBeFocused();
  // Nothing is requested before the person presses the button that explains it.
  expect(await requests(page)).toEqual([]);
  await shot(page, "2-waiting");
  await page.getByRole("button", { name: "Spotify’a bağlan" }).click();
  await expect(page.getByText("macOS sorunca İzin Ver’i seç.")).toBeVisible();
  expect(await requests(page)).toEqual(["spotify"]);
  await answer(page, "spotify", "granted");
  await spotify(page, true);
  await expect(
    page.getByText("Spotify bağlandı. Şu an: Paramparça"),
  ).toBeVisible();
  await shot(page, "2-connected");
  await page.getByRole("button", { name: "Devam", exact: true }).click();

  await expect(
    page.getByRole("button", { name: "Kuralı kaydet" }),
  ).toBeDisabled();
  await expect(page.locator(".onboarding-apps button").first()).toHaveText(
    "Claude",
  );
  await shot(page, "3-app");
  await page.getByRole("button", { name: "Claude" }).click();
  await page.getByLabel("Şarkı, albüm veya liste ara").fill("teoman");
  await expect(page.getByRole("option")).toBeVisible();
  await shot(page, "3-search");
  await page.getByRole("option", { name: "Güzel Bir Gün" }).click();
  await expect(
    page.getByRole("status", { name: "Çalan: Güzel Bir Gün" }),
  ).toBeVisible();
  await shot(page, "3-song");
  await page.getByRole("button", { name: "Kuralı kaydet" }).click();

  await expect(
    page.getByRole("heading", { name: "Şimdi Claude uygulamasına geç." }),
  ).toBeVisible();
  const saved = await settingsOf(page);
  expect(saved.enabled).toBe(true);
  expect(saved.rules.filter((r: any) => r.enabled)).toMatchObject([
    {
      name: "Claude",
      matcher: { kind: "apps", value: [{ id: "test.Claude" }] },
      action: { trackLabel: "Güzel Bir Gün · Teoman" },
    },
  ]);
  await shot(page, "4-waiting");
  // A match alone is not success; the player has to accept the song first.
  await page.evaluate(() => {
    const desk = (window as any).desk;
    desk.snapshot.status.activeRule = desk.snapshot.settings.rules[0].id;
    desk.publish();
  });
  await expect(page.getByText("Claude algılandı")).toBeVisible();
  await expect(page.getByText("Müzik bekleniyor")).toBeVisible();
  await page.evaluate(() => {
    const desk = (window as any).desk;
    Object.assign(desk.snapshot.status.player, { track: "Güzel Bir Gün" });
    desk.snapshot.status.activity = [
      {
        time: Math.floor(Date.now() / 1000) + 1,
        message: "",
        level: "info",
        playback: {
          app: "Claude",
          reason: "Claude",
          ruleName: true,
          player: "Spotify",
          action: "Çal",
        },
      },
    ];
    desk.publish();
    // Coming back to Deskody must not undo the result.
    desk.snapshot.status.activeRule = null;
    desk.publish();
  });
  await expect(
    page.getByRole("heading", { name: "Oldu! Bundan sonrası Deskody’de." }),
  ).toBeVisible();
  await shot(page, "4-played");
  await page.getByRole("button", { name: "Devam", exact: true }).click();

  await expect(
    page.getByRole("heading", { name: "PDF açınca müziğin değişsin." }),
  ).toBeFocused();
  await shot(page, "5-accessibility");
  await page.getByRole("button", { name: "İzin ver", exact: true }).click();
  await expect(page.getByText("Açılan listede Deskody’yi aç")).toBeVisible();
  await answer(page, "accessibility", "granted");
  // Granting one leads to the next.
  await expect(
    page.getByRole("heading", { name: "Her siteye ayrı müzik ver." }),
  ).toBeVisible();
  await shot(page, "5-browser");
  await page.getByRole("button", { name: "Bunu atla" }).click();
  await expect(
    page.getByRole("heading", { name: "Çubuklar müziğinle oynasın." }),
  ).toBeVisible();
  await shot(page, "5-audio");
  await page.getByRole("button", { name: "İzin ver", exact: true }).click();
  expect((await settingsOf(page)).notchLiveAudio).toBe(false);
  await answer(page, "audio", "granted");
  await expect(page.getByText("İzin verildi")).toBeVisible();
  expect((await settingsOf(page)).notchLiveAudio).toBe(true);
  expect(await requests(page)).toEqual(["spotify", "accessibility", "audio"]);
  await shot(page, "5-done");
  await page.getByRole("button", { name: "Devam", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Hazırsın." })).toBeVisible();
  await shot(page, "6-ready");
  await page.getByRole("button", { name: "Bitir" }).click();
  await expect(
    page.getByRole("heading", { name: "Odağın burada." }),
  ).toBeVisible();
  await page.reload();
  await expect(
    page.getByRole("heading", { name: "Odağın burada." }),
  ).toBeVisible();
});

test("closing halfway resumes; skipping ends it without touching rules", async ({
  page,
}) => {
  await firstLaunch(page);
  const before = await settingsOf(page);
  await page.getByRole("button", { name: "Start setup" }).click();
  await page.reload();
  await expect(page.getByRole("button", { name: "Start setup" })).toBeVisible();
  await page.getByRole("button", { name: "Skip introduction" }).click();
  await expect(
    page.getByRole("heading", { name: "Your focus starts here." }),
  ).toBeVisible();
  expect(await settingsOf(page)).toEqual({ ...before, onboardingDone: true });
  await page.reload();
  await expect(
    page.getByRole("heading", { name: "Your focus starts here." }),
  ).toBeVisible();
});

test("going back edits the same rule, a failed save stays on the step, and errors are shown", async ({
  page,
}) => {
  await firstLaunch(page);
  await page.getByRole("button", { name: "Start setup" }).click();
  await page.getByRole("button", { name: "Continue", exact: true }).click();
  await page.getByLabel("Search applications").fill("zoo");
  await page.getByLabel("Search applications").press("Enter");
  await page.evaluate(() => ((window as any).desk.failSave = true));
  await page.getByRole("button", { name: "Save rule" }).click();
  await expect(page.getByRole("alert")).toBeVisible();
  await page.evaluate(() => ((window as any).desk.failSave = false));
  await page.getByRole("button", { name: "Save rule" }).click();
  await page.evaluate(() => {
    const desk = (window as any).desk;
    desk.snapshot.status.error =
      "Spotify başka bir cihazda çalıyor. Devam etmek için Spotify’da bu Mac’i seçin.";
    desk.publish();
  });
  await expect(page.getByRole("alert")).toContainText("another device");
  await shot(page, "4-error");
  await page.getByRole("button", { name: "Back" }).click();
  await page.getByRole("button", { name: /Zoom/ }).click();
  await page.getByRole("button", { name: "Figma" }).click();
  await page.getByRole("button", { name: "Save rule" }).click();
  await expect(
    page.getByRole("heading", { name: "Now switch to Figma." }),
  ).toBeVisible();
  const { rules } = await settingsOf(page);
  expect(rules).toHaveLength(defaultSettings().rules.length + 1);
  expect(rules[0].name).toBe("Figma");
});

test("YouTube Music explains the extension and enables the bridge", async ({
  page,
}) => {
  await firstLaunch(page);
  await page.getByRole("button", { name: "Start setup" }).click();
  await page.getByRole("button", { name: /YouTube Music/ }).click();
  await page.getByRole("button", { name: "Download the extension" }).click();
  expect(
    await page.evaluate(() =>
      (window as any).desk.calls.some(
        (c: any) => c.cmd === "download_extension",
      ),
    ),
  ).toBe(true);
  expect(await settingsOf(page)).toMatchObject({
    provider: "system",
    targetPlayer: "browser:music.youtube.com",
    browserBridge: true,
  });
  await shot(page, "2-youtube");
  await page.setViewportSize({ width: 760, height: 572 });
  await shot(page, "2-youtube-small");
  await page.getByRole("button", { name: "Continue", exact: true }).click();
  await page.getByRole("button", { name: "Add one later" }).click();
  await shot(page, "5-small");
  await page.getByRole("button", { name: "Skip the rest" }).click();
  expect(await requests(page)).toEqual([]);
  await expect(
    page.getByRole("heading", { name: "Add your rule whenever you like." }),
  ).toBeVisible();
  await expect(page.getByText("Automation is off for now")).toBeVisible();
  await shot(page, "6-later-small");
  await page.getByRole("button", { name: "Back" }).click();
  await page.getByRole("button", { name: "Back" }).click();
  await expect(
    page.getByRole("heading", { name: "Which app do you use most?" }),
  ).toBeVisible();
});

test("Windows with local Spotify does not offer a song search that cannot work", async ({
  page,
}) => {
  await firstLaunch(page, "Windows");
  await page.getByRole("button", { name: "Start setup" }).click();
  await page.getByRole("button", { name: "Continue", exact: true }).click();
  await page.getByRole("button", { name: "Figma" }).click();
  await expect(page.getByText("needs the Web API connection")).toBeVisible();
  await expect(page.getByLabel("Search for a song or artist")).toHaveCount(0);
  // There is no permission step without anything to ask.
  await page.getByRole("button", { name: "Add one later" }).click();
  await expect(
    page.getByRole("heading", { name: "Add your rule whenever you like." }),
  ).toBeVisible();
});

test("a refused permission explains itself and can be skipped or revisited", async ({
  page,
}) => {
  await firstLaunch(page);
  await page.getByRole("button", { name: "Start setup" }).click();
  await page.getByRole("button", { name: "Connect to Spotify" }).click();
  await answer(page, "spotify", "denied");
  await expect(page.getByText("This permission is off.")).toBeVisible();
  await page.getByRole("button", { name: "Open System Settings" }).click();
  await page.getByRole("button", { name: "Continue", exact: true }).click();
  await page.getByRole("button", { name: "Add one later" }).click();

  await page.getByRole("button", { name: "Skip this" }).click();
  await page.getByRole("button", { name: "Grant permission" }).click();
  await answer(page, "browser", "denied");
  await expect(
    page.getByRole("heading", { name: "Give each site its own music." }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Open System Settings" }).click();
  await shot(page, "5-denied");
  await page.getByRole("button", { name: "Skip this" }).click();
  await page.getByRole("button", { name: "Skip this" }).click();
  await expect(
    page.getByRole("button", { name: "Continue", exact: true }),
  ).toBeVisible();
  // A skipped permission stays one click away.
  await page.getByRole("button", { name: /^Window and file name/ }).click();
  await page.getByRole("button", { name: "Grant permission" }).click();
  expect(await requests(page)).toEqual([
    "spotify",
    "settingsAutomation",
    "browser",
    "settingsAutomation",
    "accessibility",
  ]);
  expect((await settingsOf(page)).notchLiveAudio).toBe(false);
});

test("settings from an earlier version open the app directly", async ({
  page,
}) => {
  const { onboardingDone: _, ...legacy } = defaultSettings();
  await page.addInitScript(
    (legacy) =>
      localStorage.setItem("deskody-preview-v1", JSON.stringify(legacy)),
    legacy,
  );
  await page.goto("/");
  await expect(
    page.getByRole("heading", { name: "Your focus starts here." }),
  ).toBeVisible();
});
