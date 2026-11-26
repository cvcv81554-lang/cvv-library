import Foundation
import XCTest
@testable import CVVCore

/// Canned HTTP responses: the first rule whose substring is in the URL answers. Records every request.
final class MockTransport: HTTPTransport, @unchecked Sendable {
    struct Rule { let match: String; var status: Int; let body: Data; var times: Int? }
    var rules: [Rule] = []
    var requests: [URLRequest] = []
    let lock = NSLock()

    func on(_ match: String, status: Int = 200, json: String, times: Int? = nil) { rules.append(Rule(match: match, status: status, body: Data(json.utf8), times: times)) }
    func on(_ match: String, fixture: String) throws { rules.append(Rule(match: match, status: 200, body: try Fixtures.data(fixture), times: nil)) }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { respond(request) }

    private func respond(_ request: URLRequest) -> (Data, HTTPURLResponse) {
        lock.lock(); defer { lock.unlock() }
        requests.append(request)
        let url = request.url!.absoluteString
        guard let i = rules.firstIndex(where: { url.contains($0.match) && ($0.times ?? 1) > 0 }) else {
            return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!)
        }
        if let t = rules[i].times { rules[i].times = t - 1 }
        return (rules[i].body, HTTPURLResponse(url: request.url!, statusCode: rules[i].status, httpVersion: nil, headerFields: ["Retry-After": "0"])!)
    }
}

enum Fixtures {
    static func data(_ name: String) throws -> Data {
        let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
        return try Data(contentsOf: url)
    }
}

func tempDir() -> URL {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("cvv-test-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    return u
}

func date(_ s: String) -> Date { Day.parse(s)!.addingTimeInterval(12 * 3600) }

/// Small builders for synthetic library items.
func movie(_ title: String, year: Int = 2010, genres: [String] = [], keywords: [String] = [], director: String? = nil, runtime: Int = 120,
           rating: Double? = nil, status: TrackStatus? = nil, favorite: Bool = false, id: String? = nil, updated: Date = date("2024-01-01")) -> MediaItem {
    var m = Metadata(title: title)
    m.releaseDate = "\(year)-05-01"; m.genres = genres; m.keywords = keywords; m.runtime = runtime
    if let d = director { m.credits = [Credit(name: d, role: .director)] }
    var u = UserData(now: updated)
    u.rating = rating; u.status = status; u.favorite = favorite; u.ratingDate = rating == nil ? nil : updated
    return MediaItem(id: id ?? UUID().uuidString, kind: .movie, meta: m, user: u)
}

func game(_ title: String, year: Int = 2018, genres: [String] = [], themes: [String] = [], hours: Double? = nil, rating: Double? = nil,
          status: TrackStatus? = nil, id: String? = nil, updated: Date = date("2024-01-01")) -> MediaItem {
    var m = Metadata(title: title)
    m.releaseDate = "\(year)-03-01"; m.genres = genres; m.themes = themes; m.timeToBeatHours = hours
    var u = UserData(now: updated); u.rating = rating; u.status = status; u.ratingDate = rating == nil ? nil : updated
    return MediaItem(id: id ?? UUID().uuidString, kind: .game, meta: m, user: u)
}

func show(_ title: String, seasons: [[String?]], status: String = "Ended", genres: [String] = [], id: String = UUID().uuidString) -> MediaItem {
    var m = Metadata(title: title)
    m.genres = genres; m.airStatus = status; m.runtime = 45
    m.seasons = seasons.enumerated().map { si, eps in
        SeasonMeta(number: si + 1, episodes: eps.enumerated().map { ei, d in EpisodeMeta(season: si + 1, number: ei + 1, title: "E\(ei + 1)", airDate: d, runtime: 45) })
    }
    return MediaItem(id: id, kind: .tv, meta: m, user: UserData(now: date("2024-01-01")))
}
