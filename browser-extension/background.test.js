import { readFileSync } from "node:fs";
import { createHmac, webcrypto } from "node:crypto";
import { runInNewContext } from "node:vm";
import { expect, it, vi } from "vitest";

const source = readFileSync(
  new URL("./background.js", import.meta.url),
  "utf8",
).replace('import { youtubeMusicUrl } from "./media-target.js";', "");
const key = "a".repeat(64);
// What Deskody answers to prove that it knows the pairing key.
const proof = (nonce, token = key) =>
  createHmac("sha256", token).update(`deskody-bridge:${nonce}`).digest("hex");

const event = () => ({ addListener() {} });
const tab = {
  id: 1,
  url: "https://music.youtube.com/",
  active: true,
  windowId: 1,
};
/** Runs the real background script against `answer`, which stands for the port's owner. */
function run({ sendMessage = async () => ({}), answer }) {
  const session = {};
  const requests = [];
  const context = {
    chrome: {
      storage: {
        local: { get: async () => ({ token: key }), setAccessLevel: async () => {} },
        session: {
          get: async () => ({}),
          set: async (values) => void Object.assign(session, values),
          remove: async () => {},
        },
        onChanged: event(),
      },
      tabs: {
        query: async () => [tab],
        sendMessage,
        onActivated: event(),
        onUpdated: event(),
        onRemoved: event(),
      },
      windows: {
        getLastFocused: async () => ({ id: 1, focused: true }),
        onFocusChanged: event(),
      },
      alarms: { create() {}, onAlarm: event() },
      runtime: { onMessage: event(), openOptionsPage() {} },
      action: { onClicked: event() },
    },
    URL,
    AbortSignal,
    TextEncoder,
    crypto: webcrypto,
    queueMicrotask,
    setTimeout,
    setInterval() {},
    fetch: async (url, options) => {
      requests.push({ path: new URL(url).pathname, ...options });
      return answer(new URL(url).pathname, options);
    },
    youtubeMusicUrl: (value) => value,
  };
  runInNewContext(source, context);
  return { context, requests, session };
}
const reply = (status, text = "") => ({
  ok: status === 200,
  status,
  headers: { get: (name) => (name === "x-deskody-media-version" ? "1" : null) },
  text: async () => text,
  json: async () => null,
});

it.each([
  ["answers everything with success", () => reply(200, "ok")],
  ["repeats the question", (_path, { headers }) => reply(200, headers["x-deskody-nonce"])],
  [
    "proves another key",
    (_path, { headers }) => reply(200, proof(headers["x-deskody-nonce"], "b".repeat(64))),
  ],
  ["is a Deskody without the check", (path) => reply(path === "/hello" ? 404 : 200)],
])("tells nothing to a program that %s", async (_name, answer) => {
  const { context, requests, session } = run({ answer });
  await new Promise((resolve) => setTimeout(resolve)); // The stored key is loaded.
  await context.report();
  expect(requests.length).toBeGreaterThan(0);
  expect(requests.every((r) => r.path === "/hello")).toBe(true);
  const sent = JSON.stringify(requests);
  expect(sent).not.toContain(key);
  expect(sent).not.toContain("music.youtube.com");
  expect(session.connection).not.toBe("Bağlı");
});

it("asks for a new proof before every report", async () => {
  const { context, requests, session } = run({
    answer: (path, { headers }) =>
      path === "/hello" ? reply(200, proof(headers["x-deskody-nonce"])) : reply(200),
  });
  await new Promise((resolve) => setTimeout(resolve)); // The stored key is loaded.
  await context.report();
  await context.report();
  expect(session.connection).toBe("Bağlı");
  const order = requests.map((r) => r.path);
  expect(order.filter((path) => path === "/context").length).toBeGreaterThan(1);
  order.forEach((path, i) => {
    if (path === "/context") expect(order[i - 1]).toBe("/hello");
  });
  const nonces = requests.filter((r) => r.path === "/hello").map((r) => r.headers["x-deskody-nonce"]);
  expect(new Set(nonces).size).toBe(nonces.length);
  expect(nonces.every((nonce) => /^[a-f0-9]{64}$/.test(nonce))).toBe(true);
});

it.each([
  ["playlists", []],
  ["collection", []],
  ["upcoming", [{ title: "Next" }]],
  ["suggestions", [{ title: "Suggested" }]],
  ["lyrics", { text: "Words", source: "" }],
])("hands over the answer to %s with its acknowledgement", async (action, value) => {
  const bodies = [];
  const { context } = run({
    sendMessage: async (_id, message) =>
      message.type === "command" ? { ok: true, [action]: value } : {},
    answer: (path, options) => {
      if (path === "/hello")
        return reply(200, proof(options.headers["x-deskody-nonce"]));
      bodies.push(JSON.parse(options.body));
      return reply(200);
    },
  });
  await vi.waitFor(() => expect(typeof context.report).toBe("function"));
  await context.report();
  await context.handleCommand({ id: "asked", action }, tab, {});
  await vi.waitFor(() => expect(bodies.at(-1).acknowledged).toBe("asked"));
  expect(bodies.at(-1).commandResult).toEqual({ [action]: value });
});

it.each(["seek", "next"])(
  "never attaches a %s acknowledgement to a state read started before it",
  async (action) => {
    const bodies = [];
    let position = 30;
    let trackId = "track-a";
    let duration = 158;
    let releaseState;
    let first = false;
    const { context } = run({
      sendMessage: async (_id, message) => {
        if (message.type === "command") {
          position =
            message.command.action === "seek" ? message.command.position : 0;
          if (message.command.action === "next") {
            trackId = "track-b";
            duration = 238;
          }
          return { ok: true };
        }
        const sample = {
          playing: false,
          media: { trackId, duration, position },
        };
        if (first) {
          first = false;
          await new Promise((resolve) => {
            releaseState = resolve;
          });
        }
        return sample;
      },
      answer: (path, options) => {
        if (path === "/hello")
          return reply(200, proof(options.headers["x-deskody-nonce"]));
        bodies.push(JSON.parse(options.body));
        return reply(200);
      },
    });
    await vi.waitFor(() => expect(typeof context.report).toBe("function"));
    await context.report(); // Negotiate rich media before the overlapping state read.
    bodies.length = 0;
    first = true;
    const reporting = context.report();
    await vi.waitFor(() => expect(releaseState).toBeTypeOf("function"));
    await context.handleCommand(
      { id: "command-new", action, position: 154 },
      tab,
      {},
    );
    releaseState();
    await reporting;
    await vi.waitFor(() => expect(bodies.length).toBeGreaterThanOrEqual(2));
    expect(bodies[0].musicPlaying).toBe(false);
    expect(bodies[0].acknowledged).toBeNull();
    expect(bodies.at(-1).acknowledged).toBe("command-new");
    expect(bodies[0].music.position).toBe(30);
    expect(bodies[0].music.duration).toBe(158);
    expect(bodies.at(-1).music.position).toBe(action === "seek" ? 154 : 0);
    expect(bodies.at(-1).music.duration).toBe(action === "seek" ? 158 : 238);
    expect(bodies.at(-1).music.trackId).toBe(
      action === "seek" ? "track-a" : "track-b",
    );
  },
);
