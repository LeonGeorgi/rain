import { useEffect, useRef, useState } from "react";
import { monthNames, monthTicks, type Analysis } from "@/lib/rain";
import { fmt, comparisonColors } from "@/lib/format";

export function RainChart({
  data,
  mode,
  bands,
  years,
  svgRef,
}: {
  data: Analysis;
  mode: string;
  bands: string[];
  years: number[];
  svgRef: React.RefObject<SVGSVGElement | null>;
}) {
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(1000);
  const [hover, setHover] = useState<number | null>(null);
  useEffect(() => {
    const r = new ResizeObserver((e) =>
      setWidth(Math.max(300, e[0].contentRect.width)),
    );
    if (box.current) r.observe(box.current);
    return () => r.disconnect();
  }, []);
  const height = width < 600 ? 320 : 430,
    left = width < 600 ? 42 : 54,
    right = 18,
    top = 32,
    bottom = 42,
    pw = width - left - right,
    ph = height - top - bottom;
  const selected = data.series.filter((s) => years.includes(s.year));
  const max = Math.max(
    1,
    ...data.points.map((p) =>
      Math.max(
        p.current ?? 0,
        p.reportedMinimum ?? 0,
        bands.includes("range")
          ? (p.max ?? 0)
          : bands.includes("90")
            ? (p.high90 ?? 0)
            : (p.high50 ?? 0),
      ),
    ),
    ...selected.flatMap((s) => s.values),
  );
  const raw = max / 5,
    mag = 10 ** Math.floor(Math.log10(raw));
  const step =
    [1, 2, 2.5, 5, 10].map((x) => x * mag).find((x) => x >= raw) ?? mag * 10;
  const yMax = Math.ceil(max / step) * step;
  const x = (i: number) => left + (i / 364) * pw,
    y = (v: number) => top + ph - (v / yMax) * ph;
  const line = (values: (number | null)[]) =>
    values
      .map((v, i) =>
        v === null
          ? ""
          : `${i === 0 || values[i - 1] === null ? "M" : "L"}${x(i).toFixed(2)},${y(v).toFixed(2)}`,
      )
      .join(" ");
  const area = (lo: "low50" | "low90", hi: "high50" | "high90") =>
    line(data.points.map((p) => p[hi])) +
    " " +
    data.points
      .map((p, i) => ({ p, i }))
      .reverse()
      .map(({ p, i }) => `L${x(i).toFixed(2)},${y(p[lo] ?? 0).toFixed(2)}`)
      .join(" ") +
    " Z";
  const point = hover !== null ? data.points[hover] : null;
  const unit = mode === "cumulative" ? "mm" : "mm/day";
  return (
    <div ref={box} className="chart-shell">
      <svg
        ref={svgRef}
        xmlns="http://www.w3.org/2000/svg"
        width={width}
        height={height}
        viewBox={`0 0 ${width} ${height}`}
        role="img"
        aria-label={`${mode === "cumulative" ? "Cumulative precipitation" : "Smoothed daily precipitation"} with historical intervals. Use the arrow keys to select a calendar day.`}
        tabIndex={0}
        onKeyDown={(e) => {
          if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
            e.preventDefault();
            setHover((i) =>
              Math.max(
                0,
                Math.min(
                  364,
                  (i ?? data.last) + (e.key === "ArrowRight" ? 1 : -1),
                ),
              ),
            );
          }
          if (e.key === "Escape") setHover(null);
        }}
        onPointerMove={(e) => {
          const b = e.currentTarget.getBoundingClientRect();
          setHover(
            Math.max(
              0,
              Math.min(
                364,
                Math.round(
                  ((((e.clientX - b.left) * width) / b.width - left) / pw) *
                    364,
                ),
              ),
            ),
          );
        }}
        onPointerLeave={() => setHover(null)}
      >
        <rect width={width} height={height} fill="var(--background)" />
        <text
          x={left}
          y={15}
          fill="var(--muted-foreground)"
          fontSize="12"
          fontFamily="system-ui"
        >
          {mode === "cumulative"
            ? "Precipitation since 1 January (mm)"
            : "Average precipitation (mm/day)"}
        </text>
        {Array.from(
          { length: Math.round(yMax / step) + 1 },
          (_, i) => i * step,
        ).map((v) => (
          <g key={v}>
            <line
              x1={left}
              x2={width - right}
              y1={y(v)}
              y2={y(v)}
              stroke="var(--rain-grid)"
            />
            <text
              x={left - 12}
              y={y(v) + 4}
              textAnchor="end"
              fill="var(--muted-foreground)"
              fontSize="12"
              fontFamily="system-ui"
            >
              {fmt(v)}
            </text>
          </g>
        ))}
        {bands.includes("90") && (
          <path d={area("low90", "high90")} fill="var(--rain-band-90)" />
        )}
        {bands.includes("50") && (
          <path
            d={area("low50", "high50")}
            fill="var(--rain-band-50)"
            fillOpacity=".72"
          />
        )}
        {bands.includes("range") &&
          ["min", "max"].map((k) => (
            <path
              key={k}
              d={line(data.points.map((p) => p[k as "min" | "max"]))}
              fill="none"
              stroke="var(--rain-range)"
              strokeWidth="1"
            />
          ))}
        <path
          d={line(data.points.map((p) => p.median))}
          fill="none"
          stroke="var(--primary)"
          strokeWidth="2"
        />
        {selected.map((s) => (
          <path
            key={s.year}
            d={line(s.values)}
            fill="none"
            stroke={comparisonColors[years.indexOf(s.year) % 3]}
            strokeWidth="1.4"
          />
        ))}
        {!data.provisionalTail ? (
          <path
            d={line(data.points.map((p) => p.current))}
            fill="none"
            stroke="var(--rain-current)"
            strokeWidth="2.8"
          />
        ) : (
          <>
            <path
              d={line(
                data.points.map((p, i) =>
                  i <= data.last - 44 ? p.current : null,
                ),
              )}
              fill="none"
              stroke="var(--rain-current)"
              strokeWidth="2.8"
            />
            <path
              d={line(
                data.points.map((p, i) =>
                  i >= Math.max(0, data.last - 44) ? p.current : null,
                ),
              )}
              fill="none"
              stroke="var(--rain-current)"
              strokeWidth="2.8"
              strokeDasharray="5 4"
            />
          </>
        )}
        {mode === "cumulative" && data.hasLaterObservations && (
          <path
            d={line(
              data.points.map((p, i) =>
                i >= Math.max(0, data.last) ? p.reportedMinimum : null,
              ),
            )}
            fill="none"
            stroke="var(--rain-current)"
            strokeWidth="2.4"
            strokeDasharray="3 5"
            opacity=".85"
          />
        )}
        {data.last >= 0 && (
          <circle
            cx={x(data.last)}
            cy={y(data.points[data.last].current!)}
            r="4.5"
            fill="var(--rain-current)"
            stroke="var(--background)"
            strokeWidth="2"
          />
        )}
        {monthTicks.map(
          (i, m) =>
            (width >= 500 || m % 2 === 0) && (
              <text
                key={i}
                x={x(i)}
                y={height - 12}
                textAnchor="middle"
                fill="var(--muted-foreground)"
                fontSize={width < 500 ? 12 : 13}
                fontFamily="system-ui"
              >
                {monthNames[m]}
              </text>
            ),
        )}
        {point && (
          <g>
            <line
              x1={x(hover!)}
              x2={x(hover!)}
              y1={top}
              y2={height - bottom}
              stroke="var(--muted-foreground)"
              strokeDasharray="3 4"
            />
            {point.current !== null && (
              <circle
                cx={x(hover!)}
                cy={y(point.current)}
                r="4"
                fill="var(--rain-current)"
              />
            )}
          </g>
        )}
      </svg>
      {point && (
        <div
          className="chart-tooltip"
          style={{ left: Math.min(width - 205, Math.max(5, x(hover!) + 12)) }}
        >
          <strong>
            {Number(point.date.slice(3))}{" "}
            {monthNames[+point.date.slice(0, 2) - 1]}
          </strong>
          <span>
            Median{" "}
            <b>
              {fmt(point.median, 1)} {unit}
            </b>
          </span>
          <span>
            {data.year}{" "}
            <b style={{ color: "var(--rain-current)" }}>
              {point.current !== null
                ? fmt(point.current, 1)
                : point.reportedMinimum !== null
                  ? `≥ ${fmt(point.reportedMinimum, 1)}`
                  : "—"}{" "}
              {unit}
            </b>
          </span>
          <span>
            90%{" "}
            <b>
              {fmt(point.low90)}–{fmt(point.high90)} {unit}
            </b>
          </span>
        </div>
      )}
    </div>
  );
}
