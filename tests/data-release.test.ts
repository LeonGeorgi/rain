import assert from "node:assert/strict";
import { test } from "node:test";
import { access, mkdir, mkdtemp, readFile, readdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { unzipSync, zipSync } from "fflate";
import { makeDataset } from "../scripts/dataset.ts";
import { packSnapshot, snapshotName, unpackSnapshot } from "../scripts/data-release.ts";
import { validatePublishedData } from "../scripts/validate-data.ts";
import type { Dataset, StationManifest } from "../src/lib/datasets.ts";

async function fixture(t: { after: (fn: () => Promise<void>) => void }) {
  const root = await mkdtemp(join(tmpdir(), "rain-snapshot-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const source = join(root, "source"),
    target = join(root, "target");
  const fetchedAt = "2026-01-03T00:00:00Z";
  const history = makeDataset(
    "47662",
    "2025-12-31",
    "2025-12-31",
    [["2025-12-31", 2, 8]],
    fetchedAt,
    "https://example.com",
  );
  const current = makeDataset(
    "47662",
    "2026-01-01",
    "2026-01-02",
    [
      ["2026-01-01", 0, 8],
      ["2026-01-02", 4, 8],
    ],
    fetchedAt,
    "https://example.com",
  );
  const reference = (dataset: Dataset, period: string) => ({
    path: `47662/${period}.json`,
    revision: dataset.revision,
    fetchedAt: dataset.fetchedAt,
    from: dataset.from,
    to: dataset.to,
  });
  const manifest: StationManifest = {
    schemaVersion: 1,
    updatedAt: fetchedAt,
    historyEndYear: 2025,
    stations: [
      {
        id: "47662",
        name: "Earlier station catalog",
        history: reference(history, "history"),
        current: reference(current, "current"),
      },
    ],
  };
  const files = {
    "stations.json": Buffer.from(JSON.stringify(manifest)),
    "47662/history.json": Buffer.from(JSON.stringify(history)),
    "47662/current.json": Buffer.from(JSON.stringify(current)),
  };
  for (const [path, bytes] of Object.entries(files)) {
    await mkdir(dirname(join(source, path)), { recursive: true });
    await writeFile(join(source, path), bytes);
  }
  await mkdir(target);
  await writeFile(join(target, "previous.txt"), "keep on failure");
  return { root, source, target, manifest, files };
}

test("snapshots are deterministic, contain only manifest files, and restore data from an earlier catalog", async (t) => {
  const f = await fixture(t);
  await writeFile(join(f.source, "leftover.tmp"), "not published");
  const bytes = await packSnapshot(f.source, f.manifest);
  assert.deepEqual(bytes, await packSnapshot(f.source, f.manifest));
  assert.deepEqual(Object.keys(unzipSync(bytes)).sort(), Object.keys(f.files).sort());
  await unpackSnapshot(bytes, snapshotName(bytes), f.target);
  for (const [path, expected] of Object.entries(f.files))
    assert.deepEqual(await readFile(join(f.target, path)), expected);
  await assert.rejects(access(join(f.target, "previous.txt")));
  assert.deepEqual(await validatePublishedData(f.target, false), f.manifest);
  await assert.rejects(validatePublishedData(f.target), /Invalid station manifest/);
  assert.deepEqual((await readdir(f.root)).sort(), ["source", "target"]);
});

test("checksum failures and malformed ZIP files leave existing local data untouched", async (t) => {
  const f = await fixture(t);
  const bytes = await packSnapshot(f.source, f.manifest);
  const corrupt = bytes.slice();
  corrupt[0] ^= 1;
  await assert.rejects(unpackSnapshot(corrupt, snapshotName(bytes), f.target), /checksum/);
  const invalid = Buffer.from("not a ZIP");
  await assert.rejects(unpackSnapshot(invalid, snapshotName(invalid), f.target));
  assert.equal(await readFile(join(f.target, "previous.txt"), "utf8"), "keep on failure");
  assert.deepEqual((await readdir(f.root)).sort(), ["source", "target"]);
});

test("a correctly hashed snapshot still rejects invalid measurements and revision mismatches before replacement", async (t) => {
  const f = await fixture(t);
  const current = JSON.parse(f.files["47662/current.json"].toString());
  current.rows[0][1] = 100;
  const bytes = zipSync({ ...f.files, "47662/current.json": Buffer.from(JSON.stringify(current)) });
  await assert.rejects(unpackSnapshot(bytes, snapshotName(bytes), f.target), /revision/);
  assert.equal(await readFile(join(f.target, "previous.txt"), "utf8"), "keep on failure");
  assert.deepEqual((await readdir(f.root)).sort(), ["source", "target"]);
});

test("unexpected archive paths cannot write outside the data directory", async (t) => {
  const f = await fixture(t);
  const bytes = zipSync({ ...f.files, "../escaped.txt": Buffer.from("escape") });
  await assert.rejects(
    unpackSnapshot(bytes, snapshotName(bytes), f.target),
    /Unexpected snapshot path/,
  );
  await assert.rejects(access(join(f.root, "escaped.txt")));
  assert.equal(await readFile(join(f.target, "previous.txt"), "utf8"), "keep on failure");
});
