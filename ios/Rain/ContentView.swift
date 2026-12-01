import Charts
import SwiftUI

private enum RainStyle {
    static let accent = Color(red: 0.04, green: 0.48, blue: 0.92)
    static let median = Color(red: 0.25, green: 0.62, blue: 0.88)
    static let range50 = Color(red: 0.16, green: 0.55, blue: 0.91)
    static let range90 = Color(red: 0.33, green: 0.67, blue: 0.93)
    static let rangeFull = Color(red: 0.48, green: 0.72, blue: 0.90)
    static let currentYear = Color(red: 0.96, green: 0.36, blue: 0.08)
    static let forecast = Color(red: 0.96, green: 0.36, blue: 0.08)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let background = Color(uiColor: .systemGroupedBackground)
}

struct ContentView: View {
    @Environment(RainStore.self) private var store
    @State private var showingStations = false
    @State private var year: Int?
    @State private var mode: ChartMode = .cumulative
    @State private var reference: ReferencePeriod = .all
    @State private var bandwidth = 11
    @State private var bandwidthDraft = 11.0
    @State private var showsForecast = false

    private var years: [Int] {
        guard let data = store.stationData, let station = store.selectedStation else { return [] }
        return RainAnalysis.availableYears(data, provider: station.provider)
    }

    private var activeYear: Int? {
        guard let first = years.first else { return nil }
        return year.flatMap { years.contains($0) ? $0 : nil } ?? first
    }

