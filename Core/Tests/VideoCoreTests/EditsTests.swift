import AVFoundation
import XCTest
import VideoCore
@testable import VideoEngine

/// 0.8: turned, time-lapse, still picture, the history by month, "Ask again" with a choice, the line for waiting second copies.
final class EditsTests: XCTestCase {
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Rules

    func testTurnsAndWords() {
        XCTAssertEqual([0, 1, 4, 5, -1, -4].map(Edits.turns), [0, 1, 0, 1, 3, 0])
        XCTAssertEqual(Edits.turnWord(1), "turned right"); XCTAssertEqual(Edits.turnWord(2), "upside down"); XCTAssertEqual(Edits.turnWord(3), "turned left"); XCTAssertEqual(Edits.turnWord(nil), "")
        XCTAssertEqual(Edits.words(turn: 1, fast: 4), "turned right · 4× time-lapse"); XCTAssertEqual(Edits.words(turn: 0, fast: 1), "")
        XCTAssertEqual(Edits.stillName("Boat: day 1", at: 65.9), "Boat  day 1 still 1-05"); XCTAssertEqual(Edits.stillName("Boat", at: 3725), "Boat still 1-02-05")
        XCTAssertEqual(Edits.coordinate("+39.0968-120.0324+1900/")?.lon, -120.0324); XCTAssertNil(Edits.coordinate("nowhere")); XCTAssertNil(Edits.coordinate(nil))
    }
    func testTimeLapseIsShorterSilentAndMadeEvenWhenNotSmaller() {
        let v = VideoFacts(width: 1920, height: 1080, fps: 30, seconds: 120, bytes: 400_000_000)
        let f = v.fast(4)
        XCTAssertEqual(f.seconds, 30); XCTAssertFalse(f.hasSound); XCTAssertEqual(f.bytes, 100_000_000)
        XCTAssertEqual(v.fast(1), v); XCTAssertEqual(v.fast(nil), v)
        // A quarter of the length weighs about a quarter (a little less: no sound).
        let whole = try! Rules.plan(v, .iphone).get().bytes, lapse = try! Rules.plan(f, .iphone, mustBeSmaller: false).get().bytes
        XCTAssertLessThan(lapse, whole / 4 + 1); XCTAssertGreaterThan(lapse, whole / 5)
        // Only speeds that leave two seconds are offered.
        XCTAssertEqual(Edits.speeds(for: 10), [2, 4]); XCTAssertEqual(Edits.speeds(for: 3), []); XCTAssertEqual(Edits.speeds(for: 600), [2, 4, 8])
        // A turned or faster video is made also when nothing is won; a time-lapse never lets the app tick its old video.
        var j = Job(run: UUID(), clips: [Clip(id: "a", place: .photos(id: "a"))], name: "A", tags: [], choice: .iphone, limitMB: 500, oldBytes: 9, planBytes: 1)
        XCTAssertFalse(j.isEdited); XCTAssertFalse(j.isPartOnly)
        j.turn = 1; XCTAssertTrue(j.isEdited); XCTAssertFalse(j.isPartOnly)
        j.turn = 4; XCTAssertFalse(j.isEdited)
        j.fast = 2; XCTAssertTrue(j.isEdited); XCTAssertTrue(j.isPartOnly)
        // A queue kept by 0.7 has neither: it is read as before.
        let old = try! JSONDecoder().decode(Job.self, from: JSONEncoder().encode(Job(run: UUID(), clips: [], name: "B", tags: [], choice: .memory, limitMB: 500, oldBytes: 9, planBytes: 1)))
        XCTAssertNil(old.turn); XCTAssertNil(old.fast)
    }
    func testHistoryByMonth() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
        func run(_ d: Date, _ videos: [(old: Int64, new: Int64, test: Bool)]) -> Past {
            Past(id: UUID(), day: d, videos: videos.enumerated().map { n, v in PastVideo(id: UUID(), name: "V\(n)", word: "iphone", oldBytes: v.old, newBytes: v.new, made: .photos(id: "n\(n)"), olds: [.photos(id: "\(d)-\(n)")], test: v.test ? true : nil) })
        }
        let list = [run(day(2026, 12, 29), [(2_000_000_000, 400_000_000, false), (900_000_000, 400_000_000, false)]), run(day(2026, 12, 1), [(60_000_000, 10_000_000, true)]),
                    run(day(2026, 11, 30), [(500_000_000, 100_000_000, false)])]
        let m = History.months(list, calendar: cal)
        XCTAssertEqual(m.count, 2); XCTAssertEqual(m[0].runs.count, 2); XCTAssertEqual(m[0].videos, 3)
        // The test minute counts as a new video, but nothing got lighter by it.
        XCTAssertEqual(m[0].saved, 2_100_000_000)
        XCTAssertEqual(History.heading(m[0], calendar: cal, locale: Locale(identifier: "en_GB")), "December 2026 · 3 new videos · 2.1 GB saved")
        XCTAssertEqual(History.heading(m[1], calendar: cal, locale: Locale(identifier: "en_GB")), "November 2026 · 1 new video · 400 MB saved")
        // A month of test minutes only says no weight.
        XCTAssertEqual(History.heading(History.months([list[1]], calendar: cal)[0], calendar: cal, locale: Locale(identifier: "en_GB")), "December 2026 · 1 new video")
        XCTAssertTrue(History.months([], calendar: cal).isEmpty)
    }
    func testAskAgainWithAChoiceAndWaitingCopies() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let now = cal.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 18))!
        XCTAssertEqual(After.day(.tomorrow, from: now, calendar: cal), cal.date(from: DateComponents(year: 2027, month: 2, day: 1, hour: 18))!)
        XCTAssertEqual(After.day(.week, from: now, calendar: cal), cal.date(from: DateComponents(year: 2027, month: 2, day: 7, hour: 18))!)
        // A month after 31 January is the last day of February.
        XCTAssertEqual(After.day(.month, from: now, calendar: cal), cal.date(from: DateComponents(year: 2027, month: 2, day: 28, hour: 18))!)
        XCTAssertEqual(After.Later.allCases.map(\.word), ["Tomorrow", "In a week", "In a month"])
        XCTAssertEqual(After.secondWaits(3, name: "Backup", disk: true), "Second copy: 3 waiting · connect “Backup”")
        XCTAssertEqual(After.secondWaits(1, name: "Copies", disk: false), "Second copy: 1 waiting · “Copies” is not there")
    }

    // MARK: Engine: a clip whose left half is white and whose right half is black

    func draw(_ name: String, w: Int = 640, h: Int = 360, seconds: Int = 4, fps: Int = 30, sound: Bool = false) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let wr = try AVAssetWriter(outputURL: url, fileType: .mov)
        func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem { let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; return m }
        wr.metadata = [item(.quickTimeMetadataCreationDate, "2025-07-14T15:32:00+0200"), item(.quickTimeMetadataLocationISO6709, "+39.0968-120.0324/")]
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000]])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        wr.add(i); XCTAssertTrue(wr.startWriting()); wr.startSession(atSourceTime: .zero)
        for n in 0..<(seconds * fps) {
            while !i.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, a.pixelBufferPool!, &b)
            CVPixelBufferLockBaseAddress(b!, [])
            let p = CVPixelBufferGetBaseAddress(b!)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(b!)
            // A little noise in every picture, so the video has weight; the halves stay clearly white and black.
            for y in 0..<h { for x in 0..<w { let v: UInt8 = x < w / 2 ? 255 - UInt8.random(in: 0...40) : UInt8.random(in: 0...40); let o = y * row + x * 4; p[o] = v; p[o + 1] = v; p[o + 2] = v; p[o + 3] = 255 } }
            CVPixelBufferUnlockBaseAddress(b!, [])
            a.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps)))
        }
        i.markAsFinished(); await wr.finishWriting(); XCTAssertEqual(wr.status, .completed)
        return url
    }
    func bytes(_ u: URL) -> Int64 { Int64(try! FileManager.default.attributesOfItem(atPath: u.path)[.size] as! Int) }
    /// How bright the picture is at a point (0…1 of its width and height, from the top left).
    func bright(_ i: CGImage, _ x: Double, _ y: Double) -> Int {
        var px = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        // The drawing space counts up the page.
        c.draw(i, in: CGRect(x: -x * Double(i.width), y: -(1 - y) * Double(i.height) + 1, width: Double(i.width), height: Double(i.height)))
        return Int(px[0])
    }
    func shown(_ u: URL, at t: Double = 1) async throws -> CGImage {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true
        return try await g.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
    }

    /// Turned right: the picture stands upright, and what was on the left is at the top.
    func testTurnedRight() async throws {
        let src = try await draw("a.mov"), out = dir.appendingPathComponent("t.mov")
        _ = try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: out, mustBeSmaller: false, turn: 1) { _ in }
        let was = try await shown(src), now = try await shown(out)
        XCTAssertGreaterThan(was.width, was.height); XCTAssertGreaterThan(now.height, now.width)
        XCTAssertGreaterThan(bright(was, 0.25, 0.5), 180); XCTAssertLessThan(bright(was, 0.75, 0.5), 80)
        XCTAssertGreaterThan(bright(now, 0.5, 0.25), 180); XCTAssertLessThan(bright(now, 0.5, 0.75), 80)
        // Turned left: the left side is at the bottom. Upside down: left and right change places.
        let left = dir.appendingPathComponent("l.mov"), over = dir.appendingPathComponent("o.mov")
        _ = try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: left, mustBeSmaller: false, turn: 3) { _ in }
        _ = try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: over, mustBeSmaller: false, turn: 2) { _ in }
        let l = try await shown(left), o = try await shown(over)
        XCTAssertGreaterThan(bright(l, 0.5, 0.75), 180); XCTAssertLessThan(bright(l, 0.5, 0.25), 80)
        XCTAssertGreaterThan(o.width, o.height); XCTAssertGreaterThan(bright(o, 0.75, 0.5), 180); XCTAssertLessThan(bright(o, 0.25, 0.5), 80)
        // Date and place stay.
        let k = await Compressor.kept(old: AVURLAsset(url: src), new: AVURLAsset(url: out), seconds: 4)
        XCTAssertFalse(k.lost)
    }
    /// Time-lapse 4×: a quarter of the length, no sound, the same pictures a second.
    func testTimeLapse() async throws {
        let src = try await draw("a.mov", seconds: 8), out = dir.appendingPathComponent("f.mov")
        _ = try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: out, mustBeSmaller: false, fast: 4) { _ in }
        let a = AVURLAsset(url: out), t = try await a.loadTracks(withMediaType: .video)[0]
        let (fps, length) = (try await t.load(.nominalFrameRate), try await a.load(.duration).seconds)
        XCTAssertEqual(length, 2, accuracy: 0.15); XCTAssertEqual(Double(fps), 30, accuracy: 2)
        let sounds = try await a.loadTracks(withMediaType: .audio)
        XCTAssertTrue(sounds.isEmpty)
        // A cut piece as a time-lapse: seconds 2 to 6, twice as fast, is 2 seconds long.
        let cut = dir.appendingPathComponent("c.mov")
        _ = try await Compressor.make([try await Piece(asset: AVURLAsset(url: src), from: 2, to: 6)], choice: .memory, limitMB: 500, oldBytes: bytes(src) / 2, out: cut, mustBeSmaller: false, fast: 2) { _ in }
        let long = try await AVURLAsset(url: cut).load(.duration).seconds
        XCTAssertEqual(long, 2, accuracy: 0.15)
    }
    /// A still picture: as big as the video shows it, turned with it, written as a photo with its day and place.
    func testStillPicture() async throws {
        let src = try await draw("a.mov"), a = AVURLAsset(url: src)
        let i = try await Compressor.still(a, at: 2), turned = try await Compressor.still(a, at: 2, turn: 1)
        XCTAssertEqual(i.width, 640); XCTAssertEqual(i.height, 360); XCTAssertEqual(turned.width, 360); XCTAssertEqual(turned.height, 640)
        XCTAssertGreaterThan(bright(turned, 0.5, 0.25), 180); XCTAssertLessThan(bright(turned, 0.5, 0.75), 80)
        let made = await Compressor.madeAt(a), place = await Compressor.coordinate(a)
        XCTAssertEqual(made?.timeIntervalSince1970 ?? 0, 1_752_499_920, accuracy: 1); XCTAssertEqual(place?.lat ?? 0, 39.0968, accuracy: 0.0001)
        let out = dir.appendingPathComponent("s.heic")
        try Compressor.write(still: i, to: out, date: made, place: place)
        let s = CGImageSourceCreateWithURL(out as CFURL, nil)!, p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as! [CFString: Any]
        XCTAssertEqual(p[kCGImagePropertyPixelWidth] as? Int, 640)
        XCTAssertEqual((p[kCGImagePropertyGPSDictionary] as? [CFString: Any])?[kCGImagePropertyGPSLongitudeRef] as? String, "W")
        XCTAssertNotNil((p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal])
    }

    /// 0.8: the History counts a time-lapse with its share of the old weight (the old video stays).
    func testHistoryCountsATimeLapseWithItsShare() {
        var j = Job(run: UUID(), clips: [Clip(id: "a", place: .file(bookmark: Data(), path: "/v/drive.mov"))], name: "Drive iPhone", tags: [], choice: .iphone, limitMB: 500, oldBytes: 4_000, planBytes: 60)
        j.state = .done; j.newBytes = 60; j.made = .file(bookmark: Data(), path: "/n/Drive iPhone.mov"); j.fast = 8
        let h = History.note([], j, day: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(h.first?.videos.first?.oldBytes, 500); XCTAssertEqual(h.first?.oldBytes, 500)
        j.fast = nil; XCTAssertEqual(History.note([], j, day: Date(timeIntervalSince1970: 1_800_000_000)).first?.oldBytes, 4_000)
    }

    /// 0.8: the app's line in the Finder comment of a new file.
    func testFinderComment() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let day = c.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!
        let line = Words.comment("iPhone", old: 412_000_000, new: 96_000_000, day: day, calendar: c, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(line, "AMS Video Compress: iPhone · \(Words.size(412_000_000)) → \(Words.size(96_000_000)) · 29 Dec 2026")
        // A joined or shared video without a known old weight says the new one only.
        XCTAssertEqual(Words.comment("Send", old: 0, new: 5_000_000, day: day, calendar: c, locale: Locale(identifier: "en_GB")), "AMS Video Compress: Send · \(Words.size(5_000_000)) · 29 Dec 2026")
    }
}
