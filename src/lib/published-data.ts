import {
  validateDataset,
  type DatasetReference,
  type StationManifest,
} from "./datasets.ts";

export async function loadStationData(stationId: string, signal: AbortSignal) {
  const base = `${import.meta.env.BASE_URL}data/`;
  const response = await fetch(`${base}stations.json`, {
    signal,
    cache: "no-cache",
  });
  if (!response.ok)
    throw new Error(
      `The published data is unavailable (HTTP ${response.status}).`,
    );
  const manifest = (await response.json()) as StationManifest;
  if (manifest.schemaVersion !== 1 || !Array.isArray(manifest.stations))
    throw new Error("Unrecognised station directory.");
  const station = manifest.stations.find((station) => station.id === stationId);
  if (!station)
    throw new Error("No data has been published for this station yet.");
  async function load(ref: DatasetReference, period: string) {
    if (ref.path !== `${stationId}/${period}.json`)
      throw new Error("Invalid station path.");
    const result = await fetch(
      `${base}${ref.path}?v=${encodeURIComponent(ref.revision)}`,
      { signal, cache: "no-cache" },
    );
    if (!result.ok)
      throw new Error(
        `The station file is unavailable (HTTP ${result.status}).`,
      );
    const data = validateDataset(await result.json(), stationId);
    if (data.revision !== ref.revision)
      throw new Error("The data has just been updated. Please refresh again.");
    return data;
  }
  const [history, current] = await Promise.all([
    load(station.history, "history"),
    load(station.current, "current"),
  ]);
  if (signal.aborted) throw signal.reason;
  return { history, current, updatedAt: manifest.updatedAt };
}
