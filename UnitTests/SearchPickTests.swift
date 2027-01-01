import XCTest
@testable import AMSVideoCompress
final class SearchPickTests: XCTestCase {
    func testSearchPickFindsAndOrders() {
        let n = { (t: String) in PickSearch.hits(t, in: sample).map(\.name) }
        XCTAssertEqual(n("alp"), ["Alpha", "Alpine tent", "New Alpha"])
        XCTAssertEqual(n("creme"), ["Crème"]); XCTAssertEqual(n("ore"), ["Øre"]); XCTAssertEqual(n("GARDEN"), ["Beta"])
        XCTAssertEqual(n("tent alp"), ["Alpine tent"]); XCTAssertEqual(n("  ").first, "None"); XCTAssertEqual(n("qqq"), [])
        XCTAssertNil(PickSearch.newName("alpha ", in: sample)); XCTAssertEqual(PickSearch.newName(" Gamma ", in: sample), "Gamma")
    }
    /// "All …" stands on top only while something is chosen; a chosen value that is gone stays in the list.
    func testOwnLists() {
        XCTAssertEqual(Picks.cameras([("GoPro", 1)], chosen: nil).map(\.name), ["GoPro"])
        XCTAssertEqual(Picks.cameras([("GoPro", 2)], chosen: "DJI").map(\.name), ["All cameras", "DJI", "GoPro"])
        XCTAssertEqual(Picks.albums([("a", "Boat", 3)], chosen: ("z", "Old")).map(\.name), ["All albums", "Old", "Boat"])
        let w = Picks.when(years: [(2026, 5)], trips: (0..<45).map { (Double($0), "Trip \($0)") }, year: nil, trip: (44, "Trip 44"))
        XCTAssertEqual(w.prefix(3).map(\.name), ["Any time", "2026", "Trip 44"])
        XCTAssertEqual(w.count, 43) // Any time, one year, 40 trips and the chosen older one
        XCTAssertEqual(Set(w.map(\.id)).count, w.count)
        XCTAssertEqual(Picks.tags(known: ["Boat"], on: ["Boat", "Gone"]).map(\.name), ["Boat", "Gone"])
    }
}
let names = ["Zürich note", "Alpha", "Beta", "Alpine tent", "Crème", "Øre", "New Alpha"] + (1...60).map { "Thing \($0)" }
let sample = [PickItem(id: -1, name: "None", pinned: true)] + names.enumerated().map { i, n in PickItem(id: i, name: n, detail: i == 2 ? "garden" : "", section: i < 7 ? "First" : "Many", symbol: "tag") }