    private var forecastAvailable: Bool {
        guard mode == .cumulative, let activeYear, let data = store.stationData,
              let currentYear = Int(data.current.from.prefix(4)) else { return false }
        return activeYear == currentYear && !data.current.to.hasSuffix("12-31")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    stationHeader
                    if let station = store.selectedStation,
                       let data = store.stationData,
                       let activeYear {
                        periodControls
                        AnalysisDashboard(station: station, data: data, year: activeYear,
                                          mode: mode, reference: reference, bandwidth: bandwidth,
                                          showsForecast: showsForecast && forecastAvailable)
                    } else if store.isLoading {
                        loadingState
                    } else {
                        ContentUnavailableView("No observations", systemImage: "cloud.rain",
                                               description: Text(store.notice ?? "Please try refreshing."))
                            .frame(maxWidth: .infinity, minHeight: 360)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 40)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(RainStyle.background)
            .navigationTitle("Rain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(store.isLoading)
                        .accessibilityLabel("Refresh published data")
                }
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $showingStations) {
                StationPicker(selectedID: store.selectedStationID) { id in
                    showingStations = false
                    year = nil
                    Task { await store.select(id) }
                }
            }
        }
        .tint(RainStyle.accent)
        .task { await store.start() }
    }

    private var stationHeader: some View {
        VStack(alignment: .leading, spacing: 7) {
            Button { showingStations = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(store.selectedStation?.name ?? "Choose a station")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .minimumScaleFactor(0.68)
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(RainStyle.accent)
                }
                .foregroundStyle(.primary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Station: \(store.selectedStation?.name ?? "none"). Change station")

            HStack(spacing: 7) {
                if let station = store.selectedStation {
                    Image(systemName: "location.fill").font(.caption2).foregroundStyle(RainStyle.accent)
                    Text(station.provider.name)
                    if let jp = station.jp { Text("· \(jp)") }
                }
                if store.isLoading && store.stationData != nil { ProgressView().controlSize(.mini) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if let notice = store.notice {
                Label(notice, systemImage: store.showingCachedData ? "wifi.slash" : "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
    }

    private var periodControls: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                yearButton(systemName: "chevron.left", disabled: activeYear == years.last) { moveYear(by: 1) }
                Menu {
                    Picker("Year", selection: $year) {
                        ForEach(years, id: \.self) { value in Text(String(value)).tag(Optional(value)) }
                    }
                } label: {
                    Text(activeYear.map(String.init) ?? "—")
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.smooth(duration: 0.28), value: activeYear)
                        .frame(maxWidth: .infinity)
                }
                yearButton(systemName: "chevron.right", disabled: activeYear == years.first) { moveYear(by: -1) }
            }
            Picker("Chart mode", selection: $mode) {
                ForEach(ChartMode.allCases) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented)

            if mode == .daily {
                VStack(spacing: 7) {
                    HStack {
                        Label("Smoothing", systemImage: "waveform.path")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("σ \(Int(bandwidthDraft)) days")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(.snappy(duration: 0.18), value: Int(bandwidthDraft))
                    }
                    Slider(value: $bandwidthDraft, in: 2...30, step: 1, onEditingChanged: { editing in
                        if !editing { bandwidth = Int(bandwidthDraft) }
                    })
                    .accessibilityLabel("Gaussian smoothing bandwidth")
                    .accessibilityValue("\(Int(bandwidthDraft)) days")
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if forecastAvailable {
                Toggle(isOn: $showsForecast) {
                    Label("Typical remainder", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.subheadline)
                }
                .toggleStyle(.switch)
                .accessibilityHint("Projects the rest of the year from historical rainfall after today")
            }

            HStack {
                Label("Reference", systemImage: "calendar.badge.clock")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Picker("Reference period", selection: $reference) {
                        ForEach(ReferencePeriod.allCases) { period in Text(period.rawValue).tag(period) }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(reference.rawValue)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func yearButton(systemName: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.subheadline.weight(.bold))
                .frame(width: 34, height: 34)
                .background(Color(uiColor: .tertiarySystemFill), in: Circle())
        }
        .disabled(disabled)
        .accessibilityLabel(systemName == "chevron.left" ? "Previous year" : "Next year")
    }

    private var loadingState: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(RainStyle.accent)
            Text("Loading observations").font(.headline)
            Text("Preparing the historical comparison").font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 360)
    }

    private func moveYear(by offset: Int) {
        guard let activeYear, let index = years.firstIndex(of: activeYear),
              years.indices.contains(index + offset) else { return }
        year = years[index + offset]
    }
}

private struct StationPicker: View {
    @Environment(RainStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let selectedID: String
    let select: (String) -> Void

    private var filtered: [Station] {
        let stations = store.manifest?.stations ?? []
        guard !query.isEmpty else { return stations }
        return stations.filter { $0.displayName.localizedStandardContains(query) || $0.id.localizedStandardContains(query) }
    }

    private var groups: [(Provider, [Station])] {
        let providers: [Provider] = [.jma, .dwd, .ghcn, .knmi]
        return providers.compactMap { provider in
            let matches = filtered.filter { $0.provider == provider }
            return matches.isEmpty ? nil : (provider, matches)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.0.name) { provider, stations in
                    Section(provider.name) {
                        ForEach(stations) { station in
                            Button { select(station.id) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: station.id == selectedID ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(station.id == selectedID ? RainStyle.accent : Color.secondary.opacity(0.35))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(station.name).foregroundStyle(.primary)
                                        if let jp = station.jp { Text(jp).font(.caption).foregroundStyle(.secondary) }
                                    }
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, prompt: "Search stations")
            .navigationTitle("Stations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
}

private struct AnalysisDashboard: View {
    let station: Station
    let data: StationData
    let year: Int
    let mode: ChartMode
    let reference: ReferencePeriod
    let bandwidth: Int
    let showsForecast: Bool
    let analysis: RainAnalysis
    let cumulative: RainAnalysis

    init(station: Station, data: StationData, year: Int, mode: ChartMode,
         reference: ReferencePeriod, bandwidth: Int, showsForecast: Bool) {
        self.station = station
        self.data = data
        self.year = year
        self.mode = mode
        self.reference = reference
        self.bandwidth = bandwidth
        self.showsForecast = showsForecast
        let result = RainAnalysis.calculate(data, provider: station.provider, year: year,
                                            reference: reference, mode: mode, bandwidth: bandwidth)
        analysis = result
        cumulative = mode == .cumulative ? result : RainAnalysis.calculate(
            data, provider: station.provider, year: year, reference: reference, mode: .cumulative)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            ChartCard(analysis: analysis, mode: mode, year: year,
                      bandwidth: bandwidth, showsForecast: showsForecast, isCurrentYear: isCurrentYear,
                      referenceDescription: referenceDescription(analysis))
            insights
            if let minimum = cumulative.reportedMinimumTotal, let through = cumulative.reportedThrough {
                NoticeCard(text: "After a gap, at least \(number(minimum)) mm was reported through \(through). Rankings end at the last continuous day.")
            } else if cumulative.hasGap {
                NoticeCard(text: "The curve ends at the first missing or unusable observation.")
            }
            methodology
        }
    }

    private var insights: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Highlights", icon: "sparkles")
            VStack(spacing: 0) {
                InsightRow(icon: "drop.fill", tint: isCurrentYear ? RainStyle.currentYear : RainStyle.accent,
                           title: "Rainfall in \(year)",
                           value: cumulative.exactTotal.map { "\(number($0)) mm" } ?? "—",
                           detail: cumulative.lastExactDate.map { "Through \(friendlyDate($0))" } ?? "No continuous observations")
                Divider().padding(.leading, 62)
                InsightRow(icon: "chart.line.uptrend.xyaxis", tint: .indigo, title: "Historical median",
                           value: cumulative.latestPoint?.median.map { "\(number($0)) mm" } ?? "—", detail: comparisonDetail)
                Divider().padding(.leading, 62)
                InsightRow(icon: "calendar", tint: .mint, title: "Years above this total",
                           value: cumulative.yearsAbove.map { "\($0) of \(cumulative.completeYears)" } ?? "—",
                           detail: "Compared at the same calendar day")
                Divider().padding(.leading, 62)
                InsightRow(icon: "clock.arrow.circlepath", tint: .orange, title: "Latest published day",
                           value: shortDayLabel(String(data.current.to.suffix(5))),
                           detail: "Updated \(dateLabel(data.current.fetchedAt))")
            }
            .cardSurface(cornerRadius: 22)
        }
    }

    private var isCurrentYear: Bool { year == Int(data.current.from.prefix(4)) }

    private var comparisonDetail: String {
        guard let total = cumulative.exactTotal, let median = cumulative.latestPoint?.median, median > 0 else {
            return "At the same calendar day"
        }
        let difference = (total / median - 1) * 100
        return "\(abs(difference).formatted(.number.precision(.fractionLength(0))))% \(difference >= 0 ? "above" : "below") the median"
    }

    private var methodology: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text("Source: \(station.provider.name). Only complete historical calendar years and usable daily values are compared. Leap-day rain contributes to annual totals without a separate chart point. Historical bands describe past observations; they are not a forecast.")
                Text("At the open end of the daily trend, the missing future share of the centred Gaussian window is replaced by the historical median for that calendar day. This median-assisted section is shown as a dashed line and never extends past the latest observation.")
                Text("The cumulative projection anchors every complete reference year at the latest exact total, then adds the rainfall that followed in that historical year. Its median and ranges describe historical remainders rather than a weather forecast.")
                if station.provider == .dwd {
                    Text("DWD CDC · processed · CC BY 4.0. Current DWD values are provisional.")
                } else if station.provider == .knmi {
                    Text("KNMI · CC0 · processed. KNMI is not involved in this analysis.")
                } else if station.provider == .ghcn {
                    Text("NOAA NCEI · GHCN-Daily v3. Recent observations may be revised.")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, 10)
        } label: {
            Label("Data & methodology", systemImage: "info.circle").font(.headline).foregroundStyle(.primary)
        }
        .padding(16)
        .cardSurface(cornerRadius: 18)
    }

    private func referenceDescription(_ result: RainAnalysis) -> String {
        guard let first = result.firstReferenceYear, let last = result.lastReferenceYear else {
            return "No complete reference years"
        }
        return "\(first)–\(last) · \(result.completeYears) complete years"
    }
}

private struct ChartCard: View {
    let analysis: RainAnalysis
    let mode: ChartMode
    let year: Int
    let bandwidth: Int
    let showsForecast: Bool
    let isCurrentYear: Bool
    let referenceDescription: String
    @State private var selectedDay: Int?
    @State private var lineOpacity = 1.0

    private var selected: ChartPoint? {
        analysis.points.first { $0.day == (selectedDay ?? analysis.latestPoint?.day) }
    }

    private var unit: String { mode == .cumulative ? "mm" : "mm/day" }
    private var observedColor: Color { isCurrentYear ? RainStyle.currentYear : RainStyle.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            chartHeader
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 10)

            Chart {
                historicalMarks
                if showsForecast { forecastMarks }
                observationMarks
                selectionMarks
            }
            .chartXScale(domain: 1...365)
            .chartYScale(domain: .automatic(includesZero: true))
            .chartXAxis {
                AxisMarks(values: [15, 105, 196, 288]) { value in
                    AxisGridLine().foregroundStyle(.clear)
                    AxisValueLabel(anchor: .top) {
                        if let day = value.as(Int.self) {
                            Text([15: "JAN", 105: "APR", 196: "JUL", 288: "OCT"][day] ?? "")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.secondary.opacity(0.18))
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(amount.formatted(.number.precision(.fractionLength(0))))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .chartPlotStyle { plot in plot.background(Color(uiColor: .systemBackground)) }
            .chartXSelection(value: $selectedDay)
            .sensoryFeedback(.selection, trigger: selectedDay)
            .frame(height: 270)
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .accessibilityLabel("Rainfall in \(year), historical distribution and median")

            chartLegend
                .padding(.horizontal, 18)
                .padding(.top, 13)
            if showsForecast, let yearEnd = analysis.points.last?.forecast,
               let current = analysis.latestPoint?.observed {
                forecastSummary(yearEnd: yearEnd, current: current)
                    .padding(.horizontal, 18)
                    .padding(.top, 13)
            }
            if analysis.assistedStartDay != nil {
                Text("The dashed tail uses the historical median where the centred window extends beyond the latest observation.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 18)
                    .padding(.top, 9)
            }
            Color.clear.frame(height: 17)
        }
        .cardSurface(cornerRadius: 24)
        .onChange(of: year) {
            animateLine()
        }
        .onChange(of: bandwidth) {
            if mode == .daily { animateLine() }
        }
    }

    private var chartHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(selected.map { dayLabel($0.dateLabel) } ?? "No observation")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if selectedDay != nil {
                    Button("Done") { withAnimation { selectedDay = nil } }
                        .font(.caption.weight(.semibold))
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(selected?.observed.map(number) ?? "—")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.smooth(duration: 0.28), value: selected?.observed)
                    .foregroundStyle(observedColor)
                Text(unit).font(.headline).foregroundStyle(.secondary)
            }
            HStack(spacing: 5) {
                Text(mode == .cumulative ? "Cumulative rainfall" : "Gaussian σ \(bandwidth) days")
                Text("·")
                Text(referenceDescription)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }

    @ChartContentBuilder
    private var historicalMarks: some ChartContent {
        ForEach(analysis.points) { point in
            if let low = point.minimum, let high = point.maximum {
                AreaMark(x: .value("Day", point.day), yStart: .value("Minimum", low),
                         yEnd: .value("Maximum", high),
                         series: .value("Range", "Historical Min–Max"))
                    .foregroundStyle(RainStyle.rangeFull.opacity(0.11))
                    .interpolationMethod(.linear)
            }
        }
        ForEach(analysis.points) { point in
            if let low = point.low90, let high = point.high90 {
                AreaMark(x: .value("Day", point.day), yStart: .value("5%", low),
                         yEnd: .value("95%", high),
                         series: .value("Range", "Historical 90%"))
                    .foregroundStyle(RainStyle.range90.opacity(0.18))
                    .interpolationMethod(.linear)
            }
        }
        ForEach(analysis.points) { point in
            if let low = point.low50, let high = point.high50 {
                AreaMark(x: .value("Day", point.day), yStart: .value("25%", low),
                         yEnd: .value("75%", high),
                         series: .value("Range", "Historical 50%"))
                    .foregroundStyle(RainStyle.range50.opacity(0.28))
                    .interpolationMethod(.linear)
            }
        }
        ForEach(analysis.points) { point in
            if let median = point.median {
                LineMark(x: .value("Day", point.day), y: .value("Median", median), series: .value("Series", "Median"))
                    .foregroundStyle(RainStyle.median.opacity(0.85))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }

    @ChartContentBuilder
    private var observationMarks: some ChartContent {
        ForEach(analysis.points) { point in
            if let observed = point.solidObserved {
                LineMark(x: .value("Day", point.day), y: .value("Observation", observed),
                         series: .value("Series", "Observation"))
                    .foregroundStyle(observedColor.opacity(lineOpacity))
                    .lineStyle(StrokeStyle(lineWidth: 2.7, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(mode == .daily ? .catmullRom : .linear)
            }
            if let assisted = point.assistedObserved {
                LineMark(x: .value("Day", point.day), y: .value("Median-assisted", assisted),
                         series: .value("Series", "Median-assisted"))
                    .foregroundStyle(observedColor.opacity(0.62 * lineOpacity))
                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round, dash: [4, 5]))
                    .interpolationMethod(.catmullRom)
            }
            if let minimum = point.reportedMinimum {
                LineMark(x: .value("Day", point.day), y: .value("Lower bound", minimum),
                         series: .value("Series", "Lower bound"))
                    .foregroundStyle(observedColor.opacity(0.48))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            }
        }
    }

    @ChartContentBuilder
    private var forecastMarks: some ChartContent {
        ForEach(analysis.points) { point in
            if let forecast = point.forecast {
                AreaMark(x: .value("Day", point.day), yStart: .value("Forecast minimum", forecast.minimum),
                         yEnd: .value("Forecast maximum", forecast.maximum),
                         series: .value("Forecast range", "Forecast Min–Max"))
                    .foregroundStyle(RainStyle.forecast.opacity(0.13))
                    .interpolationMethod(.linear)
            }
        }
        ForEach(analysis.points) { point in
            if let forecast = point.forecast {
                AreaMark(x: .value("Day", point.day), yStart: .value("Forecast 5%", forecast.low90),
                         yEnd: .value("Forecast 95%", forecast.high90),
                         series: .value("Forecast range", "Forecast 90%"))
                    .foregroundStyle(RainStyle.forecast.opacity(0.20))
                    .interpolationMethod(.linear)
            }
        }
        ForEach(analysis.points) { point in
            if let forecast = point.forecast {
                AreaMark(x: .value("Day", point.day), yStart: .value("Forecast 25%", forecast.low50),
                         yEnd: .value("Forecast 75%", forecast.high50),
                         series: .value("Forecast range", "Forecast 50%"))
                    .foregroundStyle(RainStyle.forecast.opacity(0.32))
                    .interpolationMethod(.linear)
                LineMark(x: .value("Day", point.day), y: .value("Forecast median", forecast.median),
                         series: .value("Series", "Forecast median"))
                    .foregroundStyle(RainStyle.forecast)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [5, 4]))
                    .interpolationMethod(.linear)
            }
        }
    }

    @ChartContentBuilder
    private var selectionMarks: some ChartContent {
        if let selectedDay, let selected {
            RuleMark(x: .value("Selected day", selectedDay))
                .foregroundStyle(Color.secondary.opacity(0.28))
                .lineStyle(StrokeStyle(lineWidth: 1))
            if let value = selected.observed {
                PointMark(x: .value("Selected day", selectedDay), y: .value("Selected value", value))
                    .symbolSize(58)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                PointMark(x: .value("Selected day", selectedDay), y: .value("Selected value", value))
                    .symbolSize(25)
                    .foregroundStyle(observedColor)
            }
        }
    }

    private var chartLegend: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                LegendKey(color: observedColor, label: String(year), style: .line)
                LegendKey(color: RainStyle.median, label: "Median", style: .line)
                if analysis.assistedStartDay != nil {
                    LegendKey(color: observedColor.opacity(0.62), label: "Median-assisted", style: .dashed)
                }
            }
            HStack(spacing: 14) {
                LegendKey(color: RainStyle.range50.opacity(0.45), label: "50%", style: .area)
                LegendKey(color: RainStyle.range90.opacity(0.30), label: "90%", style: .area)
                LegendKey(color: RainStyle.rangeFull.opacity(0.20), label: "Min–Max", style: .area)
            }
            if showsForecast {
                HStack(spacing: 11) {
                    LegendKey(color: RainStyle.forecast, label: "Projection", style: .dashed)
                    LegendKey(color: RainStyle.forecast.opacity(0.60), label: "50%", style: .area)
                    LegendKey(color: RainStyle.forecast.opacity(0.42), label: "90%", style: .area)
                    LegendKey(color: RainStyle.forecast.opacity(0.28), label: "Min–Max", style: .area)
                }
            }
        }
        .font(.caption2)
    }

    private func forecastSummary(yearEnd: ForecastDistribution, current: Double) -> some View {
        VStack(spacing: 8) {
            Divider()
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Typical additional rainfall")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Historical projection · projected year-end \(number(yearEnd.median)) mm")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
                Text("+\(number(max(0, yearEnd.median - current))) mm")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(RainStyle.forecast)
            }
        }
    }

    private func animateLine() {
        lineOpacity = 0
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.42)) { lineOpacity = 1 }
        }
    }
}

