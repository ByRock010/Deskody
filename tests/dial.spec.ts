import { test, expect, type Page } from "@playwright/test";
import { defaultSettings } from "../src/settings";
import type { Player, Rule, Settings, Snapshot, Status } from "../src/types";

const names = [
  "Notlar",
  "Word",
  "Xcode",
  "Cursor",
  "Terminal",
  "Önizleme",
  "Mail",
  "Figma",
  "Numbers",
  "Safari",
  "Zoom",
  "Blender",
  "Keynote",
  "Slack",
];
const songs = ["Kıyı Yolu", "Kâğıt Ev", "Derin Oda", "Gece Vardiyası", "Sera"];
const makeRules = (count: number): Rule[] =>
  Array.from({ length: count }, (_, i) => {
    const name = names[i] ?? `Uygulama ${i + 1}`;
    return {
      id: `rule-${i}`,
      name: `${name} kuralı`,
      enabled: true,
      priority: 900 - i,
      matcher: {
        kind: "apps",
        value: [{ id: `test.app.${i}`, name, aliases: [] }],
      },
      action: {
        kind: "play",
        playlist: `https://music.youtube.com/watch?v=song${String(i).padStart(7, "0")}`,
        trackLabel: `${songs[i % 5]} · Mavi Hat`,
      },
    };
  });
const song: Player = {
  id: "browser:music.youtube.com",
  name: "YouTube Music",
  track: "Gece Vardiyası",
  artist: "Mavi Hat",
  album: "",
  artwork: null,
  playing: true,
  canPlay: true,
  canPause: true,
  canNext: true,
  canPrevious: true,
  canSeek: true,
  trackId: "song0000003",
  position: 60,
  duration: 200,
  sampledAt: Date.now() / 1000,
} as Player;

/** Opens the window of a desktop that holds exactly this state. */
async function open(
  page: Page,
  rules: Rule[],
  status: Partial<Status> = {},
  settings: Partial<Settings> = {},
) {
  const snapshot = {
    settings: {
      ...defaultSettings(),
      language: "tr",
      onboardingDone: true,
      enabled: true,
      provider: "system",
      targetPlayer: "browser:music.youtube.com",
      browserBridge: true,
      rules,
      ...settings,
    },
    status: {
      enabled: settings.enabled ?? true,
      context: {},
      lastContext: { app: "Cursor", appId: "test.app.3" },
      player: song,
      decision: "Cursor kuralı",
      activeRule: "rule-3",
      error: null,
      manualOverride: false,
      bridgeConnected: true,
      activity: [],
      ...status,
    },
    permissions: {
      accessibility: true,
      automation: "",
      platform: "macOS",
      capabilities: [],
    },
    players: [song],
  } as unknown as Snapshot;
  await page.addInitScript((snapshot) => {
    const callbacks = new Map<number, (event: unknown) => void>();
    const listeners: { event: string; id: number }[] = [];
    let id = 0;
    const picture = (hue: number, round: boolean) => {
      const canvas = document.createElement("canvas");
      canvas.width = canvas.height = 96;
      const ctx = canvas.getContext("2d")!;
      ctx.fillStyle = `hsl(${hue} 55% 52%)`;
      ctx.beginPath();
      ctx.roundRect(
        round ? 0 : 9,
        round ? 0 : 9,
        round ? 96 : 78,
        round ? 96 : 78,
        round ? 0 : 18,
      );
      ctx.fill();
      ctx.fillStyle = `hsl(${hue + 50} 70% 78%)`;
      ctx.beginPath();
      ctx.arc(48, 44, 19, 0, 7);
      ctx.fill();
      return canvas.toDataURL();
    };
    const desk = {
      snapshot,
      calls: [] as { cmd: string; args: any }[],
      delay: 0,
      publish: () =>
        listeners.forEach((l) =>
          callbacks.get(l.id)?.({
            event: l.event,
            id: l.id,
            payload: structuredClone(desk.snapshot),
          }),
        ),
    };
    Object.assign(window, {
      isTauri: true,
      desk,
      __TAURI_EVENT_PLUGIN_INTERNALS__: { unregisterListener: () => {} },
      __TAURI_INTERNALS__: {
        transformCallback: (fn: (event: unknown) => void) => {
          callbacks.set(++id, fn);
          return id;
        },
        invoke: async (cmd: string, args: any) => {
          if (cmd === "plugin:event|listen") {
            if (!String(args.event).includes("update"))
              listeners.push({ event: args.event, id: args.handler });
            return args.handler;
          }
          if (cmd === "plugin:event|unlisten") return;
          if (cmd === "get_snapshot") return structuredClone(desk.snapshot);
          if (cmd === "update_status" || cmd === "login_start") return null;
          if (cmd === "list_applications") return [];
          if (cmd === "application_icons")
            return Object.fromEntries(
              args.ids
                .filter((id: string) => id !== "test.app.1")
                .map((id: string, i: number) => [id, picture(i * 47, false)]),
            );
          if (cmd === "rule_covers")
            return Object.fromEntries(
              desk.snapshot.settings.rules
                .slice(0, 5)
                .flatMap((r: any, i) =>
                  r.action.playlist
                    ? [[r.action.playlist, picture(200 + i * 61, true)]]
                    : [],
                ),
            );
          desk.calls.push({ cmd, args });
          if (cmd === "list_playlists")
            return [
              { id: "a", title: "Gece yolculuğu", saved: true },
              {
                id: "b",
                title: "Çalışırken dinlediğim uzun adlı bir çalma listesi",
              },
            ];
          if (cmd === "media_transport")
            await new Promise((done) => setTimeout(done, desk.delay));
          if (cmd === "save_settings") {
            desk.snapshot.settings = args.settings;
            return structuredClone(args.settings);
          }
        },
      },
    });
  }, snapshot);
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "Şimdi" })).toBeVisible();
}
const change = (page: Page, status: Partial<Status>) =>
  page.evaluate((status) => {
    const { desk } = window as any;
    Object.assign(desk.snapshot.status, status);
    desk.publish();
  }, status as any);
