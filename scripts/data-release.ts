import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { appendFile, mkdir, mkdtemp, readFile, rename, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { unzipSync, zipSync } from "fflate";
import type { StationManifest } from "../src/lib/datasets.ts";
import { validatePublishedData } from "./validate-data.ts";

const directory = fileURLToPath(new URL("../public/data/", import.meta.url));
const repository = process.env.GITHUB_REPOSITORY ?? "LeonGeorgi/rain";
const tag = "weather-data";
type Asset = { id: number; name: string; state: string; created_at: string };

function gh(...args: string[]) {
  return execFileSync("gh", args, { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
}

function snapshots(): Asset[] {
  const release = JSON.parse(gh("api", `repos/${repository}/releases/tags/${tag}`)) as {
    assets: Asset[];
  };
  return release.assets
    .filter(
      (asset) => asset.state === "uploaded" && /^rain-data-[a-f0-9]{64}\.zip$/.test(asset.name),
    )
    .sort((a, b) => b.created_at.localeCompare(a.created_at) || b.id - a.id);
}

export function snapshotName(bytes: Uint8Array) {
  return `rain-data-${createHash("sha256").update(bytes).digest("hex")}.zip`;
}

export async function packSnapshot(from: string, manifest: StationManifest) {
  const paths = [
    "stations.json",
    ...manifest.stations.flatMap((station) => [station.history.path, station.current.path]),
  ].sort();
  const files: Record<string, Uint8Array> = {};
  for (const path of paths) files[path] = await readFile(join(from, path));
  // Fixed ZIP timestamps make identical datasets produce identical archives.
  return zipSync(files, { level: 6, mtime: new Date(1980, 0, 1) });
}

export async function unpackSnapshot(bytes: Uint8Array, name: string, target: string) {
  if (name !== snapshotName(bytes)) throw new Error("Snapshot checksum mismatch.");
  const files = unzipSync(bytes, {
    filter: (entry) => {
      if (!/^(stations\.json|[a-zA-Z0-9-]+\/(history|current)\.json)$/.test(entry.name)) {
        throw new Error(`Unexpected snapshot path: ${entry.name}`);
      }
      return true;
    },
  });
  await mkdir(dirname(target), { recursive: true });
  const temporary = await mkdtemp(join(dirname(target), ".rain-data-"));
  const incoming = join(temporary, "incoming"),
    previous = join(temporary, "previous");
  try {
    await mkdir(incoming);
    for (const [path, data] of Object.entries(files)) {
      await mkdir(dirname(join(incoming, path)), { recursive: true });
      await writeFile(join(incoming, path), data);
    }
    // An older snapshot must remain loadable when the station catalog changes.
    // CI and publication additionally validate against the current catalog.
    await validatePublishedData(incoming, false);
    let hadPrevious = false;
    try {
      await rename(target, previous);
      hadPrevious = true;
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    }
    try {
      await rename(incoming, target);
    } catch (error) {
      if (hadPrevious) await rename(previous, target);
      throw error;
    }
  } finally {
    await rm(temporary, { recursive: true, force: true });
  }
}

async function download(name?: string) {
  const asset = name ? snapshots().find((asset) => asset.name === name) : snapshots()[0];
  if (!asset)
    throw new Error(`No completed weather snapshot found in ${repository}, release ${tag}.`);
  const temporary = await mkdtemp(join(tmpdir(), "rain-download-"));
  try {
    gh(
      "release",
      "download",
      tag,
      "--repo",
      repository,
      "--pattern",
      asset.name,
      "--dir",
      temporary,
    );
    await unpackSnapshot(await readFile(join(temporary, asset.name)), asset.name, directory);
    console.log(`Loaded ${asset.name}`);
  } finally {
    await rm(temporary, { recursive: true, force: true });
  }
}

async function publish() {
  const manifest = await validatePublishedData(directory);
  const bytes = await packSnapshot(directory, manifest),
    name = snapshotName(bytes);
  const changed = snapshots()[0]?.name !== name;
  if (changed) {
    const temporary = await mkdtemp(join(tmpdir(), "rain-publish-"));
    try {
      const path = join(temporary, name);
      await writeFile(path, bytes);
      // Only an older matching asset can be replaced; the active one stays intact.
      gh("release", "upload", tag, path, "--repo", repository, "--clobber");
      const uploaded = snapshots()[0];
      if (uploaded?.name !== name) throw new Error("The uploaded snapshot is not available.");
      console.log(`Published ${name}`);
    } finally {
      await rm(temporary, { recursive: true, force: true });
    }
  } else console.log("Published weather data is unchanged.");
  // Cleanup failure must not turn a successfully published snapshot into a failed update.
  try {
    for (const asset of snapshots().slice(2))
      gh("release", "delete-asset", tag, asset.name, "--repo", repository, "--yes");
  } catch (error) {
    console.warn("Could not remove older snapshots:", error);
  }
  if (process.env.GITHUB_OUTPUT)
    await appendFile(process.env.GITHUB_OUTPUT, `changed=${changed}\n`);
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  const [command, name, ...extra] = process.argv.slice(2);
  if (
    extra.length ||
    (command !== "download" && command !== "publish") ||
    (command === "publish" && name)
  ) {
    throw new Error("Usage: node scripts/data-release.ts download [snapshot-name] | publish");
  }
  if (command === "download") await download(name);
  else await publish();
}
