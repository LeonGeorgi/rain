import Foundation

enum ChartMode: String, CaseIterable, Identifiable {
    case cumulative = "Cumulative"
    case daily = "Daily trend"
    var id: String { rawValue }
}

enum ReferencePeriod: String, CaseIterable, Identifiable {
    case all = "All years"
    case normal = "1991–2020"
    var id: String { rawValue }
}

struct ChartPoint: Identifiable {
    let day: Int
    let dateLabel: String
    let median: Double?
    let low50: Double?
    let high50: Double?
    let low90: Double?
    let high90: Double?
    let minimum: Double?
    let maximum: Double?
    let observed: Double?
    let solidObserved: Double?
    let assistedObserved: Double?
    let reportedMinimum: Double?
    let forecast: ForecastDistribution?
    var id: Int { day }
}

struct ForecastDistribution {
    let median: Double
    let low50: Double
    let high50: Double
    let low90: Double
    let high90: Double
    let minimum: Double
    let maximum: Double
}

struct RainAnalysis {
    let points: [ChartPoint]
    let completeYears: Int
    let firstReferenceYear: Int?
    let lastReferenceYear: Int?
    let lastExactDate: String?
    let exactTotal: Double?
    let reportedThrough: String?
    let reportedMinimumTotal: Double?
    let missingDays: Int
    let yearsAbove: Int?
    let hasGap: Bool
    let assistedStartDay: Int?