const calls = (page: Page, cmd: string) =>
  page.evaluate(
    (cmd) =>
      (window as any).desk.calls
        .filter((call: any) => call.cmd === cmd)
        .map((call: any) => call.args),
    cmd,
  );
const stations = (page: Page) => page.locator(".station");
const current = (page: Page) => page.locator(".station[aria-current]");
const needle = (page: Page) =>
  page.locator(".dial-needle").evaluate((el) => (el as any).style.transform);
/** Nothing on the page may be cut, overlap the controls or need scrolling. */
async function fits(page: Page) {
  const found = await page.evaluate(() => {
    const main = document.querySelector("main")!;
    const box = (selector: string) =>
      document.querySelector(selector)?.getBoundingClientRect();
    return {
      scrolls: main.scrollHeight > main.clientHeight + 1,
      wide: document.documentElement.scrollWidth > innerWidth,
      apart: box(".dial")!.bottom <= box(".now-words h2")!.top + 1,
      low: box(".why")!.bottom <= innerHeight,
    };
  });
  expect(found).toEqual({
    scrolls: false,
    wide: false,
    apart: true,
    low: true,
  });
}

test("the needle points at the rule in force and says why it plays", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1100, height: 780 });
  await open(page, makeRules(7));
  await expect(stations(page)).toHaveCount(7);
  await expect(current(page)).toHaveAccessibleName(
    "Cursor açılınca Gece Vardiyası",
  );
  expect(await needle(page)).toBe("rotate(0deg)");
  await expect(page.locator(".why")).toHaveText(
    "Cursor açık olduğu için çalıyor",
  );
  await expect(
    page.getByRole("heading", { name: "Gece Vardiyası" }),
  ).toBeVisible();
  await fits(page);
  await page.waitForTimeout(600);
  await page.screenshot({ path: "test-results/dial.png" });
  await change(page, { activeRule: "rule-5" });
  await expect(current(page)).toHaveAccessibleName(/^Önizleme/);
  expect(await needle(page)).toBe("rotate(51deg)");
});

