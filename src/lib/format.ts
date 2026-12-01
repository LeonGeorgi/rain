export const fmt = (value: number | null | undefined, digits = 0) =>
  value == null
    ? "—"
    : value.toLocaleString("en-GB", {
        maximumFractionDigits: digits,
        minimumFractionDigits: digits,
      });
export const dateLabel = (date?: string) =>
  date
    ? new Date(date + "T00:00:00Z").toLocaleDateString("en-GB", {
        day: "numeric",
        month: "long",
        year: "numeric",
        timeZone: "UTC",
      })
    : "—";
export const comparisonColors = [
  "var(--rain-comparison-1)",
  "var(--rain-comparison-2)",
  "var(--rain-comparison-3)",
];
