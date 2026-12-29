import Foundation
import VideoCore

/// `-many:<number>` with `-demo` (0.9, the big-library check): that many invented videos stand in the list, and how long the list's
/// own work takes is printed, one `MANY` line each. Nothing is read from a disk or from Photos, and nothing is kept.
extension AppModel {
    func many(_ n: Int) {
        guard AppModel.isDemo, n > 0 else { return }
        let clock = ContinuousClock()
        func timed(_ what: String, _ work: () -> Void) { let t = clock.measure(work); print("MANY \(what): \(Int((Double(t.components.attoseconds) / 1e15 + Double(t.components.seconds) * 1000).rounded())) ms") }
        // Invented, but shaped like a real library: twelve years, four cameras, some 4K, some long, some the same video twice, a few screen recordings.
        var seed: UInt64 = 20_261_229
        func next(_ below: Int) -> Int { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int((seed >> 33) % UInt64(below)) }
        let names = ["Harbour morning", "Birthday dinner", "Drone over the lake", "First snow", "Boat trip", "School play", "Market street", "Night train"]
        let cams = ["iPhone 17 Pro", "iPhone 13", "Action 5", "Air 3"]
        let start = Date(timeIntervalSince1970: 1_420_070_400)
        func one(_ i: Int) -> VideoItem {
            let twin = i % 40 == 7, k = twin ? i - 1 : i
            let fourK = k % 5 == 0, secs = Double(8 + (k * 37) % 900), bytes = Int64(secs * (fourK ? 5_600_000 : 1_900_000)) + Int64(k % 977)
            let facts = VideoFacts(width: fourK ? 3840 : 1920, height: fourK ? 2160 : 1080, fps: k % 3 == 0 ? 60 : 30, seconds: secs, bytes: bytes, codec: k % 4 == 0 ? "H.264" : "HEVC", wrap: "MOV")
            let date = start.addingTimeInterval(Double(k) * 18_500 + Double(k % 13) * 60), name = "\(names[k % names.count]) \(k)"
            let photo = i % 10 < 7
            let place: Place = photo ? .photos(id: "invented-\(i)") : .file(bookmark: Data(), path: "/Volumes/Invented/\(2015 + k % 12)/\(twin ? "Copies/" : "")\(name).mov")
            return VideoItem(id: place.key, place: place, title: name, date: date, facts: facts, special: k % 211 == 0 ? "Slow motion" : nil, coordinate: nil, fileName: photo ? "IMG_\(1000 + k).MOV" : name + ".mov", camera: cams[k % cams.count], screen: k % 97 == 0)
        }
        var items: [VideoItem] = []; items.reserveCapacity(n)
        _ = next(2); for i in 0..<n { items.append(one(i)) }
        let photos = items.filter(\.isPhoto), files = items.filter { !$0.isPhoto }
        timed("list of \(n) built") { photoItems = photos; fileItems = files }
        timed("arriving in 40 portions") { let was = photoItems; photoItems = []; let step = max(1, was.count / 40); var i = 0; while i < was.count { let part = was[i..<min(was.count, i + step)]; arrive { photoItems += part }; i += step }; photoItems = was }
        timed("one letter typed") { finding.text = "h" }
        timed("two words typed") { finding.text = "harbour 2021" }
        timed("search cleared") { finding.text = "" }
        timed("filter 4K on") { finding.fourK = true }
        timed("filter 4K off, sorted by most to gain") { var f = finding; f.fourK = false; f.sort = .gain; finding = f }
        timed("filter Twice") { finding.twice = true }
        timed("filter Twice off") { finding.twice = false }
        timed("what Tick all would tick, asked 10 times") { for _ in 0..<10 { _ = tickable.count } }
        timed("Tick all") { tickAll() }
        print("MANY ticked: \(selected.count) of \(shown.count) shown")
        timed("Untick all") { untickAll() }
        let go = Array(shown.prefix(200).map(\.place))
        timed("200 videos leave the list") { forget(go) }
        print("MANY listed at the end: \(shown.count)")
    }
}
