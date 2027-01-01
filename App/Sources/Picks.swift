import Foundation
import VideoCore

// 0.9.2: what the four long lists hold (SearchPick shows them): camera, album, year or trip, and the tags.

enum WhenChoice: Hashable { case any, year(Int), trip(Double) }

enum Picks {
    static func videos(_ n: Int) -> String { "\(n) \(n == 1 ? "video" : "videos")" }

    /// "All cameras" stands on top only while one is chosen; a chosen camera that is no longer listed stays.
    static func cameras(_ all: [(name: String, videos: Int)], chosen: String?) -> [PickItem<String?>] {
        var out: [PickItem<String?>] = chosen == nil ? [] : [PickItem(id: nil, name: "All cameras", pinned: true)]
        if let chosen, !all.contains(where: { $0.name == chosen }) { out.append(PickItem(id: chosen, name: chosen)) }
        return out + all.map { PickItem(id: $0.name, name: $0.name, detail: videos($0.videos)) }
    }

    static func albums(_ all: [(id: String, title: String, videos: Int)], chosen: (id: String, title: String)?) -> [PickItem<String?>] {
        var out: [PickItem<String?>] = chosen == nil ? [] : [PickItem(id: nil, name: "All albums", pinned: true)]
        if let chosen, !all.contains(where: { $0.id == chosen.id }) { out.append(PickItem(id: chosen.id, name: chosen.title)) }
        return out + all.map { PickItem(id: $0.id, name: $0.title, detail: videos($0.videos)) }
    }

    /// The years, then the trips (the newest 40), each under its heading.
    static func when(years: [(year: Int, videos: Int)], trips: [(id: Double, word: String)], year: Int?, trip: (id: Double, word: String)?) -> [PickItem<WhenChoice>] {
        var out: [PickItem<WhenChoice>] = year == nil && trip == nil ? [] : [PickItem(id: .any, name: "Any time", pinned: true)]
        var ys = years.map { PickItem(id: WhenChoice.year($0.year), name: String($0.year), detail: videos($0.videos), section: "Year") }
        if let year, !years.contains(where: { $0.year == year }) { ys.insert(PickItem(id: .year(year), name: String(year), section: "Year"), at: 0) }
        var ts = trips.prefix(40).map { PickItem(id: WhenChoice.trip($0.id), name: $0.word, section: "Trip") }
        if let trip, !ts.contains(where: { $0.id == .trip(trip.id) }) { ts.insert(PickItem(id: .trip(trip.id), name: trip.word, section: "Trip"), at: 0) }
        out += ys
        out += ts
        return out
    }

    /// The known tags; one that is on the video but no longer known stays in the list.
    static func tags(known: [String], on: [String]) -> [PickItem<String>] {
        (known + on.filter { !known.contains($0) }).map { PickItem(id: $0, name: $0, symbol: "tag") }
    }
}
