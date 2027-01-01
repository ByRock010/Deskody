// Prepares the files of a macOS release in dist-releases/<version>. Publishes nothing.
//   build:    universal DMG, extension ZIP and the unsigned update package, notarized by Apple
//   notarize: repeats only Apple's part for the finished build, e.g. after a network failure
//   sign:     signs the update package and writes latest.json; asks for the key's password
// Needs a "Developer ID Application" certificate in the keychain and the notarytool profile
// "deskody". --ad-hoc leaves both out, for trying the script; never publish such files.
import { spawnSync } from "node:child_process";
import { createHash, createPublicKey, verify } from "node:crypto";
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { homedir, tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";

const { positionals, values } = parseArgs({
  allowPositionals: true,
  options: {
    "ad-hoc": { type: "boolean", default: false },
    app: { type: "string" },
    bundle: {
      type: "string",
      default: "src-tauri/target/universal-apple-darwin/release/bundle",
    },
    config: { type: "string", default: "src-tauri/tauri.conf.json" },
    directory: { type: "string" },
    key: { type: "string", default: join(homedir(), ".tauri", "deskody.key") },
    profile: { type: "string", default: "deskody" },
    url: { type: "string" },
  },
});
const json = async (path) => JSON.parse(await readFile(path, "utf8"));
const run = (command, args, options = {}) => {
  const result = spawnSync(command, args, { stdio: "inherit", ...options });
  if (result.status !== 0) throw new Error(`${command} failed`);
};
const read = (command, args) => {
  const result = spawnSync(command, args, {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "inherit"],
  });
  return { ok: result.status === 0, text: result.stdout ?? "" };
};
const notarized = !values["ad-hoc"];
const config = await json(values.config);
const version = config.version;
const directory = resolve(values.directory ?? join("dist-releases", version));
const packageName = "Deskody_macOS_universal.app.tar.gz";
const packagePath = join(directory, packageName);
const diskImage = join(directory, "Deskody_macOS_universal.dmg");
const builtApp = join(values.bundle, "macos", "Deskody.app");
const builtImage = join(
  values.bundle,
  "dmg",
  `Deskody_${version}_universal.dmg`,
);
const url =
  values.url ??
  `https://github.com/ByRock010/Deskody/releases/download/v${version}/${packageName}`;

