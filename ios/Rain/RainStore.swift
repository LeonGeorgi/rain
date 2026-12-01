import Foundation
import Observation

actor PublishedRepository {
    // The Pages deployment is triggered by the same workflow that commits public/data.
    private let baseURL = URL(string: "https://rain.leongeorgi.de/data/")!
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let precise = ISO8601DateFormatter()
            precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = precise.date(from: value) { return date }
            let plain = ISO8601DateFormatter()
            guard let date = plain.date(from: value) else {
                throw DecodingError.dataCorruptedError(in: try decoder.singleValueContainer(), debugDescription: "Invalid timestamp")
            }
            return date
        }
        return decoder
    }()

    private var cacheDirectory: URL {
        URL.cachesDirectory.appending(path: "PublishedRainData", directoryHint: .isDirectory)
    }

    func cachedManifest() -> StationManifest? {
        guard let data = try? Data(contentsOf: cacheDirectory.appending(path: "stations.json")),
              let manifest = try? decoder.decode(StationManifest.self, from: data),
              manifest.schemaVersion == 1 else { return nil }
        return manifest
    }

    func manifest() async throws -> StationManifest {
        var request = URLRequest(url: baseURL.appending(path: "stations.json"))
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw DataError.badResponse }
        let manifest = try decoder.decode(StationManifest.self, from: data)
        guard manifest.schemaVersion == 1, !manifest.stations.isEmpty,
              Set(manifest.stations.map(\.id)).count == manifest.stations.count,
              manifest.stations.allSatisfy({ !$0.id.isEmpty && $0.id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }) else {
            throw DataError.invalidPublishedData
        }
        try? save(data, name: "stations.json")
        return manifest
    }

    func stationData(_ station: Station) async throws -> StationData {
        async let history = dataset(station.history, station: station, period: "history")
        async let current = dataset(station.current, station: station, period: "current")
        return try await StationData(history: history, current: current)
    }

    func cachedStationData(_ station: Station) -> StationData? {
        guard let history = cachedDataset(station.history, station: station, period: "history"),
              let current = cachedDataset(station.current, station: station, period: "current") else { return nil }
        return StationData(history: history, current: current)
    }

    private func dataset(_ reference: DatasetReference, station: Station, period: String) async throws -> Dataset {
        guard reference.path == "\(station.id)/\(period).json" else { throw DataError.invalidPublishedData }
        if let cached = cachedDataset(reference, station: station, period: period) { return cached }
        var components = URLComponents(url: baseURL.appending(path: reference.path), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "v", value: reference.revision)]
        var request = URLRequest(url: components.url!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw DataError.badResponse }
        let dataset = try decoder.decode(Dataset.self, from: data)
        try dataset.validate(station: station, reference: reference)
        try? save(data, name: "\(station.id)-\(period).json")
        return dataset
    }

    private func cachedDataset(_ reference: DatasetReference, station: Station, period: String) -> Dataset? {
        guard reference.path == "\(station.id)/\(period).json",
              let data = try? Data(contentsOf: cacheDirectory.appending(path: "\(station.id)-\(period).json")),
              let dataset = try? decoder.decode(Dataset.self, from: data),
              (try? dataset.validate(station: station, reference: reference)) != nil else { return nil }
        return dataset
    }

    private func save(_ data: Data, name: String) throws {
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        try data.write(to: cacheDirectory.appending(path: name), options: .atomic)
    }
}

@MainActor @Observable
final class RainStore {
    private let repository = PublishedRepository()
    private var selectionTask: Task<Void, Never>?

    var manifest: StationManifest?
    var selectedStationID = "47662"
    var stationData: StationData?
    var isLoading = false
    var notice: String?
    var showingCachedData = false

    var selectedStation: Station? { manifest?.stations.first { $0.id == selectedStationID } }

    func start() async {
        guard manifest == nil else { return }
        if let cached = await repository.cachedManifest() {
            manifest = cached
            await select(selectedStationID)
        }
        await refresh()
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            manifest = try await repository.manifest()
            notice = nil
            await select(selectedStationID)
        } catch {
            notice = manifest == nil ? error.localizedDescription : "Offline · showing saved data"
            showingCachedData = manifest != nil
        }
    }

    func select(_ id: String) async {
        selectionTask?.cancel()
        let previousID = selectedStationID
        selectedStationID = id
        guard let station = selectedStation else {
            stationData = nil
            notice = DataError.stationMissing.localizedDescription
            return
        }
        isLoading = true
        let cached = await repository.cachedStationData(station)
        stationData = cached ?? (previousID == id ? stationData : nil)
        showingCachedData = stationData != nil
        selectionTask = Task {
            do {
                let loaded = try await repository.stationData(station)
                guard !Task.isCancelled, selectedStationID == id else { return }
                stationData = loaded
                showingCachedData = false
                notice = nil
            } catch {
                guard !Task.isCancelled, selectedStationID == id else { return }
                notice = stationData == nil ? error.localizedDescription : "Offline · showing saved data"
            }
            if selectedStationID == id { isLoading = false }
        }
        await selectionTask?.value
    }
}
