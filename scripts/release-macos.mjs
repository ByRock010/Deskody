// Prepares the files of a macOS release in dist-releases/<version>. Publishes nothing.
//   build: universal DMG, extension ZIP and the unsigned update package
//   sign:  signs the update package and writes latest.json; asks for the key's password
import { spawnSync } from "node:child_process";
import { createHash, createPublicKey, verify } from "node:crypto";
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { homedir, tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { parseArgs } from "node:util";

const { positionals, values } = parseArgs({
  allowPositionals: true,
  options: {
    app: { type: "string" },
    config: { type: "string", default: "src-tauri/tauri.conf.json" },
    directory: { type: "string" },
    key: { type: "string", default: join(homedir(), ".tauri", "deskody.key") },
    url: { type: "string" },
  },
});
const json = async (path) => JSON.parse(await readFile(path, "utf8"));
const run = (command, args, options = {}) => {
  const result = spawnSync(command, args, { stdio: "inherit", ...options });
  if (result.status !== 0) throw new Error(`${command} failed`);
};
const config = await json(values.config);
const version = config.version;
const directory = resolve(values.directory ?? join("dist-releases", version));
const packageName = "Deskody_macOS_universal.app.tar.gz";
const packagePath = join(directory, packageName);
const url =
  values.url ??
  `https://github.com/ByRock010/Deskody/releases/download/v${version}/${packageName}`;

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
  const check = await mkdtemp(join(tmpdir(), "deskody-release-"));
  try {
    run("tar", ["-xzf", packagePath, "-C", check]);
    run("codesign", [
      "--verify",
      "--strict",
      "--all-architectures",
      join(check, "Deskody.app"),
    ]);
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
      env: { ...process.env, CI: "true" },
    },
  );
  const bundle = "src-tauri/target/universal-apple-darwin/release/bundle";
  await cp(
    join(bundle, "dmg", `Deskody_${version}_universal.dmg`),
    join(directory, "Deskody_macOS_universal.dmg"),
  );
  await archive(join(bundle, "macos", "Deskody.app"));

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
else if (positionals[0] === "sign") await sign();
else throw new Error("Usage: release-macos.mjs build | sign");