/** The certificate's hash: its name is ambiguous once a renewed certificate is added. */
function signingIdentity() {
  const { text } = read("security", [
    "find-identity",
    "-v",
    "-p",
    "codesigning",
  ]);
  const found = text.match(/([0-9A-F]{40}) "Developer ID Application: /);
  if (!found)
    throw new Error(
      'No "Developer ID Application" certificate in the keychain. Create it in Xcode > Settings > Accounts > Manage Certificates.',
    );
  return found[1];
}

function checkNotaryProfile() {
  if (
    !read("xcrun", [
      "notarytool",
      "history",
      "--keychain-profile",
      values.profile,
    ]).ok
  )
    throw new Error(
      `Apple did not accept the notary profile "${values.profile}". Unlock the screen and check the connection, or save it again: xcrun notarytool store-credentials ${values.profile}`,
    );
}

/** Asks Apple to check the disk image; its ticket also covers the application inside. */
async function notarize() {
  checkNotaryProfile();
  console.log("Waiting for Apple to check the disk image...");
  const { text } = read("xcrun", [
    "notarytool",
    "submit",
    builtImage,
    "--keychain-profile",
    values.profile,
    "--wait",
    "--output-format",
    "json",
  ]);
  let result = {};
  try {
    result = JSON.parse(text);
  } catch {
    // Without an answer there is no status; reported below.
  }
  if (result.status !== "Accepted") {
    if (result.id)
      spawnSync(
        "xcrun",
        ["notarytool", "log", result.id, "--keychain-profile", values.profile],
        { stdio: "inherit" },
      );
    throw new Error(
      `Apple did not notarize the disk image: ${result.status ?? "no answer"}`,
    );
  }
  for (const path of [builtImage, builtApp])
    run("xcrun", ["stapler", "staple", path]);
  // The same decision as on a user's Mac.
  run("spctl", [
    "--assess",
    "--type",
    "open",
    "--context",
    "context:primary-signature",
    "--verbose",
    builtImage,
  ]);
  run("spctl", ["--assess", "--type", "execute", "--verbose", builtApp]);
}

async function collect() {
  await mkdir(directory, { recursive: true });
  if (notarized) await notarize();
  await cp(builtImage, diskImage);
  await archive(builtApp);
}

async function archive(app) {
  // Extended attributes would become extra files and break the code signature.
  run(
    "tar",
    [
      "--no-xattrs",
      "--no-mac-metadata",
      "-czf",
      packagePath,
      "-C",
      resolve(app, ".."),
      "Deskody.app",
    ],
    {
      env: { ...process.env, COPYFILE_DISABLE: "1" },
    },
  );
  await checkPackage();
}

async function checkPackage() {
  const check = await mkdtemp(join(tmpdir(), "deskody-release-"));
  try {
    run("tar", ["-xzf", packagePath, "-C", check]);
    const app = join(check, "Deskody.app");
    run("codesign", ["--verify", "--strict", "--all-architectures", app]);
    if (notarized) run("xcrun", ["stapler", "validate", app]);
  } finally {
    await rm(check, { recursive: true });
  }
}

async function build() {
  const cargo = await readFile("src-tauri/Cargo.toml", "utf8");
  for (const [name, found] of [
    ["package.json", (await json("package.json")).version],
    ["package-lock.json", (await json("package-lock.json")).version],
    ["Cargo.toml", cargo.match(/^version = "(.+)"$/m)?.[1]],
  ])
    if (found !== version)
      throw new Error(`${name} is ${found}, tauri.conf.json is ${version}`);
  // Both are checked before the long build.
  const identity = notarized ? signingIdentity() : "-";
  if (notarized) checkNotaryProfile();
  // Files of an earlier build must not pass for this one if a step fails.
  for (const path of [
    diskImage,
    packagePath,
    join(directory, "latest.json"),
    builtImage,
  ])
    await rm(path, { force: true });
  await mkdir(directory, { recursive: true });
  run(
    process.execPath,
    [
      "scripts/run.mjs",
      "tauri",
      "build",
      "--target",
      "universal-apple-darwin",
      "--bundles",
      "app,dmg",
    ],
    {
      env: { ...process.env, CI: "true", APPLE_SIGNING_IDENTITY: identity },
    },
  );
  run(process.execPath, ["scripts/package-extension.mjs"]);
  const extension = (await json("dist-extensions/chromium/manifest.json"))
    .version;
  const staging = await mkdtemp(join(tmpdir(), "deskody-release-"));
  try {
    await cp("dist-extensions/chromium", join(staging, "Deskody Bridge"), {
      recursive: true,
      filter: (path) => !path.endsWith(".DS_Store"),
    });
    const zip = join(directory, `Deskody-Bridge-${extension}-Chromium.zip`);
    await rm(zip, { force: true });
    run("zip", ["-q", "-X", "-r", zip, "Deskody Bridge"], { cwd: staging });
  } finally {
    await rm(staging, { recursive: true });
  }
  await collect();
}

/** Repeats the application's check: a package signed with another key reaches nobody. */
function verifySignature(data, signature, publicKey) {
  const lines = (text) => Buffer.from(text, "base64").toString().split("\n");
  const key = Buffer.from(lines(publicKey)[1], "base64");
  const [, main, trusted, global] = lines(signature);
  const signed = Buffer.from(main, "base64");
  if (!key.subarray(2, 10).equals(signed.subarray(2, 10)))
    throw new Error(
      "The signing key does not belong to the public key in the application",
    );
  const ed25519 = createPublicKey({
    key: Buffer.concat([
      Buffer.from("302a300506032b6570032100", "hex"),
      key.subarray(10),
    ]),
    format: "der",
    type: "spki",
  });
  const comment = trusted.replace(/^trusted comment: /, "");
  const hash = createHash("blake2b512").update(data).digest();
  if (
    signed.subarray(0, 2).toString() !== "ED" ||
    !verify(null, hash, ed25519, signed.subarray(10)) ||
    !verify(
      null,
      Buffer.concat([signed.subarray(10), Buffer.from(comment)]),
      ed25519,
      Buffer.from(global, "base64"),
    )
  )
    throw new Error("The signature is not valid");
  if (!comment.split("\t").includes(`version:${version}`))
    throw new Error(`The signature is not bound to version ${version}`);
}

async function sign() {
  const publicKey = config.plugins.updater.pubkey;
  if (!publicKey)
    throw new Error("tauri.conf.json has no updater public key yet");
  await checkPackage();
  // Passed as a path only, so the CLI asks for the password itself.
  run(process.execPath, [
    "node_modules/@tauri-apps/cli/tauri.js",
    "signer",
    "sign",
    "--private-key-path",
    values.key,
    "--app-version",
    version,
    packagePath,
  ]);
  const signature = (await readFile(`${packagePath}.sig`, "utf8")).trim();
  verifySignature(await readFile(packagePath), signature, publicKey);
  const entry = { signature, url };
  await writeFile(
    join(directory, "latest.json"),
    JSON.stringify(
      {
        version,
        pub_date: new Date().toISOString(),
        platforms: { "darwin-aarch64": entry, "darwin-x86_64": entry },
      },
      null,
      2,
    ) + "\n",
  );
  // Its content is in latest.json; only the four release files stay.
  await rm(`${packagePath}.sig`);
  console.log(`Deskody ${version} is signed: ${directory}`);
}

if (values.app) {
  await mkdir(directory, { recursive: true });
  await archive(values.app);
}
if (positionals[0] === "build") await build();
else if (positionals[0] === "notarize") await collect();
else if (positionals[0] === "sign") await sign();
else throw new Error("Usage: release-macos.mjs build | notarize | sign");
