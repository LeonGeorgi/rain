import { readFile } from "node:fs/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import { resolve } from "node:path";
import { stations } from "../src/lib/stations.ts";
import { summarizeCoverage, validateDataset, type StationManifest } from "../src/lib/datasets.ts";
import { makeDataset } from "./dataset.ts";

export async function validatePublishedData(
  directory = fileURLToPath(new URL("../public/data/", import.meta.url)),
  checkCatalog = true,
) {
  const manifest: StationManifest = JSON.parse(
    await readFile(resolve(directory, "stations.json"), "utf8"),
  );
  if (
    manifest.schemaVersion !== 1 ||
    !Number.isFinite(Date.parse(manifest.updatedAt)) ||
    !Array.isArray(manifest.stations) ||
    !manifest.stations.length ||
    manifest.stations.some((station) => !/^[a-zA-Z0-9-]+$/.test(station.id)) ||
    new Set(manifest.stations.map((station) => station.id)).size !== manifest.stations.length ||
    (checkCatalog && manifest.stations.length !== stations.length)
  ) {
    throw new Error("Invalid station manifest.");
  }
  for (const entry of manifest.stations) {
    const station = stations.find((station) => station.id === entry.id);
    if (checkCatalog && (!station || entry.name !== station.name || entry.jp !== station.jp))
      throw new Error(`Unknown or mismatched station ${entry.id}.`);
    for (const period of ["history", "current"] as const) {
      const ref = entry[period];
      if (ref.path !== `${entry.id}/${period}.json`) throw new Error("Invalid dataset path.");
      const data = validateDataset(
        JSON.parse(await readFile(resolve(directory, ref.path), "utf8")),
        entry.id,
      );
      const expected = makeDataset(
        data.stationId,
        data.from,
        data.to,
        data.rows,
        data.fetchedAt,
        data.source,
      );
      if (
        data.revision !== expected.revision ||
        data.revision !== ref.revision ||
        data.from !== ref.from ||
        data.to !== ref.to ||
        data.fetchedAt !== ref.fetchedAt
      ) {
        throw new Error(`Dataset revision/metadata mismatch: ${ref.path}.`);
      }
      if (
        period === "history" &&
        ((checkCatalog && data.from !== station!.historyStart) ||
          data.to !== `${Number(entry.current.from.slice(0, 4)) - 1}-12-31`)
      ) {
        throw new Error(`Historical coverage mismatch: ${ref.path}.`);
      }
      if (
        period === "current" &&
        data.from !== `${Number(entry.history.to.slice(0, 4)) + 1}-01-01`
      ) {
        throw new Error(`Current-year coverage mismatch: ${ref.path}.`);
      }
      if (
        period === "current" &&
        entry.coverage &&
        station &&
        JSON.stringify(entry.coverage) !==
          JSON.stringify(summarizeCoverage(data.rows, station.provider))
      ) {
        throw new Error(`Coverage summary mismatch: ${ref.path}.`);
      }
    }
  }
  return manifest;
}

if (process.argv[1] && pathToFileURL(resolve(process.argv[1])).href === import.meta.url) {
  const manifest = await validatePublishedData();
  console.log(
    `Validated ${manifest.stations.length} stations and ${manifest.stations.length * 2} datasets.`,
  );
}
