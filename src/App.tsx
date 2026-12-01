import { useEffect, useMemo, useRef, useState } from "react";
import { StationMapDialog } from "@/components/StationMapDialog";
import { Methodology } from "@/components/Methodology";
import { analyze, availableYears, stationToday } from "@/lib/rain";
import { RainChart } from "@/components/RainChart";
import { fmt, dateLabel, comparisonColors } from "@/lib/format";
import { countries, stations, providerNames } from "@/lib/stations";
import type { Dataset } from "@/lib/datasets";
import { loadStationData } from "@/lib/published-data";
function download(blob: Blob, name: string) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}
export default function App() {
  const [stationId, setStationId] = useState("47662");
  const [history, setHistory] = useState<Dataset | null>(null);
  const [current, setCurrent] = useState<Dataset | null>(null);
  const [status, setStatus] = useState("Loading Tokyo data …");
  const [error, setError] = useState("");
  const [storageWarning, setStorageWarning] = useState(false);
  const [busy, setBusy] = useState(true);
  const [reload, setReload] = useState(0);
  const [mode, setMode] = useState<"cumulative" | "gaussian">("cumulative");
  const [reference, setReference] = useState<"all" | "normal">("all");
  const [bands, setBands] = useState(["50", "90", "range"]);
  const [compare, setCompare] = useState(false);
  const [requestedYear, setRequestedYear] = useState<number | null>(null);
  const svgRef = useRef<SVGSVGElement>(null);
  const station = stations.find((s) => s.id === stationId)!;
  const provider = station.provider;
  const today = stationToday(station.timeZone);
  const latestYear = Number(current?.from.slice(0, 4) ?? today.slice(0, 4));
  const yearOptions = useMemo(
    () =>
      availableYears(
        history?.rows ?? [],
        current?.rows ?? [],
        latestYear,
        stations.find((s) => s.id === stationId)!.provider,
      ),
    [history, current, latestYear, stationId],
  );
  const selectedYear =
    requestedYear !== null && yearOptions.includes(requestedYear)
      ? requestedYear
      : latestYear;
  const yearIndex = yearOptions.indexOf(selectedYear);
  const exportName = `${provider}-${station.sourceId}-${selectedYear}-${mode}`;
  const selectedSource =
    selectedYear === latestYear ? current?.source : history?.source;
  useEffect(() => {
    const abort = new AbortController();
    async function run() {
      setBusy(true);
      setError("");
      setHistory(null);
      setCurrent(null);
      setStatus("Loading published station data …");
      try {
        const data = await loadStationData(
          stationId,
          abort.signal,
          (history, current) => {
            if (abort.signal.aborted) return;
            if (history) setHistory(history);
            if (current) setCurrent(current);
          },
        );
        if (abort.signal.aborted) return;
        setHistory(data.history);
        setCurrent(data.current);
        setStorageWarning(data.storageWarning);
        setStatus(`Published on ${dateLabel(data.updatedAt.slice(0, 10))}`);
      } catch (error) {
        if (abort.signal.aborted) return;
        setError(
          error instanceof Error
            ? error.message
            : "The published data could not be loaded.",
        );
        setStatus("Last locally saved data");
      } finally {
        if (!abort.signal.aborted) setBusy(false);
      }
    }
    void run();
    return () => abort.abort();
  }, [stationId, reload]);
  const data = useMemo(
    () =>
      analyze(
        history?.rows ?? [],
        current?.rows ?? [],
        reference,
        mode,
        stations.find((s) => s.id === stationId)!.provider,
        { year: selectedYear },
      ),
    [history, current, reference, mode, stationId, selectedYear],
  );
  const cumulative = useMemo(
    () =>
      mode === "cumulative"
        ? data
        : analyze(
            history?.rows ?? [],
            current?.rows ?? [],
            reference,
            "cumulative",
            stations.find((s) => s.id === stationId)!.provider,
            { year: selectedYear },
          ),
    [history, current, reference, mode, data, stationId, selectedYear],
  );
  const topYears = cumulative.ranking.slice(0, 3).map((r) => r.year);
  const years = compare ? topYears : [];
  const median =
    cumulative.last >= 0 ? cumulative.points[cumulative.last].median : null;
  const toggle = (key: string) =>
    setBands((v) =>
      v.includes(key) ? v.filter((x) => x !== key) : [...v, key],
    );
  const exportCSV = () => {
    const unit = mode === "cumulative" ? "mm" : "mm_per_day";
    const header = [
      "day_of_year",
      "month_day",
      "n_historical_years",
      ...[
        "median",
        "p25",
        "p75",
        "p05",
        "p95",
        "min",
        "max",
        `selected_${selectedYear}`,
        ...years.map((year) => `year_${year}`),
      ].map((name) => `${name}_${unit}`),
      "station",
      "historical_source",
      "selected_source",
      "license",
    ];
    const cell = (value: unknown) =>
      typeof value === "number"
        ? String(Math.round(value * 1000000) / 1000000)
        : `"${String(value ?? "").replaceAll('"', '""')}"`;
    const rows = data.points.map((point, index) =>
      [
        index + 1,
        point.date,
        data.series.length,
        point.median,
        point.low50,
        point.high50,
        point.low90,
        point.high90,
        point.min,
        point.max,
        point.current,
        ...years.map(
          (year) =>
            data.series.find((series) => series.year === year)?.values[index],
        ),
        `${providerNames[provider]} ${station.sourceId} ${station.name}`,
        history?.source,
        selectedSource,
        provider === "dwd"
          ? "Source: DWD CDC; processed; https://creativecommons.org/licenses/by/4.0/"
          : provider === "knmi"
            ? "Source: KNMI; processed; CC0; KNMI is not involved and does not necessarily endorse this work; https://www.knmi.nl/copyright"
            : provider === "ghcn"
              ? `Menne et al. (2012), GHCN-Daily v3; NOAA NCEI; https://doi.org/10.7289/V5D21VHZ; accessed ${history?.fetchedAt.slice(0, 10)}`
              : "",
      ]
        .map(cell)
        .join(","),
    );
    download(
      new Blob([header.join(",") + "\n" + rows.join("\n")], {
        type: "text/csv;charset=utf-8",
      }),
      `${exportName}.csv`,
    );
  };
  const exportPNG = async () => {
    let url: string | undefined;
    try {
      if (!svgRef.current) return;
      const svg = svgRef.current.cloneNode(true) as SVGSVGElement;
      // Resolve inherited CSS colors before serializing the standalone SVG.
      const sourceNodes = [
        svgRef.current,
        ...svgRef.current.querySelectorAll("*"),
      ];
      const exportNodes = [svg, ...svg.querySelectorAll("*")];
      sourceNodes.forEach((node, index) => {
        const style = getComputedStyle(node);
        for (const property of ["fill", "stroke", "color"]) {
          (exportNodes[index] as SVGElement).style.setProperty(
            property,
            style.getPropertyValue(property),
          );
        }
      });
      const theme = getComputedStyle(svgRef.current);
      const scale = Math.max(1, 900 / svg.width.baseVal.value);
      svg.setAttribute("width", String(svg.width.baseVal.value * scale));
      svg.setAttribute("height", String(svg.height.baseVal.value * scale));
      url = URL.createObjectURL(
        new Blob([new XMLSerializer().serializeToString(svg)], {
          type: "image/svg+xml",
        }),
      );
      const img = new Image();
      await new Promise<void>((resolve, reject) => {
        img.onload = () => resolve();
        img.onerror = reject;
        img.src = url!;
      });
      const canvas = document.createElement("canvas");
      canvas.width = img.width * 2;
      canvas.height = (img.height + 110) * 2;
      const ctx = canvas.getContext("2d")!;
      ctx.scale(2, 2);
      ctx.fillStyle = theme.getPropertyValue("--background").trim();
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      ctx.fillStyle = theme.getPropertyValue("--foreground").trim();
      ctx.font = "600 20px system-ui";
      ctx.fillText(
        `${station.name} · ${selectedYear} · ${mode === "cumulative" ? "Cumulative precipitation" : "Precipitation · Gaussian σ = 11 days"}`,
        25,
        30,
      );
      ctx.font = "12px system-ui";
      ctx.fillText(
        `${providerNames[provider]} ${station.sourceId} · ${data.series.length} complete years · Through ${data.lastDate ?? "—"} · Median / ${bands.join(" / ")} · Comparison ${years.join(", ") || "off"}`,
        25,
        53,
        img.width - 50,
      );
      ctx.fillText(
        provider === "dwd"
          ? `Source: DWD CDC · processed · CC BY 4.0 (creativecommons.org/licenses/by/4.0/)${selectedYear === latestYear ? " · Provisional values" : ""}`
          : provider === "ghcn"
            ? "Source: NOAA NCEI · GHCN-Daily v3 · Menne et al. (2012) · doi.org/10.7289/V5D21VHZ"
            : provider === "knmi"
              ? "Source: KNMI · CC0 · processed · KNMI is not involved and does not necessarily endorse this work"
              : "Source: Japan Meteorological Agency · data.jma.go.jp/risk/obsdl/",
        25,
        75,
        img.width - 50,
      );
      ctx.drawImage(img, 0, 100);
      canvas.toBlob((blob) => {
        if (blob) download(blob, `${exportName}.png`);
      }, "image/png");
    } catch {
      setError("PNG export failed. CSV export is still available.");
    } finally {
      if (url) URL.revokeObjectURL(url);
    }
  };
  useEffect(() => {
    const ctx = (
      document as Document & {
        modelContext?: {
          registerTool: (t: unknown, o: unknown) => Promise<void>;
        };
      }
    ).modelContext;
    if (!ctx) return;
    const lifecycle = new AbortController();
    void Promise.resolve(
      ctx.registerTool(
        {
          name: "get_precipitation_summary",
          description:
            "Read the currently displayed station, data coverage and cumulative rainfall comparison.",
          inputSchema: {
            type: "object",
            properties: {},
            additionalProperties: false,
          },
          annotations: { readOnlyHint: true },
          execute: (input: unknown) => {
            if (
              !input ||
              typeof input !== "object" ||
              Object.keys(input).length
            )
              throw new Error("Expected an empty object.");
            return {
              station: station.name,
              stationId,
              year: selectedYear,
              mode,
              reference,
              completeYears: data.series.length,
              lastExactDate: data.lastDate,
              exactTotalMm: cumulative.total,
              reportedThrough: cumulative.reportedThrough,
              reportedMinimumMm: cumulative.hasLaterObservations
                ? cumulative.reportedMinimumTotal
                : null,
              missingOrUnusableDays: cumulative.missingOrUnusableDays,
              historicalYearsAbove: cumulative.higher,
              loading: busy,
              error: error || null,
            };
          },
        },
        { signal: lifecycle.signal },
      ),
    ).catch(() => {});
    return () => lifecycle.abort();
  }, [
    station,
    stationId,
    selectedYear,
    mode,
    reference,
    data,
    cumulative,
    busy,
    error,
  ]);
  return (
    <div className="app">
      <main>
        <h1 className="sr-only">
          Daily precipitation compared with historical records
        </h1>
        <div className="toolbar">
          <div className="station-picker">
            <label htmlFor="station">Station</label>
            <div className="station-controls">
              <select
                id="station"
                aria-label="Select weather station"
                value={stationId}
                onChange={(event) => setStationId(event.target.value)}
              >
                {countries.map((country) => (
                  <optgroup key={country.id} label={country.name}>
                    {stations
                      .filter((s) => s.country === country.id)
                      .map((s) => (
                        <option key={s.id} value={s.id}>
                          {s.name}
                          {s.jp ? ` · ${s.jp}` : ""}
                        </option>
                      ))}
                  </optgroup>
                ))}
              </select>
              <StationMapDialog station={station} onSelect={setStationId} />
            </div>
          </div>
          <div className="year-picker">
            <label htmlFor="year">Year</label>
            <div className="year-controls">
              <button
                type="button"
                aria-label="Previous year"
                disabled={busy || yearIndex >= yearOptions.length - 1}
                onClick={() => setRequestedYear(yearOptions[yearIndex + 1])}
              >
                −
              </button>
              <select
                id="year"
                aria-label="Displayed year"
                value={selectedYear}
                disabled={busy}
                onChange={(event) =>
                  setRequestedYear(Number(event.target.value))
                }
              >
                {yearOptions.map((year) => (
                  <option key={year} value={year}>
                    {year}
                  </option>
                ))}
              </select>
              <button
                type="button"
                aria-label="Next year"
                disabled={busy || yearIndex <= 0}
                onClick={() => setRequestedYear(yearOptions[yearIndex - 1])}
              >
                +
              </button>
            </div>
          </div>
          <div className="view-controls" role="group" aria-label="Chart view">
            <button
              aria-pressed={mode === "cumulative"}
              onClick={() => setMode("cumulative")}
            >
              Cumulative
            </button>
            <button
              aria-pressed={mode === "gaussian"}
              onClick={() => setMode("gaussian")}
            >
              Daily trend
            </button>
          </div>
          <div className="reference">
            <label htmlFor="reference">Reference</label>
            <select
              id="reference"
              aria-label="Select historical reference period"
              value={reference}
              onChange={(event) =>
                setReference(event.target.value as typeof reference)
              }
            >
              <option value="all">
                All years through{" "}
                {history?.to.slice(0, 4) ?? Number(today.slice(0, 4)) - 1}
              </option>
              <option value="normal">1991–2020</option>
            </select>
          </div>
        </div>
        <section className="plot" aria-label="Precipitation analysis">
          <div className="plot-meta">
            <p>
              {data.series.length
                ? `${data.series[0].year}–${data.series.at(-1)!.year} · ${data.series.length} complete reference years`
                : "Historical daily data"}
              {mode === "gaussian" ? " · Gaussian smoothing, σ = 11 days" : ""}
            </p>
            <div className="export-buttons" aria-label="Export">
              <button
                onClick={exportCSV}
                disabled={!data.series.length}
                aria-label="Download calculated data as CSV"
              >
                CSV ↓
              </button>
              <button
                onClick={exportPNG}
                disabled={!data.series.length}
                aria-label="Download chart as PNG"
              >
                PNG ↓
              </button>
            </div>
          </div>
          {data.series.length ? (
            <RainChart
              data={data}
              mode={mode}
              bands={bands}
              years={years}
              svgRef={svgRef}
            />
          ) : (
            <div className="empty-chart" aria-busy={busy}>
              <h3>
                {busy
                  ? "Loading observations …"
                  : "No complete data series available"}
              </h3>
              <p>
                {busy
                  ? status
                  : "Select another station or try loading the data again."}
              </p>
            </div>
          )}
          <div className="legend">
            <span className="legend-item current-year">
              <i style={{ background: "var(--rain-current)" }} />
              {selectedYear}
            </span>
            {mode === "cumulative" && data.hasLaterObservations && (
              <span className="legend-item reported-minimum">
                <i />
                Reported minimum after gaps
              </span>
            )}
            <span className="legend-item">
              <i style={{ background: "var(--primary)" }} />
              Median
            </span>
            <div
              className="band-controls"
              role="group"
              aria-label="Historical distribution"
            >
              {[
                ["50", "50%"],
                ["90", "90%"],
                ["range", "Min–Max"],
              ].map(([key, label]) => (
                <label className="legend-check" key={key}>
                  <input
                    type="checkbox"
                    checked={bands.includes(key)}
                    onChange={() => toggle(key)}
                  />
                  <span className={`swatch swatch-${key}`} />
                  {label}
                </label>
              ))}
            </div>
            <label className="legend-check comparison-toggle">
              <input
                type="checkbox"
                checked={compare}
                onChange={(event) => setCompare(event.target.checked)}
              />
              Comparison years
            </label>
          </div>
          {compare && topYears.length > 0 && (
            <div className="comparison-legend">
              {topYears.map((year, i) => (
                <span className="legend-item" key={year}>
                  <i style={{ background: comparisonColors[i] }} />
                  {year}
                </span>
              ))}
              <span className="comparison-note">
                Highest totals through the same date
              </span>
            </div>
          )}
        </section>
        <section
          className="stats"
          aria-label="Comparison through the same calendar day"
        >
          <div>
            <span>
              Through{" "}
              {data.lastDate
                ? dateLabel(data.lastDate)
                : "the last complete day"}
            </span>
            <p>
              {fmt(cumulative.last >= 0 ? cumulative.total : null, 1)}
              <small> mm</small>
            </p>
            <em>Precipitation {selectedYear}</em>
          </div>
          <div>
            <span>Historical median</span>
            <p>
              {fmt(median, 1)}
              <small> mm</small>
            </p>
            <em>
              {median && cumulative.last >= 0
                ? `${cumulative.total >= median ? "+" : ""}${fmt((cumulative.total / median - 1) * 100, 1)}% relative to the median`
                : "—"}
            </em>
          </div>
          <div>
            <span>Historical years with more precipitation</span>
            <p>
              {cumulative.last >= 0 && data.series.length
                ? cumulative.higher
                : "—"}
              <small> / {data.series.length}</small>
            </p>
            <em>All comparisons through the same date</em>
          </div>
        </section>
        <div className="data-status" aria-live="polite">
          <span>
            {status}
            {provider === "dwd" && current && selectedYear === latestYear
              ? " · Current DWD values are provisional"
              : provider === "ghcn"
                ? " · GHCN-Daily observations may be revised"
                : ""}
          </span>
          <button disabled={busy} onClick={() => setReload((v) => v + 1)}>
            Refresh
          </button>
        </div>
        {error && (
          <div role="alert" className="notice">
            {error}
            {history ? " Previously loaded data remains available." : ""}
          </div>
        )}
        {storageWarning && (
          <div className="notice">
            This browser does not allow persistent storage. Data is kept in
            memory for this session only.
          </div>
        )}
        {data.hasLaterObservations && (
          <div className="notice">
            The solid curve is exact{" "}
            {data.lastDate
              ? `through ${dateLabel(data.lastDate)}`
              : "for no continuous day from 1 January"}
            . The dotted continuation is a lower bound of ≥{" "}
            {fmt(data.reportedMinimumTotal, 1)} mm through{" "}
            {dateLabel(data.reportedThrough)}, because{" "}
            {data.missingOrUnusableDays}{" "}
            {data.missingOrUnusableDays === 1 ? "day is" : "days are"} missing
            or unusable. Rankings remain limited to the exact period.
          </div>
        )}
        {data.gap && !data.hasLaterObservations && (
          <div className="notice">
            The selected year’s curve stops before the first missing or unusable
            daily observation.
          </div>
        )}
        {!busy && data.last < 0 && (
          <div className="notice">
            No continuous usable observations from 1 January are available for{" "}
            {selectedYear}.
          </div>
        )}
        <Methodology station={station} excluded={data.excluded} today={today} />
      </main>
    </div>
  );
}