test("a station shows its music, opens the editor and plays nothing", async ({
  page,
}) => {
  await open(page, makeRules(7));
  await page.getByRole("button", { name: "Word açılınca Kâğıt Ev" }).click();
  await expect(page.getByRole("heading", { name: "Kâğıt Ev" })).toBeVisible();
  await expect(page.locator(".disc img")).toBeVisible();
  await page.screenshot({ path: "test-results/dial-station.png" });
  await page.getByRole("button", { name: "Geri dön" }).click();
  await expect(
    page.getByRole("heading", { name: "Gece Vardiyası" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Word açılınca Kâğıt Ev" }).click();
  await page.getByRole("button", { name: "Düzenle" }).click();
  await expect(page.getByRole("dialog").getByLabel("Kural adı")).toHaveValue(
    "Word kuralı",
  );
  expect(await calls(page, "media_action")).toEqual([]);
  expect(await calls(page, "media_transport")).toEqual([]);
});

test("many rules turn under the needle, by wheel and by keyboard", async ({
  page,
}) => {
  await open(page, makeRules(100));
  await expect(stations(page)).toHaveCount(9);
  await expect(current(page)).toHaveAccessibleName(/^Cursor/);
  await page.waitForTimeout(600);
  await page.screenshot({ path: "test-results/dial-many.png" });
  await current(page).focus();
  for (let i = 0; i < 12; i++) {
    await page.keyboard.press("ArrowRight");
    await expect(page.locator(":focus")).toHaveAttribute(
      "data-station",
      String(4 + i),
    );
  }
  // The rule in force is out of sight now, and nothing claims to be it.
  await expect(current(page)).toHaveCount(0);
  await expect(page.locator(".dial-needle")).toHaveCount(0);
  await change(page, { activeRule: "rule-50" });
  await expect(current(page)).toHaveAttribute("data-station", "50");
  const box = (await page.locator(".disc").boundingBox())!;
  await page.mouse.move(box.x + 100, box.y - 90);
  await page.mouse.wheel(0, 120);
  await expect(page.locator('.station[data-station="55"]')).toHaveCount(1);
});

test("the ring seeks by mouse and by keyboard", async ({ page }) => {
  await open(page, makeRules(3), {
    activeRule: null,
    player: { ...song, playing: false },
  });
  const box = (await page.locator(".disc").boundingBox())!;
  const ring = ((box.width / 2) * 141) / 124;
  const [x, y] = [box.x + box.width / 2, box.y + box.height / 2];
  await page.mouse.move(x - ring, y);
  await page.mouse.down();
  await page.mouse.move(x - ring * 0.7, y - ring * 0.7, { steps: 4 });
  await page.mouse.move(x, y - ring, { steps: 4 });
  expect(await calls(page, "media_transport")).toEqual([]);
  await page.mouse.up();
  const [drag] = await calls(page, "media_transport");
  expect(drag.request.action.kind).toBe("seek");
  expect(drag.request.action.position).toBeCloseTo(100, 0);
  const slider = page.getByRole("slider", { name: "Oynatma konumu" });
  await slider.press("Home");
  await expect
    .poll(
      async () =>
        (await calls(page, "media_transport")).at(-1).request.action.position,
    )
    .toBe(0);
});

test("the ring can be dragged again at once and holds at its ends", async ({
  page,
}) => {
  await open(page, makeRules(3), {
    activeRule: null,
    player: { ...song, playing: false },
  });
  await page.evaluate(() => ((window as any).desk.delay = 400));
  const box = (await page.locator(".disc").boundingBox())!;
  const ring = ((box.width / 2) * 141) / 124;
  const at = (degrees: number, radius = ring): [number, number] => [
    box.x + box.width / 2 + radius * Math.sin((degrees * Math.PI) / 180),
    box.y + box.height / 2 - radius * Math.cos((degrees * Math.PI) / 180),
  ];
  const label = page.locator(".ring-label");
  const seeks = async () =>
    (await calls(page, "media_transport")).map((call) =>
      Math.round(call.request.action.position),
    );

  // The square picture under the round cover must not take the ring's clicks (WebKit).
  expect(
    await page.evaluate(
      ([x, y]) => !!document.elementFromPoint(x, y)?.closest(".disc"),
      at(0, 0),
    ),
  ).toBe(false);

  // Pointing at the ring names the time there and sends nothing.
  await page.mouse.move(...at(0, ring * 1.15));
  await expect(label).toHaveText("1:39");
  expect(await seeks()).toEqual([]);

  // Past the end, through the opening and up the other side: still the end.
  await page.mouse.down();
  for (const degrees of [40, 90, 130, 160, 190, 220, 250])
    await page.mouse.move(...at(degrees));
  await expect(label).toHaveText("3:19");
  await page.screenshot({ path: "test-results/dial-drag.png" });
  await page.mouse.up();

  // Two more drags while the first seek still runs: only the last one follows it.
  for (const degrees of [-75, 75]) {
    await page.mouse.move(...at(0));
    await page.mouse.down();
    await page.mouse.move(...at(degrees), { steps: 3 });
    await page.mouse.up();
  }
  await expect.poll(seeks).toEqual([200, 150]);
  await expect(page.locator(".transport-main")).toBeEnabled();
  await expect(page.locator(".ring-times span").first()).toHaveText("2:29");
});

test("the row holds every button of the notch and play stays centred", async ({
  page,
}) => {
  const all = {
    ...song,
    playing: false,
    liked: false,
    canSave: true,
    shuffle: true,
    repeat: "all",
    canRepeatOne: true,
  } as Player;
  await open(page, makeRules(5), { activeRule: null, player: all });
  const row = page.locator(".transport");
  const labels = () =>
    row
      .locator("button")
      .evaluateAll((list) => list.map((b) => b.getAttribute("aria-label")));
  const centred = async () => {
    const [play, disc] = await Promise.all([
      page.locator(".transport-main").boundingBox(),
      page.locator(".disc").boundingBox(),
    ]);
    expect(play!.x + play!.width / 2).toBeCloseTo(disc!.x + disc!.width / 2, 0);
  };
  expect(await labels()).toEqual([
    "Şarkıyı beğen",
    "Karıştırmayı kapat",
    "10 saniye geri",
    "Önceki parça",
    "Müziği çal",
    "Sonraki parça",
    "10 saniye ileri",
    "Bu şarkıyı tekrarla",
    "Listeye kaydet",
  ]);
  await centred();
  await page.screenshot({ path: "test-results/dial-buttons.png" });

  const press = (name: string) => row.getByRole("button", { name }).click();
  await press("Şarkıyı beğen");
  await press("Karıştırmayı kapat");
  await press("Bu şarkıyı tekrarla");
  const ids = { playerId: song.id, trackId: song.trackId };
  expect((await calls(page, "like_track"))[0].request).toEqual({
    ...ids,
    liked: true,
  });
  const actions = async () =>
    (await calls(page, "media_transport")).map((call) => call.request.action);
  expect(await actions()).toEqual([
    { kind: "shuffle", on: false },
    { kind: "repeat", mode: "one" },
  ]);

  // Quick presses add up even while the first move still runs.
  await page.evaluate(() => ((window as any).desk.delay = 300));
  for (let i = 0; i < 3; i++) await press("10 saniye ileri");
  await expect
    .poll(async () => (await actions()).slice(2).map((a) => a.position))
    .toEqual([70, 90]);

  // Playlists open above the button; the one that holds the song cannot be chosen.
  await press("Listeye kaydet");
  const lists = page.getByRole("group", { name: "Listeye kaydet" });
  await expect(
    lists.getByRole("button", { name: "Gece yolculuğu" }),
  ).toBeDisabled();
  await page.screenshot({ path: "test-results/dial-playlists.png" });
  await page.keyboard.press("Escape");
  await expect(lists).toHaveCount(0);
  await press("Listeye kaydet");
  await lists.getByRole("button", { name: /Çalışırken/ }).click();
  await expect(page.getByRole("status").filter({ hasText: "“" })).toContainText(
    "listesine kaydedildi",
  );
  expect((await calls(page, "save_to_playlist"))[0].request).toEqual({
    ...ids,
    playlist: "b",
  });

  // A player that only reports a like keeps the row balanced.
  await change(page, { player: { ...song, liked: true } });
  await expect(
    row.getByRole("button", { name: "Beğeniyi geri al" }),
  ).toBeVisible();
  expect(await labels()).toHaveLength(6);
  await centred();

  // The smallest window holds the whole row.
  await change(page, { player: all });
  await page.getByRole("button", { name: "Bildirimi kapat" }).click();
  await page.setViewportSize({ width: 760, height: 600 });
  expect(
    await page
      .locator(".page")
      .evaluate((el) => [
        el.scrollHeight - el.clientHeight,
        el.scrollWidth - el.clientWidth,
      ]),
  ).toEqual([0, 0]);
  await press("Listeye kaydet");
  await expect(lists).toBeInViewport({ ratio: 1 });
  await page.screenshot({ path: "test-results/dial-buttons-small.png" });
});

test("an application without a rule gets one in place", async ({ page }) => {
  await open(page, makeRules(7), {
    activeRule: null,
    lastContext: { app: "Freeform", appId: "com.apple.freeform" } as any,
  });
  await expect(page.locator(".why")).toContainText("Freeform için kural yok");
  await expect(page.locator(".dial")).toHaveClass(/dial-resting/);
  await expect(current(page)).toHaveCount(0);
  await page.screenshot({ path: "test-results/dial-no-rule.png" });
  await page.getByRole("button", { name: "Kural ekle" }).click();
  const dialog = page.getByRole("dialog");
  await expect(
    dialog.getByRole("button", { name: "Freeform seçimini kaldır" }),
  ).toBeVisible();
  await dialog.getByRole("button", { name: "Kuralı uygula" }).click();
  const [saved] = await calls(page, "save_settings");
  expect(saved.settings.rules).toHaveLength(8);
  expect(saved.settings.rules[7].matcher.value[0].id).toBe(
    "com.apple.freeform",
  );
});

test("every pause explains itself and offers the way back", async ({
  page,
}) => {
  await open(page, makeRules(7), { player: { ...song, playing: false } });
  const why = page.locator(".why");
  await change(page, { manualOverride: true });
  await expect(why).toContainText("Müziği sen duraklattın.");
  await why.getByRole("button", { name: "Otomasyona dön" }).click();
  await change(page, {
    manualOverride: false,
    mediaInterrupted: true,
    activeRule: null,
    decision: "Başka medya sesi algılandı",
  });
  await page.getByRole("button", { name: "Bu sefer devam et" }).click();
  await change(page, { mediaInterrupted: false, enabled: false });
  await expect(why).toContainText("Otomasyon kapalı.");
  await expect(current(page)).toHaveCount(0);
  expect((await calls(page, "media_action")).map((c: any) => c.action)).toEqual(
    ["resumeAutomation", "play"],
  );
});

test("without a player or a rule the dial says what to do next", async ({
  page,
}) => {
  await open(page, makeRules(7), { player: null });
  await expect(
    page.getByRole("heading", { name: "Müzik kapalı" }),
  ).toBeVisible();
  await page.screenshot({ path: "test-results/dial-quiet.png" });
  await page.getByRole("button", { name: "YouTube Music’i aç" }).click();
  expect(await calls(page, "open_source")).toHaveLength(1);
  await change(page, { bridgeConnected: false });
  await expect(page.locator(".now-words")).toContainText("eklenti henüz bağlı");
  await page.locator(".now-words").getByRole("button").click();
  await expect(
    page.getByRole("heading", { name: "Tarayıcı", exact: true }),
  ).toBeVisible();
});

test("a first start shows one thing to do", async ({ page }) => {
  await open(page, [], { player: null, activeRule: null, lastContext: null });
  await expect(stations(page)).toHaveCount(0);
  await expect(page.locator(".now-words").getByRole("button")).toHaveCount(1);
  await page.screenshot({ path: "test-results/dial-first.png" });
  await page.getByRole("button", { name: "Kural ekle" }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
});

test("long titles and small windows keep everything in sight", async ({
  page,
}) => {
  await open(page, makeRules(9), {
    player: {
      ...song,
      track:
        "Yaz Ortasında Bir Gece Yarısı Otobüsüyle Eve Dönerken Dinlenen Uzun Şarkı (Canlı, 2019 Açıkhava Kaydı)",
      artist: "Çok Uzun Adlı Bir Topluluk ve Konuk Sanatçılar ".repeat(3),
    },
  });
  for (const [width, height] of [
    [760, 600],
    [1100, 780],
    [1600, 1000],
  ]) {
    await page.setViewportSize({ width, height });
    await fits(page);
  }
  await page.setViewportSize({ width: 760, height: 600 });
  await page.waitForTimeout(600);
  await page.screenshot({ path: "test-results/dial-small.png" });
});

test("rules read as sentences and keep their switches", async ({ page }) => {
  await page.setViewportSize({ width: 1100, height: 780 });
  const rules = makeRules(7);
  rules[1].action = { kind: "play", playlist: null };
  rules[2].matcher = {
    kind: "apps",
    value: [
      { id: "test.app.2", name: "Xcode", aliases: [] },
      { id: "test.app.8", name: "Visual Studio Code", aliases: [] },
    ],
  };
  rules[4].matcher = { kind: "domain", value: "github.com" };
  rules[5].matcher = { kind: "fileExtension", value: "pdf" };
  rules[6].action = { kind: "pause" };
  rules[0].enabled = false;
  await open(page, rules);
  await page.getByRole("button", { name: "Kurallar", exact: true }).click();
  const rows = page.locator(".rule");
  await expect(rows.locator("strong")).toHaveText([
    "Mail açılınca müzik durur",
    "Notlar açılınca Kıyı Yolu",
    "Word açılınca müzik devam eder",
    "Xcode veya Visual Studio Code açılınca Derin Oda",
    "Cursor açılınca Gece Vardiyası",
    "github.com açılınca Sera",
    "PDF açılınca Kıyı Yolu",
  ]);
  await expect(rows.nth(1)).toContainText("Kapalı");
  await expect(rows.nth(2)).toContainText("Şarkı seçilmedi");
  await expect(rows.nth(4)).toContainText("Şu an çalıyor");
  await page.screenshot({ path: "test-results/rules.png" });
  await page.getByRole("switch", { name: "Notlar kuralı" }).click();
  const [saved] = await calls(page, "save_settings");
  expect(saved.settings.rules[0].enabled).toBe(true);
  await page.getByText("Neden çalmadı?").click();
  await expect(page.locator(".why-not")).toContainText("test.app.3");
  await page.getByRole("button", { name: "Durumu yenile" }).click();
  await page.getByLabel("Kural ara").fill("github");
  await expect(rows).toHaveCount(1);
});

test("history shows the application, the rule and the time", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1100, height: 780 });
  const time = Math.floor(Date.now() / 1000);
  const played = (app: string, reason: string, ruleName: boolean) => ({
    time,
    message: `${app} · ${reason} → YouTube Music: Çal`,
    level: "info",
    playback: { app, reason, ruleName, player: "YouTube Music", action: "Çal" },
  });
  await open(page, makeRules(7), {
    activity: [
      played("Cursor", "Cursor kuralı", true),
      played("Word", "Word kuralı", true),
      { time, message: "YouTube Music yanıt vermedi", level: "error" },
    ],
  });
  await page.getByRole("button", { name: "Geçmiş" }).click();
  const rows = page.locator(".rule");
  await expect(rows).toHaveCount(3);
  await expect(rows.first()).toContainText("CursorCursor kuralı, Çal");
  await page.screenshot({ path: "test-results/history.png" });
});

test("nothing moves for people who reduced motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "reduce" });
  await open(page, makeRules(7));
  const moving = await page.evaluate(
    () =>
      [...document.querySelectorAll("*")].filter((el) => {
        const style = getComputedStyle(el);
        return (
          (style.transitionProperty !== "none" &&
            parseFloat(style.transitionDuration) > 0) ||
          style.animationName !== "none"
        );
      }).length,
  );
  expect(moving).toBe(0);
});
