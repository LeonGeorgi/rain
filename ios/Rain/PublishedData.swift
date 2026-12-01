import Foundation

struct StationManifest: Decodable {
    let schemaVersion: Int
    let updatedAt: Date
    let stations: [Station]
}

struct Station: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let jp: String?
    let history: DatasetReference
    let current: DatasetReference

    var provider: Provider {
        if id.hasPrefix("dwd-") { return .dwd }
        if id.hasPrefix("ghcn-") { return .ghcn }
        if id.hasPrefix("knmi-") { return .knmi }
        return .jma
    }

    var displayName: String { jp.map { "\(name) · \($0)" } ?? name }

    static func == (lhs: Station, rhs: Station) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct DatasetReference: Decodable {
    let path: String
    let revision: String
    let from: String
    let to: String
}

enum Provider {
    case jma, dwd, ghcn, knmi

    var name: String {
        switch self {
        case .jma: "Japan Meteorological Agency"
        case .dwd: "Deutscher Wetterdienst"
        case .ghcn: "NOAA GHCN-Daily"
        case .knmi: "KNMI"
        }
    }

    func accepts(_ row: DayRow) -> Bool {
        guard row.rain != nil else { return false }
        switch self {
        case .jma: return row.quality == 8
        case .dwd: return [1, 2, 3, 5, 7, 8, 9, 10].contains(row.quality)
        case .ghcn, .knmi: return row.quality == 1 || row.quality == 2
        }
    }
}

struct DayRow: Decodable {
    let date: String
    let rain: Double?
    let quality: Int
    let flags: String?

    init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        date = try values.decode(String.self)
        rain = try values.decodeIfPresent(Double.self)
        quality = try values.decode(Int.self)
        // GHCN rows may contain a fourth element with the original flags.
        flags = !values.isAtEnd ? try values.decode(String.self) : nil
        guard values.isAtEnd else { throw DecodingError.dataCorruptedError(in: values, debugDescription: "Unexpected daily fields") }
    }
}

struct Dataset: Decodable {
    let schemaVersion: Int
    let stationId: String
    let revision: String
    let fetchedAt: Date
    let from: String
    let to: String
    let source: String
    let rows: [DayRow]

    func validate(station: Station, reference: DatasetReference) throws {
        guard schemaVersion == 1, stationId == station.id,
              revision == reference.revision, from == reference.from, to == reference.to,
              !rows.isEmpty, rows.first?.date == from, rows.last?.date == to,
              rows.allSatisfy({ $0.rain == nil || ($0.rain!.isFinite && $0.rain! >= 0) }),
              rows.allSatisfy({ (0...10).contains($0.quality) }) else {
            throw DataError.invalidPublishedData
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let first = Self.date(from), let last = Self.date(to),
              let expected = calendar.dateComponents([.day], from: first, to: last).day,
              rows.count == expected + 1 else { throw DataError.invalidPublishedData }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        for (index, row) in rows.enumerated() {
            guard let date = calendar.date(byAdding: .day, value: index, to: first),
                  row.date == formatter.string(from: date) else { throw DataError.invalidPublishedData }
            if station.provider == .ghcn {
                guard row.quality == Self.ghcnStatus(row) else { throw DataError.invalidPublishedData }
            }
        }
    }

    private static func ghcnStatus(_ row: DayRow) -> Int {
        guard let rain = row.rain, let flags = row.flags, flags.utf8.count == 3 else { return 0 }
        let bytes = Array(flags.utf8)
        guard [32, 66, 68, 80, 84].contains(bytes[0]), bytes[1] == 32,
              bytes[2] != 32, bytes[0] != 80 else { return 0 }
        if bytes[0] == 84 { return rain == 0 ? 2 : 0 }
        return 1
    }

    private static func date(_ string: String) -> Date? {
        ISO8601DateFormatter().date(from: string + "T00:00:00Z")
    }

}

struct StationData {
    let history: Dataset
    let current: Dataset
}

enum DataError: LocalizedError {
    case invalidPublishedData
    case stationMissing
    case badResponse

    var errorDescription: String? {
        switch self {
        case .invalidPublishedData: "The published data is invalid. Please try again later."
        case .stationMissing: "No data has been published for this station yet."
        case .badResponse: "The published data is currently unavailable."
        }
    }
}