    private static let monthDays: [String] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MM-dd"
        return (0..<365).map { day in
            formatter.string(from: calendar.date(byAdding: .day, value: day, to: utcDate(2001, 1, 1))!)
        }
    }()

    var latestPoint: ChartPoint? { points.last { $0.observed != nil } }

    static func availableYears(_ data: StationData, provider: Provider) -> [Int] {
        let latest = Int(data.current.from.prefix(4)) ?? Calendar.current.component(.year, from: .now)
        let measured = (data.history.rows + data.current.rows)
            .filter(provider.accepts)
            .compactMap { Int($0.date.prefix(4)) }
        return Array(Set(measured + [latest])).filter { $0 <= latest }.sorted(by: >)
    }

    static func calculate(_ data: StationData, provider: Provider, year: Int,
                          reference: ReferencePeriod, mode: ChartMode, bandwidth: Int = 11) -> RainAnalysis {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let calendar = monthDays
        let kernel = gaussianKernel(bandwidth)
        let radius = (kernel.count - 1) / 2
        let historical = Dictionary(grouping: data.history.rows) { Int($0.date.prefix(4)) ?? 0 }
        var series: [(year: Int, values: [Double])] = []
        for (candidate, rows) in historical {
            if candidate == year || (reference == .normal && !(1991...2020).contains(candidate)) { continue }
            let dayCount = utcCalendar.dateComponents([.day],
                from: utcDate(candidate, 1, 1), to: utcDate(candidate + 1, 1, 1)).day!
            guard rows.count == dayCount, rows.first?.date == "\(candidate)-01-01",
                  rows.last?.date == "\(candidate)-12-31", rows.allSatisfy(provider.accepts) else { continue }
            var total = 0.0
            var values: [Double] = []
            for row in rows {
                total += row.rain!
                if row.date.hasSuffix("02-29") { continue }
                values.append(mode == .cumulative ? total : row.rain!)
            }
            series.append((candidate, mode == .daily ? smooth(values, cyclic: true, kernel: kernel) : values))
        }
        series.sort { $0.year < $1.year }

        let selected = (data.history.rows + data.current.rows).filter { Int($0.date.prefix(4)) == year }
        var exact: [DayRow] = []
        var expected = "\(year)-01-01"
        for row in selected {
            guard row.date == expected, provider.accepts(row) else { break }
            exact.append(row)
            expected = nextDay(expected)
        }
        var total = 0.0
        var observed: [Double] = []
        for row in exact {
            total += row.rain!
            if !row.date.hasSuffix("02-29") { observed.append(mode == .cumulative ? total : row.rain!) }
        }
        if mode == .daily {
            if exact.count == utcCalendar.dateComponents([.day],
                from: utcDate(year, 1, 1), to: utcDate(year + 1, 1, 1)).day {
                observed = smooth(observed, cyclic: true, kernel: kernel)
            } else if !observed.isEmpty {
                let previous = data.history.rows.filter { $0.date.hasPrefix("\(year - 1)-") && !$0.date.hasSuffix("02-29") }
                let tail = Array(previous.suffix(radius))
                let padding = tail.count == radius && tail.allSatisfy(provider.accepts) ? tail.map { $0.rain! } : []
                let historicalMedian = calendar.indices.map { index in
                    quantile(series.map { $0.values[index] }.sorted(), 0.5) ?? 0
                }
                observed = smoothAssisted(padding + observed, outputStart: padding.count,
                                          outputCount: observed.count, kernel: kernel,
                                          historicalMedian: historicalMedian)
            }
        }

        let lastUsable = selected.last(where: provider.accepts)?.date
        var reportedTotal = 0.0
        var missing = 0
        var reported: [Double] = []
        if let lastUsable {
            for row in selected where row.date <= lastUsable {
                if provider.accepts(row) { reportedTotal += row.rain! } else { missing += 1 }
                if !row.date.hasSuffix("02-29") { reported.append(reportedTotal) }
            }
        }
        let gap = selected.count > exact.count
        let later = lastUsable.map { $0 > (exact.last?.date ?? "") } ?? false
        let complete = exact.count == utcCalendar.dateComponents([.day],
            from: utcDate(year, 1, 1), to: utcDate(year + 1, 1, 1)).day
        let assistedStartIndex = mode == .daily && !complete && !observed.isEmpty
            ? max(0, observed.count - radius) : nil
        let lastIndex = observed.count - 1
        let points = calendar.enumerated().map { index, monthDay -> ChartPoint in
            let sorted = series.map { $0.values[index] }.sorted()
            let current = index < observed.count ? observed[index] : nil
            let solid = assistedStartIndex.map { index < $0 } ?? true
            let assisted = assistedStartIndex.map { index >= max(0, $0 - 1) } ?? false
            let projected: [Double] = mode == .cumulative && lastIndex >= 0 && index >= lastIndex
                ? series.map { observed[lastIndex] + $0.values[index] - $0.values[lastIndex] }.sorted()
                : []
            let forecast: ForecastDistribution? = projected.isEmpty ? nil : ForecastDistribution(
                median: quantile(projected, 0.5)!, low50: quantile(projected, 0.25)!,
                high50: quantile(projected, 0.75)!, low90: quantile(projected, 0.05)!,
                high90: quantile(projected, 0.95)!, minimum: projected.first!, maximum: projected.last!)
            return ChartPoint(day: index + 1, dateLabel: monthDay,
                median: quantile(sorted, 0.5), low50: quantile(sorted, 0.25),
                high50: quantile(sorted, 0.75), low90: quantile(sorted, 0.05),
                high90: quantile(sorted, 0.95), minimum: sorted.first, maximum: sorted.last,
                observed: current, solidObserved: solid ? current : nil,
                assistedObserved: assisted ? current : nil,
                reportedMinimum: mode == .cumulative && later && index < reported.count ? reported[index] : nil,
                forecast: forecast)
        }
        let above = lastIndex >= 0 ? series.filter { $0.values[lastIndex] > observed[lastIndex] }.count : nil
        return RainAnalysis(points: points, completeYears: series.count,
            firstReferenceYear: series.first?.year, lastReferenceYear: series.last?.year,
            lastExactDate: exact.last?.date, exactTotal: exact.isEmpty ? nil : total,
            reportedThrough: later ? lastUsable : nil,
            reportedMinimumTotal: later ? reportedTotal : nil,
            missingDays: missing, yearsAbove: above, hasGap: gap,
            assistedStartDay: assistedStartIndex.map { $0 + 1 })
    }

    private static func quantile(_ sorted: [Double], _ p: Double) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let position = Double(sorted.count - 1) * p
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        return sorted[lower] + (sorted[upper] - sorted[lower]) * (position - Double(lower))
    }

    private static func gaussianKernel(_ bandwidth: Int) -> [Double] {
        let sigma = Double(max(1, bandwidth))
        let radius = max(4, bandwidth * 4)
        return (-radius...radius).map { offset in
            exp(-0.5 * pow(Double(offset) / sigma, 2))
        }
    }

    private static func smooth(_ values: [Double], cyclic: Bool, kernel: [Double]) -> [Double] {
        guard !values.isEmpty else { return [] }
        let radius = (kernel.count - 1) / 2
        return values.indices.map { index in
            var sum = 0.0
            var weight = 0.0
            for offset in -radius...radius {
                var other = index + offset
                if cyclic { other = (other % values.count + values.count) % values.count }
                guard values.indices.contains(other) else { continue }
                let w = kernel[offset + radius]
                sum += values[other] * w
                weight += w
            }
            return sum / weight
        }
    }

    private static func smoothAssisted(_ values: [Double], outputStart: Int, outputCount: Int,
                                       kernel: [Double], historicalMedian: [Double]) -> [Double] {
        let radius = (kernel.count - 1) / 2
        let fullWeight = kernel.reduce(0, +)
        return (0..<outputCount).map { outputIndex in
            let center = outputStart + outputIndex
            var observedTotal = 0.0
            var observedWeight = 0.0
            for offset in -radius...radius {
                let inputIndex = center + offset
                guard values.indices.contains(inputIndex) else { continue }
                let weight = kernel[offset + radius]
                observedTotal += values[inputIndex] * weight
                observedWeight += weight
            }
            guard observedWeight < fullWeight,
                  historicalMedian.indices.contains(outputIndex) else {
                return observedTotal / observedWeight
            }
            let missingWeight = fullWeight - observedWeight
            return (observedTotal + historicalMedian[outputIndex] * missingWeight) / fullWeight
        }
    }

    private static func utcDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = year
        components.month = month
        components.day = day
        return components.date!
    }

    private static func nextDay(_ string: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        let date = formatter.date(from: string)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return formatter.string(from: calendar.date(byAdding: .day, value: 1, to: date)!)
    }
}