private struct SectionTitle: View {
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon)
            .font(.title3.weight(.bold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
    }
}

private struct InsightRow: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String
    let detail: String

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(detail).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.28), value: value)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
    }
}

private struct NoticeCard: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.orange.opacity(0.13)))
    }
}

private enum LegendStyle { case line, dashed, area }

private struct LegendKey: View {
    let color: Color
    let label: String
    let style: LegendStyle
    var body: some View {
        HStack(spacing: 5) {
            Group {
                if style == .line {
                    Capsule().fill(color).frame(width: 14, height: 3)
                } else if style == .dashed {
                    HStack(spacing: 2) {
                        Capsule().fill(color).frame(width: 5, height: 3)
                        Capsule().fill(color).frame(width: 5, height: 3)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 14, height: 8)
                }
            }
            Text(label).foregroundStyle(.secondary)
        }
    }
}

private extension View {
    func cardSurface(cornerRadius: CGFloat) -> some View {
        background(RainStyle.surface, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.primary.opacity(0.045), lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.035), radius: 12, y: 4)
    }
}

private func number(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_GB")))
}

private func dayLabel(_ value: String) -> String {
    let parts = value.split(separator: "-")
    guard parts.count == 2, let month = Int(parts[0]), let day = Int(parts[1]), (1...12).contains(month) else { return value }
    let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    return "\(day) \(names[month - 1])"
}

private func shortDayLabel(_ value: String) -> String {
    let parts = value.split(separator: "-")
    guard parts.count == 2, let month = Int(parts[0]), let day = Int(parts[1]), (1...12).contains(month) else { return value }
    let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    return "\(day) \(names[month - 1])"
}

private func friendlyDate(_ value: String) -> String { shortDayLabel(String(value.suffix(5))) }

private func dateLabel(_ date: Date) -> String {
    date.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_GB")))
}
