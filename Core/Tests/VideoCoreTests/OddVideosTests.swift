import AVFoundation
import VideoToolbox
import XCTest
import VideoCore
@testable import VideoEngine

/// 0.9, the odd videos bench (his pick 8 of 29 Dec 2026). Twelve kinds of video that are not a plain clip: HDR, upright,
/// slow motion, no sound, surround sound, very short, two hours, a screen recording, another camera's MP4, a file cut off
/// in the middle, something that is no video at all, and odd picture sizes.
/// Each is drawn here by the test itself (no files in the repository) and made smaller with the real engine. The rule for all:
/// the new video comes out WHOLE (it opens at five places, every picture can be shown, its length fits, date and place are
/// kept, it is not heavier), or the video is REFUSED in words a person understands. Never a crash, never a wait without end,
/// and nothing left behind in the folder.
final class OddVideosTests: XCTestCase {
    var dir: URL!
    /// What the test itself put into its folder: the clips it drew and the new videos that were made.
    var own: Set<String> = []
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("odd-" + UUID().uuidString); try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); own = [] }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    // MARK: Drawing a clip

    /// What is in the picture: a soft picture that moves, with fine grain all over (heavy as a camera films it, and it can be
    /// made much lighter), a screen (a flat page with one busy window), or a calm picture (nearly nothing, for the two hours).
    enum Picture { case grain, screen, calm }
    /// How the picture is packed: H.264 (most cameras), HEVC (newer iPhones) or Motion JPEG (old cameras).
    enum Packed { case h264, hevc, jpeg }
    /// How the clip says its day and place: as an iPhone does (the QuickTime lines), as other cameras do in an MP4, or not at all.
    enum Lines { case camera, other, none }
    struct Clip {
        var w = 640, h = 360
        /// When each picture is shown, and when the clip ends (the last picture stands until then).
        var times: [CMTime], end: CMTime
        var packed = Packed.h264, hdr = false, mp4 = false
        /// The turn mark a camera writes when it was held upright.
        var turn = CGAffineTransform.identity
        /// Sound channels: 0 = no sound, 2 = stereo, 6 = surround (5.1).
        var channels = 2
        var lines = Lines.camera
        /// The index at the front of the file (as in a video made for sending), or the file written in pieces as it goes.
        var front = false, pieces = false
        var picture = Picture.grain
        /// The part of the stored picture that is shown, when it is smaller than what is stored (odd numbers: 853 × 481 of 854 × 482).
        var clean: (w: Int, h: Int)? = nil
        var rate = 30_000_000
        /// A steady clip: so many pictures at so many a second.
        static func steady(_ pictures: Int, fps: Int32) -> Clip { Clip(times: (0..<pictures).map { CMTime(value: CMTimeValue($0), timescale: fps) }, end: CMTime(value: CMTimeValue(pictures), timescale: fps)) }
        var seconds: Double { end.seconds }
    }
    static let day = "2025-07-14T15:32:00+0200", spot = "+41.9028+012.4964/"
    struct Odd: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }

    func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem { let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; return m }
    func bytes(_ u: URL) -> Int64 { ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0 }

    /// Waits until the writer takes more; a writer that stopped is an error, not a wait without end.
    func ready(_ i: AVAssetWriterInput, _ wr: AVAssetWriter) async throws {
        var waited = 0
        while !i.isReadyForMoreMediaData {
            guard wr.status == .writing, waited < 20_000 else { throw Odd("The clip could not be drawn: \(wr.error.map { "\($0)" } ?? "the writer did not go on")") }
            try await Task.sleep(nanoseconds: 1_000_000); waited += 1
        }
    }
    func soundFormat(_ channels: Int) -> (CMAudioFormatDescription, Data) {
        var d = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                            mBytesPerPacket: UInt32(2 * channels), mFramesPerPacket: 1, mBytesPerFrame: UInt32(2 * channels), mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 16, mReserved: 0)
        var layout = AudioChannelLayout(); layout.mChannelLayoutTag = channels == 6 ? kAudioChannelLayoutTag_MPEG_5_1_D : channels == 2 ? kAudioChannelLayoutTag_Stereo : kAudioChannelLayoutTag_Mono
        var f: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &d, layoutSize: MemoryLayout<AudioChannelLayout>.size, layout: &layout, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f)
        return (f!, Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size))
    }
    /// A quiet tone, a different one in each channel, from sound frame `at` on.
    func tone(_ f: CMAudioFormatDescription, channels: Int, at: Int, count: Int) -> CMSampleBuffer {
        var data = [Int16](repeating: 0, count: count * channels)
        for n in 0..<count { for c in 0..<channels { data[n * channels + c] = Int16(3000 * sin(Double(at + n) * 2 * .pi * Double(220 * (c + 1)) / 48000)) } }
        var block: CMBlockBuffer?, out: CMSampleBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count * 2, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: data.count * 2, flags: 0, blockBufferOut: &block)
        CMBlockBufferReplaceDataBytes(with: data, blockBuffer: block!, offsetIntoDestination: 0, dataLength: data.count * 2)
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: f, sampleCount: count, presentationTimeStamp: CMTime(value: CMTimeValue(at), timescale: 48000), packetDescriptions: nil, sampleBufferOut: &out)
        return out!
    }
    /// Fine grain on a soft picture that moves down the page, in the rows `rows` and the bytes `from..<to` of each row.
    /// `bits`: 8 for a normal picture (one byte a value), 10 for HDR (two bytes a value, the ten bits at the top).
    func grain(_ base: UnsafeMutableRawPointer, row: Int, rows: Range<Int>, of h: Int, from: Int, to: Int, bits: Int, n: Int, level: Int = 64) {
        let start = from / 8 * 8, words = (to - start) / 8
        guard words > 0 else { return }
        for y in rows {
            let p = (base + y * row + start).assumingMemoryBound(to: UInt64.self), soft = level + (y * 96 / max(h, 1) + n * 2) % 96
            arc4random_buf(p, words * 8)
            if bits == 8 { let k = UInt64(soft) &* 0x0101_0101_0101_0101; for x in 0..<words { p[x] = (p[x] & 0x1F1F_1F1F_1F1F_1F1F) &+ k } }
            else { let k = UInt64(soft * 4 << 6) &* 0x0001_0001_0001_0001; for x in 0..<words { p[x] = (p[x] & 0x1FC0_1FC0_1FC0_1FC0) &+ k } }
        }
    }
    func paint(_ b: CVPixelBuffer, _ p: Picture, _ n: Int) {
        CVPixelBufferLockBaseAddress(b, []); defer { CVPixelBufferUnlockBaseAddress(b, []) }
        if CVPixelBufferIsPlanar(b) {
            // HDR: the light in the first plane, the colour (a calm one) in the second.
            for i in 0..<CVPixelBufferGetPlaneCount(b) {
                let h = CVPixelBufferGetHeightOfPlane(b, i), row = CVPixelBufferGetBytesPerRowOfPlane(b, i)
                grain(CVPixelBufferGetBaseAddressOfPlane(b, i)!, row: row, rows: 0..<h, of: h, from: 0, to: row, bits: 10, n: i == 0 ? n : 0, level: i == 0 ? 64 : 100)
            }
            return
        }
        let base = CVPixelBufferGetBaseAddress(b)!, row = CVPixelBufferGetBytesPerRow(b), w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
        switch p {
        case .grain: grain(base, row: row, rows: 0..<h, of: h, from: 0, to: row, bits: 8, n: n)
        case .screen: memset(base, 0xE6, row * h); grain(base, row: row, rows: (h / 4)..<(h * 3 / 4), of: h, from: w, to: w * 3, bits: 8, n: n)
        case .calm: memset(base, Int32(60 + n % 120), row * h); for y in 0..<min(16, h) { arc4random_buf(base + y * row + ((n * 4) % max(1, w - 16)) * 4, 64) }
        }
    }

    final class Step: @unchecked Sendable { var n = 0, over = false }
    /// Gives a line of the writer its next piece whenever it asks for one, as the engine does it: sound and picture never wait
    /// for each other. `next` gives false when there is no more.
    func feed(_ i: AVAssetWriterInput, _ group: DispatchGroup, next: @escaping (Int) -> Bool) {
        group.enter()
        let s = Step()
        i.requestMediaDataWhenReady(on: DispatchQueue(label: "odd.draw")) {
            guard !s.over else { return }
            while i.isReadyForMoreMediaData { guard next(s.n) else { s.over = true; i.markAsFinished(); group.leave(); return }; s.n += 1 }
        }
    }
    /// Draws a clip with AVFoundation. A kind this Mac cannot draw is skipped with a plain reason, never failed.
    func draw(_ name: String, _ c: Clip) async throws -> URL {
        let url = dir.appendingPathComponent(name)
        let wr = try AVAssetWriter(outputURL: url, fileType: c.mp4 ? .mp4 : .mov)
        switch c.lines {
        case .camera: wr.metadata = [item(.quickTimeMetadataCreationDate, Self.day), item(.quickTimeMetadataLocationISO6709, Self.spot)]
        // Other cameras and phones: the place as "©xyz" in the user data, the day only in the file's own header.
        case .other: wr.metadata = [item(.quickTimeUserDataLocationISO6709, Self.spot)]
        case .none: break
        }
        wr.shouldOptimizeForNetworkUse = c.front
        if c.pieces { wr.movieFragmentInterval = CMTime(value: 1, timescale: 2) }
        var press: [String: Any] = c.packed == .jpeg ? [AVVideoQualityKey: 0.9] : [AVVideoAverageBitRateKey: c.rate]
        var set: [String: Any] = [AVVideoCodecKey: c.hdr || c.packed == .hevc ? AVVideoCodecType.hevc : c.packed == .jpeg ? AVVideoCodecType.jpeg : AVVideoCodecType.h264, AVVideoWidthKey: c.w, AVVideoHeightKey: c.h]
        if c.hdr {
            press[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
            set[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020]
        }
        if let k = c.clean { set[AVVideoCleanApertureKey] = [AVVideoCleanApertureWidthKey: k.w, AVVideoCleanApertureHeightKey: k.h, AVVideoCleanApertureHorizontalOffsetKey: 0, AVVideoCleanApertureVerticalOffsetKey: 0] }
        set[AVVideoCompressionPropertiesKey] = press
        guard wr.canApply(outputSettings: set, forMediaType: .video) else { throw XCTSkip("This Mac cannot draw this kind of clip: \(name)") }
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: set); v.expectsMediaDataInRealTime = false; v.transform = c.turn
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: c.hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: c.w, kCVPixelBufferHeightKey as String: c.h])
        wr.add(v)
        var s: AVAssetWriterInput?, f: CMAudioFormatDescription?
        if c.channels > 0 {
            let (format, layout) = soundFormat(c.channels); f = format
            let sound: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: c.channels, AVEncoderBitRateKey: c.channels == 6 ? 384_000 : 128_000, AVChannelLayoutKey: layout]
            guard wr.canApply(outputSettings: sound, forMediaType: .audio) else { throw XCTSkip("This Mac cannot draw sound with \(c.channels) channels: \(name)") }
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: sound, sourceFormatHint: format); i.expectsMediaDataInRealTime = false; wr.add(i); s = i
        }
        guard wr.startWriting() else { throw XCTSkip("This Mac cannot draw this kind of clip: \(name) (\(wr.error?.localizedDescription ?? "no reason given"))") }
        wr.startSession(atSourceTime: .zero)
        let group = DispatchGroup()
        feed(v, group) { n in
            guard n < c.times.count, let pool = a.pixelBufferPool else { return false }
            var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b)
            guard let b else { return false }
            self.paint(b, c.picture, n)
            return a.append(b, withPresentationTime: c.times[n])
        }
        if let s, let f {
            let all = Int(c.end.seconds * 48000), channels = c.channels
            feed(s, group) { n in n * 4800 < all && s.append(self.tone(f, channels: channels, at: n * 4800, count: min(4800, all - n * 4800))) }
        }
        do { try await within(120) { await withCheckedContinuation { k in group.notify(queue: .global()) { k.resume() } } } }
        catch { wr.cancelWriting(); throw Odd("The clip \(name) could not be drawn in two minutes: \(wr.error.map { "\($0)" } ?? "the writer did not go on")") }
        wr.endSession(atSourceTime: c.end); await wr.finishWriting()
        guard wr.status == .completed else { throw XCTSkip("This Mac cannot draw this kind of clip: \(name) (\(wr.error?.localizedDescription ?? "not finished"))") }
        // Every picture and all the sound went in (a writer that gave up early would leave a shorter clip).
        let made = AVURLAsset(url: url), long = try await made.load(.duration).seconds
        guard abs(long - c.seconds) < 0.05 else { throw Odd("The clip \(name) was drawn \(long) s long, not \(c.seconds) s.") }
        own.insert(name)
        return url
    }
    /// A file with sound only (a voice memo), named like a video.
    func drawSound(_ name: String, seconds: Int = 2) async throws -> URL {
        let url = dir.appendingPathComponent(name), wr = try AVAssetWriter(outputURL: url, fileType: .mov), (f, layout) = soundFormat(2)
        let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000, AVChannelLayoutKey: layout], sourceFormatHint: f)
        i.expectsMediaDataInRealTime = false; wr.add(i)
        guard wr.startWriting() else { throw XCTSkip("This Mac cannot draw a sound file.") }
        wr.startSession(atSourceTime: .zero)
        for n in 0..<(seconds * 10) { try await ready(i, wr); i.append(tone(f, channels: 2, at: n * 4800, count: 4800)) }
        i.markAsFinished(); await wr.finishWriting(); XCTAssertEqual(wr.status, .completed)
        own.insert(name)
        return url
    }
    /// The first part of a file, as when a copy broke off: `share` of its bytes.
    func cut(_ src: URL, to name: String, share: Double) throws -> URL {
        let all = try Data(contentsOf: src), url = dir.appendingPathComponent(name)
        try all.prefix(Int(Double(all.count) * share)).write(to: url); own.insert(name)
        return url
    }

    // MARK: Making, with a time limit

    struct Late: Error {}
    final class Once<T>: @unchecked Sendable {
        private let lock = NSLock(); private var c: CheckedContinuation<T, Error>?
        init(_ c: CheckedContinuation<T, Error>) { self.c = c }
        func end(_ r: Result<T, Error>) { lock.lock(); let x = c; c = nil; lock.unlock(); x?.resume(with: r) }
    }
    /// The work, or `Late` when it has not ended after `limit` seconds: a hang fails the test, it does not hold it.
    func within<T>(_ limit: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, Error>) in
            let once = Once(c)
            Task.detached { do { once.end(.success(try await work())) } catch { once.end(.failure(error)) } }
            Task.detached { try? await Task.sleep(nanoseconds: UInt64(limit * 1_000_000_000)); once.end(.failure(Late())) }
        }
    }
    enum Outcome { case made(URL, Int64), refused(EngineError) }
    /// One making with the real engine. A hang, or an error that is not one of the engine's own (a raw system error), fails the test.
    /// After every making, made or refused, the folder is looked at: nothing but the test's own clips and new videos.
    func make(_ src: URL, _ choice: SizeChoice, mb: Double = 500, smaller: Bool = true, thirty: Bool = false, limit: Double = 90, handle: Handle = Handle(),
              progress: @escaping @Sendable (Double) -> Void = { _ in }, file: StaticString = #filePath, line: UInt = #line) async -> Outcome? {
        let out = dir.appendingPathComponent("new-\(own.count)-\(choice.rawValue).mov"), old = bytes(src), began = Date(), name = "\(src.lastPathComponent) as \(choice.rawValue)"
        defer { left(file: file, line: line) }
        do {
            let n = try await within(limit) { try await Compressor.make([Piece(asset: AVURLAsset(url: src))], choice: choice, limitMB: mb, oldBytes: old, out: out, handle: handle, mustBeSmaller: smaller, thirty: thirty, progress: progress) }
            own.insert(out.lastPathComponent)
            print("ODD", name, "→ made,", old, "→", n, "bytes in", String(format: "%.1f s", Date().timeIntervalSince(began)))
            return .made(out, n)
        } catch let e as EngineError {
            said(e, file: file, line: line)
            print("ODD", name, "→ refused: \"\(e.words)\" in", String(format: "%.1f s", Date().timeIntervalSince(began)))
            return .refused(e)
        } catch is Late {
            handle.stop(); XCTFail("Making \(name) did not end within \(Int(limit)) s: the engine hangs.", file: file, line: line); return nil
        } catch {
            XCTFail("Making \(name) gave a raw system error, not a refusal in plain words: \(error)", file: file, line: line); return nil
        }
    }
    /// Nothing left behind: the folder holds only what the test drew and the new videos that were made.
    func left(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []), own, "Something was left behind in the folder.", file: file, line: line)
    }
    /// The words of a refusal: there are some, a person understands them, and no computer term or system error is in them.
    static let computerWords = ["error", "domain", "code", "decod", "encod", "nserror", "avfoundation", "osstatus", "operation", "buffer", "track", "sample", "asset", "metadata", "nil", "null",
                                "exception", "file system", "sandbox", "cache", "json", "crash", "url", "http", "0x", "permission", "format", "invalid", "failed", "unknown", "parse", "media", "atom", "container"]
    func said(_ e: EngineError, file: StaticString = #filePath, line: UInt = #line) {
        let w = e.words, low = w.lowercased()
        XCTAssertFalse(w.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "A refusal without words: \(e)", file: file, line: line)
        XCTAssertLessThan(w.count, 90, "Too many words: \(w)", file: file, line: line)
        XCTAssertTrue(w.first?.isUppercase == true, "Not a sentence: \(w)", file: file, line: line)
        XCTAssertNil(w.rangeOfCharacter(from: .decimalDigits), "A number in the words (a system error?): \(w)", file: file, line: line)
        for bad in Self.computerWords { XCTAssertFalse(low.contains(bad), "A computer word (\"\(bad)\") in: \(w)", file: file, line: line) }
    }

    // MARK: Is the new video whole?

    /// How many pictures a video holds; with `shown`, how many of them can really be drawn, one after the other.
    func pictures(_ u: URL, shown: Bool = false) async throws -> Int {
        let a = AVURLAsset(url: u), t = try await a.loadTracks(withMediaType: .video)[0], r = try AVAssetReader(asset: a)
        let o = AVAssetReaderTrackOutput(track: t, outputSettings: shown ? [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] : nil)
        o.alwaysCopiesSampleData = false; r.add(o); XCTAssertTrue(r.startReading())
        var n = 0
        while let b = o.copyNextSampleBuffer() { n += CMSampleBufferGetNumSamples(b) }
        XCTAssertEqual(r.status, .completed, "\(u.lastPathComponent) could not be read to its end: \(String(describing: r.error))")
        return n
    }
    /// The new video is whole: it opens (the engine's own five places), every picture of the old one is in it and can be drawn,
    /// its length fits, the sound is there (as stereo) and as long as the picture, day and place are kept where the old one
    /// had them, the picture kept its shape, and it is lighter. Gives the new video back for what a test wants to see beyond that.
    /// `every`: with "30 pictures a second" only one picture of so many is kept.
    @discardableResult
    func whole(_ src: URL, _ c: Clip, _ o: Outcome?, _ choice: SizeChoice, every: Int = 1, smaller: Bool = true, file: StaticString = #filePath, line: UInt = #line) async throws -> AVURLAsset {
        guard case .made(let out, let n) = o else {
            if case .refused(let e) = o { XCTFail("\(src.lastPathComponent) as \(choice.rawValue) should come out whole, but was refused: \(e.words)", file: file, line: line) }
            throw Odd("not made")
        }
        let old = AVURLAsset(url: src), new = AVURLAsset(url: out), name = "\(src.lastPathComponent) as \(choice.rawValue)"
        let long = try await new.load(.duration).seconds
        XCTAssertEqual(long, c.seconds, accuracy: 0.15, "\(name): the length does not fit", file: file, line: line)
        let opens = await Compressor.opens(new, seconds: c.seconds, sound: c.channels > 0)
        XCTAssertTrue(opens, "\(name): the new video does not open", file: file, line: line)
        // Weight: what the engine says is what lies there, and it is lighter than the old one.
        XCTAssertEqual(n, bytes(out), file: file, line: line)
        if smaller { XCTAssertLessThanOrEqual(Double(n), Double(bytes(src)) * 0.95, "\(name): not lighter", file: file, line: line) }
        // Every picture is there, and every one can be drawn.
        let was = try await pictures(src), now = try await pictures(out), drawn = try await pictures(out, shown: true)
        XCTAssertEqual(was, c.times.count, file: file, line: line)
        XCTAssertEqual(now, (was + every - 1) / every, "\(name): pictures are missing", file: file, line: line); XCTAssertEqual(drawn, now, "\(name): not every picture can be drawn", file: file, line: line)
        // The picture: even numbers, no bigger than the size allows, the same shape as before.
        let t = try await new.loadTracks(withMediaType: .video)[0], t0 = try await old.loadTracks(withMediaType: .video)[0]
        let (size, turn) = try await t.load(.naturalSize, .preferredTransform), (size0, turn0) = try await t0.load(.naturalSize, .preferredTransform)
        XCTAssertEqual(Int(size.width) % 2, 0, file: file, line: line); XCTAssertEqual(Int(size.height) % 2, 0, file: file, line: line)
        let most: CGFloat = choice == .memory ? 720 : choice == .send ? 540 : choice == .iphone ? 1080 : 2160
        XCTAssertLessThanOrEqual(min(size.width, size.height), most, "\(name): the picture is bigger than the size allows", file: file, line: line)
        XCTAssertLessThanOrEqual(size.width, size0.width + 1, "\(name): the picture grew", file: file, line: line)
        // The last picture stands until the end, as in the old one (a screen recording ends with a still stretch).
        let pictureEnd = try await t.load(.timeRange).end.seconds
        XCTAssertEqual(pictureEnd, c.seconds, accuracy: 0.15, "\(name): the picture ends before the video does", file: file, line: line)
        XCTAssertEqual(size.width / size.height, size0.width / size0.height, accuracy: 0.02, "\(name): the picture changed its shape", file: file, line: line)
        XCTAssertEqual([turn.a, turn.b, turn.c, turn.d], [turn0.a, turn0.b, turn0.c, turn0.d], "\(name): the picture is turned another way", file: file, line: line)
        // Sound: one stereo line, as long as the picture (0.15 s of air).
        let sounds = try await new.loadTracks(withMediaType: .audio)
        XCTAssertEqual(sounds.count, c.channels > 0 ? 1 : 0, "\(name): sound", file: file, line: line)
        if let s = sounds.first {
            let r = try await s.load(.timeRange), d = try await s.load(.formatDescriptions).first
            XCTAssertEqual(r.end.seconds, c.seconds, accuracy: 0.15, "\(name): the sound is not as long as the picture", file: file, line: line)
            XCTAssertEqual(d.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame }, 2, file: file, line: line)
        }
        // Day and place, read from the two videos as the app does after every making.
        let k = await Compressor.kept(old: old, new: new, seconds: c.seconds)
        // (A clip without a day of its own still has the day its file was written: that one is kept too.)
        XCTAssertEqual(k.date, true, "\(name): the day", file: file, line: line); XCTAssertEqual(k.place, c.lines == .none ? nil : true, "\(name): the place", file: file, line: line)
        XCTAssertTrue(k.length, file: file, line: line); XCTAssertFalse(k.lost, file: file, line: line)
        // The new one is marked as made by the app.
        let ours = await Compressor.isOurs(new); XCTAssertTrue(ours, file: file, line: line)
        return new
    }
    /// How many bits a point of the picture has, and how its light is written (HDR: 10 bits and "HLG").
    func light(_ a: AVAsset) async throws -> (bits: Int, transfer: String?, primaries: String?) {
        let t = try await a.loadTracks(withMediaType: .video)[0]
        guard let d = try await t.load(.formatDescriptions).first else { throw Odd("no picture") }
        var bits = 8
        if let atoms = CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any], let h = atoms["hvcC"] as? Data, h.count > 18 { bits = Int(h[h.startIndex + 17] & 7) + 8 }
        return (bits, CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String, CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries) as? String)
    }
    /// The size a video is shown at, and where its turned picture begins (the corner, for every player).
    func shown(_ a: AVAsset) async throws -> CGRect {
        let t = try await a.loadTracks(withMediaType: .video)[0], (size, turn) = try await t.load(.naturalSize, .preferredTransform)
        return CGRect(origin: .zero, size: size).applying(turn)
    }

    // MARK: 1 HDR

    /// HDR as an iPhone films it (10 bits, HLG, the wide colours of BT.2020): the new video is still HDR.
    func testHDRStaysHDR() async throws {
        var c = Clip.steady(45, fps: 30); c.w = 1280; c.h = 720; c.hdr = true
        let src = try await draw("hdr.mov", c)
        let was = try await light(AVURLAsset(url: src))
        guard was.bits == 10, was.transfer == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String) else { throw XCTSkip("This Mac did not draw the clip as HDR (\(was)).") }
        for choice in [SizeChoice.iphone, .memory] {
            let new = try await whole(src, c, await make(src, choice), choice), now = try await light(new)
            XCTAssertEqual(now.bits, 10, "\(choice): no longer 10 bits"); XCTAssertEqual(now.transfer, was.transfer, "\(choice): the light is written another way"); XCTAssertEqual(now.primaries, was.primaries)
            let hdr = await Compressor.isHDR(Piece(asset: new)); XCTAssertTrue(hdr)
        }
    }

    // MARK: 2 Upright

    /// An upright video as an iPhone writes it: a picture lying on its side with a mark "turn me by a quarter".
    /// The new one has the same mark, is shown upright, and its turned picture begins at the corner, also when it was made smaller.
    func testUprightStaysUpright() async throws {
        var c = Clip.steady(60, fps: 30); c.w = 1280; c.h = 720; c.turn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 720, ty: 0)
        let src = try await draw("upright.mov", c)
        // The rule itself, for an upright 4K video made into Full HD: the push back into view shrinks with the picture.
        XCTAssertEqual(Compressor.fitted(CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 2160, ty: 0), from: CGSize(width: 3840, height: 2160), to: CGSize(width: 1920, height: 1080)), CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0))
        XCTAssertEqual(Compressor.fitted(.identity, from: CGSize(width: 853, height: 481), to: CGSize(width: 854, height: 482)), .identity)
        for (choice, side) in [(SizeChoice.iphone, 720.0), (.memory, 720), (.send, 540)] {
            let new = try await whole(src, c, await make(src, choice), choice), box = try await shown(new)
            XCTAssertEqual(box.width, side, accuracy: 1, "\(choice)"); XCTAssertEqual(box.height, side * 16 / 9, accuracy: 1, "\(choice)")
            XCTAssertEqual(box.minX, 0, accuracy: 0.5, "\(choice): the turned picture does not begin at the corner"); XCTAssertEqual(box.minY, 0, accuracy: 0.5, "\(choice)")
            // And it is really drawn upright.
            let g = AVAssetImageGenerator(asset: new); g.appliesPreferredTrackTransform = true
            let i = try await g.image(at: CMTime(value: 1, timescale: 1)).image
            XCTAssertEqual(Double(i.width), side, accuracy: 1); XCTAssertEqual(Double(i.height), side * 16 / 9, accuracy: 1)
        }
    }

    // MARK: 3 Slow motion

    /// Slow motion as an iPhone films it, 240 pictures a second: every picture is kept. With "30 pictures a second" one of eight is kept, at the same length.
    func testSlowMotion() async throws {
        var c = Clip.steady(240, fps: 240); c.packed = .hevc
        let src = try await draw("slow.mov", c)
        for choice in [SizeChoice.iphone, .memory] {
            let new = try await whole(src, c, await make(src, choice), choice)
            let fps = try await new.loadTracks(withMediaType: .video)[0].load(.nominalFrameRate)
            XCTAssertEqual(Double(fps), 240, accuracy: 3)
        }
        let thirty = try await whole(src, c, await make(src, .iphone, thirty: true), .iphone, every: 8)
        let fps = try await thirty.loadTracks(withMediaType: .video)[0].load(.nominalFrameRate)
        XCTAssertEqual(Double(fps), 30, accuracy: 1.5)
    }

    // MARK: 4 No sound, 5 Surround sound

    func testNoSound() async throws {
        var c = Clip.steady(60, fps: 30); c.channels = 0
        let src = try await draw("silent.mov", c)
        for choice in [SizeChoice.iphone, .memory] { try await whole(src, c, await make(src, choice), choice) }
    }
    /// Surround sound (5.1, six channels). The engine does not keep the six: it mixes them into two (stereo), which every
    /// phone and computer plays. The new video is whole, with its sound as long as before.
    func testSurroundSoundBecomesStereo() async throws {
        var c = Clip.steady(60, fps: 30); c.channels = 6
        let src = try await draw("surround.mov", c)
        let was = try await AVURLAsset(url: src).loadTracks(withMediaType: .audio)[0].load(.formatDescriptions).first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame }
        guard was == 6 else { throw XCTSkip("This Mac did not draw six sound channels (\(String(describing: was))).") }
        for choice in [SizeChoice.iphone, .memory] { try await whole(src, c, await make(src, choice), choice) }
    }

    // MARK: 6 Very short

    /// Two seconds, half a second, and a single picture.
    func testVeryShort() async throws {
        for (name, pictures) in [("two-seconds.mov", 60), ("half-a-second.mov", 15), ("one-picture.mov", 1)] {
            let c = Clip.steady(pictures, fps: 30), src = try await draw(name, c)
            for choice in [SizeChoice.iphone, .memory] { try await whole(src, c, await make(src, choice), choice) }
        }
    }

    // MARK: 7 Two hours

    /// Two hours (a tiny calm picture every two seconds, no sound, so the test stays quick): the sums with a long length hold.
    /// So small a file is "already small enough" for every size; made as an edited video is (which is made even when nothing
    /// is won), it comes out whole: 3600 pictures, two hours to the second, open at all five places.
    func testTwoHours() async throws {
        var c = Clip(times: (0..<3600).map { CMTime(value: CMTimeValue($0) * 2, timescale: 1) }, end: CMTime(value: 7200, timescale: 1)); c.w = 160; c.h = 90; c.channels = 0; c.picture = .calm; c.rate = 200_000
        let src = try await draw("two-hours.mov", c)
        for (a, b) in zip(Compressor.lookAt(7200), [0, 1800, 3600, 5400, 7199.7]) { XCTAssertEqual(a, b, accuracy: 0.001) }
        for choice in [SizeChoice.iphone, .memory] {
            guard case .refused(let e) = await make(src, choice) else { XCTFail("\(choice): a tiny video of two hours cannot be made smaller"); continue }
            XCTAssertEqual(e, .refused(.alreadySmall))
        }
        // A limit of 5 MB is too low for two hours, and the words say so.
        guard case .refused(let low) = await make(src, .under, mb: 5) else { return XCTFail("5 MB for two hours must be refused") }
        XCTAssertEqual(low, .refused(.limitTooLow))
        // (Its weight is not asked here: the rules give an edited video at least 250 000 bits a second, far more than this
        // tiny clip has, so it may come out a little heavier. The line "ODD two-hours.mov …" in the test's output says both weights.)
        let new = try await whole(src, c, await make(src, .memory, smaller: false, limit: 240), .memory, smaller: false)
        let wrong = await Compressor.opens(new, seconds: 7100); XCTAssertFalse(wrong, "Two hours less 100 seconds must not count as the right length")
    }

    // MARK: 8 Screen recording

    /// A screen recording: an odd size (1512 × 982), no sound, and pictures only when something moved: one picture, then
    /// nothing for a second and a half, a burst of 60 a second, a still stretch, a slower burst, and two still seconds at the end.
    func testScreenRecording() async throws {
        var times = [CMTime.zero]
        times += (0..<60).map { CMTime(value: 900 + CMTimeValue($0) * 10, timescale: 600) }
        times += (0..<30).map { CMTime(value: 2400 + CMTimeValue($0) * 20 + CMTimeValue($0 % 3) * 3, timescale: 600) }
        var c = Clip(times: times, end: CMTime(value: 4200, timescale: 600)); c.w = 1512; c.h = 982; c.channels = 0; c.picture = .screen; c.lines = .none
        let src = try await draw("screen.mov", c)
        for choice in [SizeChoice.iphone, .memory] { try await whole(src, c, await make(src, choice), choice) }
    }

    /// A screen recording that stands still, cut in the middle of its standing picture (second review round of 0.9):
    /// the last picture of the kept part begins long before its end. That is a whole video, not a broken one.
    func testCutEndsInAStandingPicture() async throws {
        var times = (0..<30).map { CMTime(value: CMTimeValue($0) * 20, timescale: 600) }          // one second of movement
        times += [CMTime(value: 600, timescale: 600)]                                             // this picture stands for three seconds
        times += (0..<30).map { CMTime(value: 2400 + CMTimeValue($0) * 20, timescale: 600) }      // movement again, to the end at 5 s
        var c = Clip(times: times, end: CMTime(value: 3000, timescale: 600)); c.w = 1512; c.h = 982; c.channels = 0; c.picture = .screen; c.lines = .none
        let src = try await draw("standing.mov", c)
        let out = dir.appendingPathComponent("new-standing-cut.mov"), old = bytes(src)
        let piece = try await Piece(asset: AVURLAsset(url: src), from: 0, to: 3)
        do {
            _ = try await within(90) { try await Compressor.make([piece], choice: .memory, limitMB: 500, oldBytes: old, out: out, handle: Handle(), mustBeSmaller: false, thirty: false, progress: { _ in }) }
        } catch let e as EngineError { return XCTFail("A cut that ends in a standing picture was refused: \(e.words)") }
        own.insert(out.lastPathComponent)
        let long = try await AVURLAsset(url: out).load(.duration).seconds
        XCTAssertEqual(long, 3, accuracy: 0.1, "The cut video is \(long) s long, not 3 s.")
        left()
    }

    // MARK: 9 Another camera's MP4

    /// An MP4 from another camera: H.264, the place written as other cameras do ("©xyz"), the day only in the file's header.
    /// The new video says both the way Photos and the Finder read them.
    func testAnotherCamerasMP4() async throws {
        var c = Clip.steady(60, fps: 30); c.mp4 = true; c.lines = .other
        let src = try await draw("camera.mp4", c), old = AVURLAsset(url: src)
        let place = await Compressor.place(old), moment = await Compressor.moment(old)
        guard place != nil, moment != nil else { throw XCTSkip("This Mac did not write day and place into the MP4 the way other cameras do.") }
        for choice in [SizeChoice.iphone, .memory] {
            let new = try await whole(src, c, await make(src, choice), choice), meta = try await new.load(.metadata)
            XCTAssertTrue(meta.contains { $0.identifier == .quickTimeMetadataLocationISO6709 }, "\(choice): the place is not written the QuickTime way")
            XCTAssertTrue(meta.contains { $0.identifier == .quickTimeMetadataCreationDate }, "\(choice): the day is not written the QuickTime way")
            let made = await Compressor.madeAt(new); XCTAssertEqual(made?.timeIntervalSince1970 ?? 0, moment!.timeIntervalSince1970, accuracy: 2)
            let at = await Compressor.coordinate(new); XCTAssertEqual(at?.lat ?? 0, 41.9028, accuracy: 0.001); XCTAssertEqual(at?.lon ?? 0, 12.4964, accuracy: 0.001)
        }
    }

    // MARK: 10 Cut off in the middle

    /// A file whose copy broke off at 60 %. With its index at the front it still looks like a whole video (length, picture,
    /// sound), but its last part is missing: it is refused in plain words, also when only the last tenth is missing.
    /// With its index at the end (as a camera writes it) nothing can be read at all: refused as "not a video".
    /// Written in pieces (as some cameras do): whatever the engine makes of the part that is there, a whole video or a plain refusal.
    func testCutOffInTheMiddle() async throws {
        var c = Clip.steady(90, fps: 30); c.front = true
        let good = try await draw("good.mov", c), half = try cut(good, to: "cut-off.mov", share: 0.6), late = try cut(good, to: "cut-off-late.mov", share: 0.9)
        c.front = false
        let camera = try await draw("good-2.mov", c), blind = try cut(camera, to: "cut-off-no-index.mov", share: 0.6)
        for choice in [SizeChoice.iphone, .memory] {
            for src in [half, late] {
                guard case .refused(let e) = await make(src, choice) else { XCTFail("\(choice): \(src.lastPathComponent) was made into a new video"); continue }
                XCTAssertEqual(e.words, "This video could not be read to its end. It may be damaged, or its disk was disconnected.")
            }
            guard case .refused(let f) = await make(blind, choice) else { XCTFail("\(choice): a file without its index was made into a video"); continue }
            XCTAssertEqual(f.words, "Cannot be read as a video")
        }
        // The same without the rule "must be smaller", as for an edited video, and under a limit: still refused.
        guard case .refused = await make(half, .memory, smaller: false) else { return XCTFail("A cut-off video was made into a new one") }
        guard case .refused = await make(half, .under, mb: 1) else { return XCTFail("A cut-off video was made into a new one") }
        // Written in pieces.
        c.pieces = true
        let part = try cut(try await draw("good-3.mov", c), to: "cut-off-in-pieces.mov", share: 0.6)
        if case .made(let out, _) = await make(part, .memory) {
            let long = try await AVURLAsset(url: part).load(.duration).seconds, ok = await Compressor.opens(AVURLAsset(url: out), seconds: long, sound: true)
            XCTAssertTrue(ok, "The part that was written did not come out whole"); XCTAssertLessThan(long, 3)
        }
    }

    // MARK: 11 Not a video at all

    /// An empty file, a text and a sound recording, each named like a video: refused as "Cannot be read as a video".
    func testNotAVideo() async throws {
        let empty = dir.appendingPathComponent("empty.mov"), words = dir.appendingPathComponent("words.mov")
        try Data().write(to: empty); try Data(String(repeating: "Harbour morning. Boat. ", count: 400).utf8).write(to: words); own.formUnion(["empty.mov", "words.mov"])
        let sound = try await drawSound("sound-only.mov")
        for src in [empty, words, sound] {
            for choice in [SizeChoice.iphone, .memory, .under] {
                guard case .refused(let e) = await make(src, choice, mb: 1, limit: 30) else { XCTFail("\(src.lastPathComponent) is no video"); continue }
                XCTAssertEqual(e.words, "Cannot be read as a video", "\(src.lastPathComponent) as \(choice)")
            }
            let opens = await Compressor.opens(AVURLAsset(url: src)); XCTAssertFalse(opens, "\(src.lastPathComponent) must not count as a video that opens")
        }
    }

    // MARK: 12 Odd numbers

    /// A picture with odd numbers (853 × 481: the new one gets even ones, 854 × 482) and a very small one (160 × 90).
    func testOddNumbers() async throws {
        // Two ways a video gets odd numbers: 853 × 481 shown of a stored 854 × 482 (H.264), and an old camera's Motion JPEG that is stored odd.
        var odd = Clip.steady(60, fps: 30); odd.w = 854; odd.h = 482; odd.clean = (853, 481)
        var old = Clip.steady(30, fps: 30); old.w = 853; old.h = 481; old.packed = .jpeg
        for (name, c) in [("odd.mov", odd), ("odd-old-camera.mov", old)] {
            let src = try await draw(name, c)
            let size = try await AVURLAsset(url: src).loadTracks(withMediaType: .video)[0].load(.naturalSize)
            guard size == CGSize(width: 853, height: 481) else { throw XCTSkip("This Mac did not draw \(name) with odd numbers (\(size)).") }
            for choice in [SizeChoice.iphone, .memory] {
                let new = try await whole(src, c, await make(src, choice), choice), now = try await new.loadTracks(withMediaType: .video)[0].load(.naturalSize)
                XCTAssertEqual(now, CGSize(width: 854, height: 482))
            }
        }
        var small = Clip.steady(60, fps: 30); small.w = 160; small.h = 90
        let tiny = try await draw("tiny.mov", small)
        for choice in [SizeChoice.iphone, .memory, .send] { try await whole(tiny, small, await make(tiny, choice), choice) }
    }

    // MARK: Under a limit, stopped, and the check itself

    /// "Under … MB" with a small limit: the new video really ends below it; a limit no picture can live with is refused.
    func testUnderASmallLimit() async throws {
        let c = Clip.steady(90, fps: 30), src = try await draw("limit.mov", c)
        guard case .made(_, let n) = await make(src, .under, mb: 0.3) else { return XCTFail("0.3 MB for three seconds can be made") }
        XCTAssertLessThanOrEqual(n, 300_000)
        try await whole(src, c, await make(src, .under, mb: 1), .under)
        guard case .refused(let e) = await make(src, .under, mb: 0.1) else { return XCTFail("0.1 MB for three seconds must be refused") }
        XCTAssertEqual(e, .refused(.limitTooLow)); XCTAssertEqual(e.words, "Too long for this limit")
    }
    /// Stopped in the middle of the work: it ends at once, says "Stopped", and nothing is left behind.
    func testStoppedHalfWay() async throws {
        let c = Clip.steady(120, fps: 30), src = try await draw("stop.mov", c), h = Handle()
        guard case .refused(let e) = await make(src, .memory, handle: h, progress: { if $0 > 0.3 { h.stop() } }) else { return XCTFail("A stopped making gave a video") }
        XCTAssertEqual(e, .stopped); XCTAssertEqual(e.words, "Stopped")
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: dir.path)), ["stop.mov"])
    }
    /// Every refusal the engine knows has plain words.
    func testEveryRefusalHasPlainWords() {
        for e in [EngineError.refused(.alreadySmall), .refused(.limitTooLow), .refused(.unreadable), .noPicture, .stopped, .interrupted, .notSmaller, .broken(""), .broken("The new video was not whole, so it was thrown away."),
                  Compressor.plain(nil), Compressor.plain(NSError(domain: AVFoundationErrorDomain, code: -11829)), Compressor.plain(NSError(domain: AVFoundationErrorDomain, code: -11800), reading: false),
                  Compressor.plain(NSError(domain: NSOSStatusErrorDomain, code: -12909)), Compressor.plain(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError), reading: false)] { said(e) }
        XCTAssertEqual(Compressor.plain(NSError(domain: AVFoundationErrorDomain, code: -11847)), .interrupted)
        XCTAssertEqual(Compressor.plain(NSError(domain: AVFoundationErrorDomain, code: AVError.diskFull.rawValue), reading: false), .broken("There is not enough free space."))
    }
    /// The check the app trusts before it removes an old video, asked directly.
    func testOpensAndItsFivePlaces() async throws {
        for (long, places) in [(100.0, [0, 25, 50, 75, 99.7]), (0.2, [0, 0.05, 0.1, 0.15, 0])] { for (a, b) in zip(Compressor.lookAt(long), places) { XCTAssertEqual(a, b, accuracy: 0.001) } }
        var c = Clip.steady(90, fps: 30); c.front = true
        let good = try await draw("good.mov", c), a = AVURLAsset(url: good)
        func opens(_ u: URL, seconds: Double? = nil, sound: Bool = false) async -> Bool { (try? await within(30) { await Compressor.opens(AVURLAsset(url: u), seconds: seconds, sound: sound) }) ?? { XCTFail("The check of \(u.lastPathComponent) hangs"); return false }() }
        let plain = await Compressor.opens(a), right = await opens(good, seconds: 3, sound: true), near = await opens(good, seconds: 3.4), long = await opens(good, seconds: 6), short = await opens(good, seconds: 1.5)
        XCTAssertTrue(plain); XCTAssertTrue(right); XCTAssertTrue(near); XCTAssertFalse(long, "Half as long as it should be"); XCTAssertFalse(short, "Twice as long as it should be")
        // Without sound, when sound is asked for.
        var mute = Clip.steady(30, fps: 30); mute.channels = 0
        let silent = try await draw("silent.mov", mute)
        let quiet = await opens(silent, seconds: 1), heard = await opens(silent, seconds: 1, sound: true)
        XCTAssertTrue(quiet); XCTAssertFalse(heard, "A video without sound must not pass when sound is asked for")
        // Cut off: it still says three seconds, picture and sound, but its last places cannot be drawn.
        let half = try cut(good, to: "cut-off.mov", share: 0.6), early = try cut(good, to: "cut-off-early.mov", share: 0.15), late = try cut(good, to: "cut-off-late.mov", share: 0.9)
        for u in [half, early, late] { let ok = await opens(u, seconds: 3, sound: true); XCTAssertFalse(ok, "\(u.lastPathComponent) must not count as whole") }
        // No index at all.
        c.front = false
        let blind = try cut(try await draw("good-2.mov", c), to: "cut-off-no-index.mov", share: 0.6)
        let none = await opens(blind); XCTAssertFalse(none)
        left()
    }
}
