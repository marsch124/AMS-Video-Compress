import AVFoundation
import XCTest
import VideoCore
@testable import VideoEngine

/// The real path: a small noisy clip with date and place is drawn, compressed, cut and joined, and read back.
final class EngineTests: XCTestCase {
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func draw(_ name: String, w: Int = 1280, h: Int = 720, seconds: Int = 4, fps: Int = 30) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let wr = try AVAssetWriter(outputURL: url, fileType: .mov)
        func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem { let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; return m }
        wr.metadata = [item(.quickTimeMetadataCreationDate, "2025-07-14T15:32:00+0200"), item(.quickTimeMetadataLocationISO6709, "+39.0968-120.0324/")]
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 30_000_000]])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        wr.add(i); XCTAssertTrue(wr.startWriting()); wr.startSession(atSourceTime: .zero)
        for n in 0..<(seconds * fps) {
            while !i.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
            var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, a.pixelBufferPool!, &b)
            CVPixelBufferLockBaseAddress(b!, []); arc4random_buf(CVPixelBufferGetBaseAddress(b!)!, CVPixelBufferGetBytesPerRow(b!) * h); CVPixelBufferUnlockBaseAddress(b!, [])
            a.append(b!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps)))
        }
        i.markAsFinished(); await wr.finishWriting(); XCTAssertEqual(wr.status, .completed)
        return url
    }
    func bytes(_ u: URL) -> Int64 { Int64(try! FileManager.default.attributesOfItem(atPath: u.path)[.size] as! Int) }

    func testMakeKeepsDateAndPlaceAndIsSmaller() async throws {
        let src = try await draw("a.mov"), out = dir.appendingPathComponent("new.mov")
        let n = try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: out) { _ in }
        XCTAssertLessThan(n, bytes(src) / 2)
        let meta = try await AVURLAsset(url: out).load(.metadata)
        XCTAssertTrue(meta.contains { $0.identifier == .quickTimeMetadataLocationISO6709 })
        XCTAssertTrue(meta.contains { $0.identifier == .quickTimeMetadataCreationDate })
        // 0.3: the app's line is in the caption and in the keywords, once, also when the video is made smaller a second time.
        func text(_ m: [AVMetadataItem], _ id: AVMetadataIdentifier) async -> [String] { var l: [String] = []; for i in m where i.identifier == id { if let s = try? await i.load(.stringValue) { l.append(s) } }; return l }
        let c1 = await text(meta, .quickTimeMetadataDescription), k1 = await text(meta, .quickTimeMetadataKeywords)
        XCTAssertEqual(c1, [Words.madeBy]); XCTAssertEqual(k1, [Words.madeBy])
        let again = await Compressor.marked(meta)
        let c2 = await text(again, .quickTimeMetadataDescription), k2 = await text(again, .quickTimeMetadataKeywords)
        XCTAssertEqual(c2, [Words.madeBy]); XCTAssertEqual(k2, [Words.madeBy]); XCTAssertEqual(again.count, meta.count)
        if let keep = ProcessInfo.processInfo.environment["KEEP_NEW"] { try? FileManager.default.copyItem(at: out, to: URL(fileURLWithPath: keep)) }
    }
    /// 0.4: with "30 pictures a second" a video of 60 comes out with half its pictures and the same length.
    func testThirtyKeepsEverySecondPicture() async throws {
        let old = try await draw("fast.mov", seconds: 2, fps: 60), out = dir.appendingPathComponent("slow.mov")
        _ = try await Compressor.make([try await Piece(asset: AVURLAsset(url: old))], choice: .memory, limitMB: 500, oldBytes: bytes(old), out: out, thirty: true) { _ in }
        let a = AVURLAsset(url: out), t = try await a.loadTracks(withMediaType: .video)[0]
        let (fps, length) = (try await t.load(.nominalFrameRate), try await a.load(.duration).seconds)
        XCTAssertEqual(Double(fps), 30, accuracy: 1.5); XCTAssertEqual(length, 2, accuracy: 0.15)
    }
    func testCutAndJoin() async throws {
        let a = try await draw("a.mov"), b = try await draw("b.mov", w: 720, h: 1280), out = dir.appendingPathComponent("j.mov")
        let one = try await Piece(asset: AVURLAsset(url: a), from: 1, to: 3), two = Piece(asset: AVURLAsset(url: b))
        _ = try await Compressor.make([one, two], choice: .memory, limitMB: 500, oldBytes: bytes(a) + bytes(b), out: out) { _ in }
        let long = try await AVURLAsset(url: out).load(.duration).seconds
        XCTAssertEqual(long, 6, accuracy: 0.2)
    }
    func testStopLeavesNothingBehind() async throws {
        let a = try await draw("a.mov"), h = Handle(), out = dir.appendingPathComponent("s.mov"); h.stop()
        do { _ = try await Compressor.make([Piece(asset: AVURLAsset(url: a))], choice: .memory, limitMB: 500, oldBytes: bytes(a), out: out, handle: h) { _ in }; XCTFail() } catch { XCTAssertEqual(error as? EngineError, .stopped) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["a.mov"])
    }
    /// 0.6: what a new video kept is read from the two videos; a new one without the date says so; a starved picture is seen.
    func testKeptAndDetail() async throws {
        let src = try await draw("a.mov"), out = dir.appendingPathComponent("new.mov"), old = AVURLAsset(url: src)
        _ = try await Compressor.make([Piece(asset: old)], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: out) { _ in }
        let k = await Compressor.kept(old: old, new: AVURLAsset(url: out), seconds: 4)
        XCTAssertEqual(k.date, true); XCTAssertEqual(k.place, true); XCTAssertTrue(k.length); XCTAssertFalse(k.lost)
        // Against a video that is too short and has neither date nor place.
        let bare = dir.appendingPathComponent("bare.mov")
        let e = AVAssetExportSession(asset: old, presetName: AVAssetExportPresetLowQuality)!
        e.metadataItemFilter = .forSharing(); e.timeRange = CMTimeRange(start: .zero, duration: CMTime(value: 2, timescale: 1))
        try await e.export(to: bare, as: .mov)
        let lost = await Compressor.kept(old: old, new: AVURLAsset(url: bare), seconds: 4)
        XCTAssertEqual(lost.place, false); XCTAssertFalse(lost.length); XCTAssertTrue(lost.lost)
        // The same picture keeps all of its detail; pure noise squeezed to the smallest size loses nearly all of it.
        let same = await Compressor.detailKept(old: old, new: old, from: 0, seconds: 4), poor = await Compressor.detailKept(old: old, new: AVURLAsset(url: out), from: 0, seconds: 4)
        XCTAssertEqual(same ?? 0, 1, accuracy: 0.02); XCTAssertLessThan(poor ?? 1, Trust.worseBelow)
    }
    func testTheSamePlaceInTwoWritings() {
        XCTAssertTrue(Compressor.samePlace("+41.9028+012.4964/", "+41.9028+012.4964/")); XCTAssertTrue(Compressor.samePlace("+41.9028+012.4964/", "+41.90280+12.49640+030.000/"))
        XCTAssertFalse(Compressor.samePlace("+41.9028+012.4964/", "+41.9128+012.4964/")); XCTAssertFalse(Compressor.samePlace("+41.9028+012.4964/", nil))
    }
    /// What a clip of one's own keeps (an MP4 from another camera): KEPT_CLIP=a.mp4.
    func testKeptOfRealClip() async throws {
        guard let p = ProcessInfo.processInfo.environment["KEPT_CLIP"] else { throw XCTSkip("no clip") }
        let src = URL(fileURLWithPath: p), old = AVURLAsset(url: src), out = dir.appendingPathComponent("k.mov"), long = try await old.load(.duration).seconds
        _ = try await Compressor.make([Piece(asset: old)], choice: .memory, limitMB: 500, oldBytes: bytes(src), out: out, mustBeSmaller: false, progress: { _ in })
        let k = await Compressor.kept(old: old, new: AVURLAsset(url: out), seconds: long)
        let place = await Compressor.place(old), moment = await Compressor.moment(old)
        print("KEPT", Trust.line(k), "| old place", place ?? "none", "| old moment", moment.map { "\($0)" } ?? "none")
        XCTAssertFalse(k.lost)
    }
    /// Measuring the warning's limit on clips of one's own: DETAIL_CLIPS=a.mov:b.mov.
    func testDetailOfRealClips() async throws {
        guard let list = ProcessInfo.processInfo.environment["DETAIL_CLIPS"] else { throw XCTSkip("no clips") }
        for p in list.split(separator: ":") {
            let src = URL(fileURLWithPath: String(p)), old = AVURLAsset(url: src), long = try await old.load(.duration).seconds
            for (c, mb) in [(SizeChoice.best, 500.0), (.ipad, 500), (.iphone, 500), (.memory, 500), (.under, 3), (.under, 1), (.under, 0.5), (.under, 0.25)] {
                let out = dir.appendingPathComponent(UUID().uuidString + ".mov")
                guard let n = try? await Compressor.make([Piece(asset: old)], choice: c, limitMB: mb, oldBytes: bytes(src), out: out, mustBeSmaller: false, progress: { _ in }) else { print("DETAIL", src.lastPathComponent, c, mb, "not made"); continue }
                let d = await Compressor.detailKept(old: old, new: AVURLAsset(url: out), from: 0, seconds: long)
                print("DETAIL", src.lastPathComponent, c, mb, Words.size(n), d.map { String(format: "%.2f", $0) } ?? "nil")
            }
        }
    }
    func real(_ c: SizeChoice, _ mb: Double = 500) async throws {
        guard let p = ProcessInfo.processInfo.environment["REAL_CLIP"] else { throw XCTSkip("no real clip") }
        let src = URL(fileURLWithPath: p), t = Date(), out = dir.appendingPathComponent("r.mov")
        let n = try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: c, limitMB: mb, oldBytes: bytes(src), out: out) { _ in }
        print("REAL", c, mb, Words.size(n), "in", Date().timeIntervalSince(t))
        if c == .under { XCTAssertLessThanOrEqual(n, Int64(mb) * 1_000_000) }
    }
    func testRealUnder20() async throws { try await real(.under, 20) }
    func testRealUnder5() async throws { try await real(.under, 5) }
    func testRealMemory() async throws { try await real(.memory) }
}
