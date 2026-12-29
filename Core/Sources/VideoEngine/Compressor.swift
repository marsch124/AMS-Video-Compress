import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import VideoCore
import VideoToolbox

public enum EngineError: Error, Equatable {
    case refused(Refusal), noPicture, stopped, interrupted, broken(String), notSmaller
}

public extension EngineError {
    /// 0.9: what a person is told when a video was not made, one plain line for every case (the odd videos bench reads
    /// them here: no computer word, no number of the system). The three refusals say what the queue has always said.
    var words: String {
        switch self {
        case .refused(.alreadySmall), .notSmaller: "Already small enough"
        case .refused(.limitTooLow): "Too long for this limit"
        case .refused(.unreadable), .noPicture: "Cannot be read as a video"
        case .stopped: "Stopped"
        case .interrupted: "Interrupted"
        case .broken(let s): s.isEmpty ? "The video could not be made." : s
        }
    }
}

/// A video (or its kept part) that is ready to be read.
public struct Piece: @unchecked Sendable {
    public let asset: AVAsset
    public let range: CMTimeRange?
    public init(asset: AVAsset, range: CMTimeRange? = nil) { self.asset = asset; self.range = range }
    public init(asset: AVAsset, from: Double, to: Double?) async throws {
        let whole = try await asset.load(.duration)
        let end = min(to ?? whole.seconds, whole.seconds)
        let start = max(0, min(from, end - 0.1))
        let cut = start > 0.01 || end < whole.seconds - 0.01
        self.init(asset: asset, range: cut ? CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 60000), end: CMTime(seconds: end, preferredTimescale: 60000)) : nil)
    }
}

/// Pause, go on and stop, from any thread.
public final class Handle: @unchecked Sendable {
    private let lock = NSCondition()
    private var paused = false, stopped = false
    public init() {}
    public func pause() { lock.lock(); paused = true; lock.unlock() }
    public func resume() { lock.lock(); paused = false; lock.broadcast(); lock.unlock() }
    public func stop() { lock.lock(); stopped = true; paused = false; lock.broadcast(); lock.unlock() }
    public var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
    /// Holds the working thread while paused. False = stop.
    func mayGoOn() -> Bool { lock.lock(); defer { lock.unlock() }; while paused && !stopped { lock.wait() }; return !stopped }
}

public enum Compressor {
    /// The facts of a video from the video itself.
    public static func facts(_ asset: AVAsset, bytes: Int64) async throws -> VideoFacts {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw EngineError.noPicture }
        let (size, fps) = try await track.load(.naturalSize, .nominalFrameRate)
        let seconds = try await asset.load(.duration).seconds
        let sound = try await !asset.loadTracks(withMediaType: .audio).isEmpty
        let wrap = (asset as? AVURLAsset).flatMap { Words.wrap($0.url.lastPathComponent) }
        return VideoFacts(width: abs(size.width), height: abs(size.height), fps: Double(fps), seconds: seconds, bytes: bytes, hasSound: sound, codec: await codec(asset), wrap: wrap)
    }
    public static func codec(_ asset: AVAsset) async -> String? {
        guard let t = try? await asset.loadTracks(withMediaType: .video).first, let d = try? await t.load(.formatDescriptions).first else { return nil }
        return Words.codec(CMFormatDescriptionGetMediaSubType(d))
    }

    /// Makes the new video at `out`. It is written beside it first and only gets its name when it was read back and found whole.
    public static func make(_ pieces: [Piece], choice: SizeChoice, limitMB: Double, oldBytes: Int64, out: URL, handle: Handle = Handle(),
                            mustBeSmaller: Bool = true, thirty: Bool = false, turn: Int = 0, fast: Int = 1, progress: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        // 0.9: only the engine's own refusals leave here, each with plain words (`EngineError.words`). Before, a file that is
        // no video (empty, a text, a file cut off before its index) left with the system's own error, and the queue showed
        // its words ("Cannot Open"). What cannot even be opened is "Cannot be read as a video".
        do { return try await making(pieces, choice: choice, limitMB: limitMB, oldBytes: oldBytes, out: out, handle: handle, mustBeSmaller: mustBeSmaller, thirty: thirty, turn: turn, fast: fast, progress: progress) }
        catch let e as EngineError { throw e }
        catch is CancellationError { throw EngineError.stopped }
        catch { throw plain(error) == .interrupted ? EngineError.interrupted : EngineError.noPicture }
    }
    /// 0.9: the work with the new video's own file (its folder, its weight, its name): a fault here is said as one of writing.
    private static func filing<T>(_ work: () throws -> T) throws -> T { do { return try work() } catch { throw plain(error, reading: false) } }
    private static func making(_ pieces: [Piece], choice: SizeChoice, limitMB: Double, oldBytes: Int64, out: URL, handle: Handle,
                               mustBeSmaller: Bool, thirty: Bool, turn: Int, fast: Int, progress: @escaping @Sendable (Double) -> Void) async throws -> Int64 {
        guard let first = pieces.first else { throw EngineError.noPicture }
        // Its own folder on the same disk: the system leaves helper files beside a video that was stopped.
        let room = try filing { try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: out, create: true) }
        let tmp = room.appendingPathComponent("new.mov")
        defer { try? FileManager.default.removeItem(at: room) }
        let joined = pieces.count > 1 ? try await join(pieces) : nil
        let asset = joined?.0 ?? first.asset
        let range = joined == nil ? first.range : nil
        var f = try await facts(asset, bytes: oldBytes)
        if let j = joined?.1 { f.width = j.renderSize.width; f.height = j.renderSize.height; f.fps = 1 / max(j.frameDuration.seconds, 1.0 / 240) }
        if let range { f = VideoFacts(width: f.width, height: f.height, fps: f.fps, seconds: range.duration.seconds, bytes: oldBytes, hasSound: f.hasSound) }
        // 0.8: turned and time-lapse are for one video; joined videos stay as they are.
        let turn = joined == nil ? Edits.turns(turn) : 0, fast = joined == nil ? max(1, fast) : 1
        // How long the part is that is read: the bar of a time-lapse runs along the old video, not the short new one.
        let read = f.seconds
        f = f.fast(fast)
        var plan: Plan
        switch Rules.plan(f, choice, limitMB: limitMB, mustBeSmaller: mustBeSmaller, thirty: thirty) {
        case .success(let p): plan = p
        case .failure(let e): throw EngineError.refused(e.why)
        }
        var bytes: Int64 = 0
        for go in 0..<4 {
            try? FileManager.default.removeItem(at: tmp)
            try await write(asset, video: joined?.1, range: range, plan: plan, metadataFrom: first.asset, to: tmp, handle: handle, seconds: read, turn: turn, fast: fast, progress: progress)
            try await check(tmp, seconds: f.seconds, sound: f.hasSound)
            // Not `resourceValues`: a URL remembers its first answer, and a second try would look like the first.
            bytes = (try filing { try FileManager.default.attributesOfItem(atPath: tmp.path) }[.size] as? NSNumber)?.int64Value ?? 0
            guard choice == .under, Double(bytes) > limitMB * 1_000_000 else { break }
            if go == 3 { throw EngineError.refused(.limitTooLow) }
            plan.videoRate = Int(Double(plan.videoRate) * limitMB * 1_000_000 / Double(bytes) * 0.93)
        }
        guard bytes > 0 else { throw EngineError.broken("The new video is empty.") }
        if mustBeSmaller, Double(bytes) > Double(oldBytes) * 0.95 { throw EngineError.notSmaller }
        try? FileManager.default.removeItem(at: out)
        try filing { try FileManager.default.moveItem(at: tmp, to: out) }
        return bytes
    }

    // MARK: Reading and writing

    public static func isHDR(_ p: Piece) async -> Bool {
        guard let t = try? await p.asset.loadTracks(withMediaType: .video).first else { return false }
        return isHDR(try? await t.load(.formatDescriptions).first)
    }
    /// More than one real sound track; only the first is kept. (The extra spatial sound of newer iPhones is the same sound again.)
    public static func hasMoreSounds(_ p: Piece) async -> Bool {
        for t in ((try? await p.asset.loadTracks(withMediaType: .audio)) ?? []).dropFirst() {
            if let d = try? await t.load(.formatDescriptions).first, CMFormatDescriptionGetMediaSubType(d) != 0x61706163 { return true }
        }
        return false
    }
    /// The camera that made the video, in words ("iPhone 15 Pro"), or nil when the video does not say.
    public static func camera(_ asset: AVAsset) async -> String? {
        let all = ((try? await asset.load(.metadata)) ?? []) + ((try? await asset.load(.commonMetadata)) ?? [])
        func text(_ ids: [AVMetadataIdentifier], _ key: AVMetadataKey) async -> String? {
            for m in all where m.identifier.map(ids.contains) == true || m.commonKey == key { if let s = try? await m.load(.stringValue), !s.isEmpty { return s } }
            return nil
        }
        return Find.camera(make: await text([.quickTimeMetadataMake, .commonIdentifierMake], .commonKeyMake), model: await text([.quickTimeMetadataModel, .commonIdentifierModel], .commonKeyModel))
    }
    /// Made by this app: its line stands in the caption (0.3 and later).
    public static func isOurs(_ asset: AVAsset) async -> Bool {
        for m in (try? await asset.load(.metadata)) ?? [] where m.identifier == .quickTimeMetadataDescription { if let s = try? await m.load(.stringValue), s.contains(Words.madeBy) { return true } }
        return false
    }
    // MARK: What the new video kept (0.6)

    /// Date, place and length of the new video against the old one, read from the two videos themselves.
    /// Date and place: the lines a camera writes into the video; nil when the old one has none.
    /// `seconds`: how long the new one should be (the kept part of a cut video, the sum of joined ones).
    public static func kept(old: AVAsset, new: AVAsset, seconds: Double) async -> Kept {
        let d0 = await text(old, .quickTimeMetadataCreationDate), d1 = await text(new, .quickTimeMetadataCreationDate)
        let p0 = await place(old), p1 = await place(new)
        // A video that says its day another way (MP4 from other cameras and phones): the two moments are compared.
        var date = d0.map { $0 == d1 }
        if date == nil, let was = await moment(old) { if let now = await moment(new) { date = abs(now.timeIntervalSince(was)) < 2 } else { date = false } }
        let long = (try? await new.load(.duration).seconds) ?? 0
        return Kept(date: date, place: p0.map { samePlace($0, p1) }, length: abs(long - seconds) < max(0.6, seconds * 0.01))
    }
    private static func text(_ a: AVAsset, _ id: AVMetadataIdentifier) async -> String? {
        for m in (try? await a.load(.metadata)) ?? [] where m.identifier == id { if let s = try? await m.load(.stringValue), !s.isEmpty { return s } }
        return nil
    }
    /// The place written into a video: the QuickTime line, or the one other cameras write ("+41.9028+012.4964/").
    static func place(_ a: AVAsset) async -> String? {
        if let s = await text(a, .quickTimeMetadataLocationISO6709) { return s }
        let all = ((try? await a.load(.metadata)) ?? []) + ((try? await a.load(.commonMetadata)) ?? [])
        for m in all where m.commonKey == .commonKeyLocation { if let s = try? await m.load(.stringValue), !s.isEmpty { return s } }
        return nil
    }
    /// The moment a video says it was made, when it says one that can be believed (not the empty date of 1904).
    static func moment(_ a: AVAsset) async -> Date? {
        guard let m = try? await a.load(.creationDate), let d = try? await m.load(.dateValue), d.timeIntervalSince1970 > 315_532_800 else { return nil }
        return d
    }
    /// The same place: the same words, or the same two numbers to a hundred metres.
    static func samePlace(_ a: String, _ b: String?) -> Bool {
        guard let b else { return false }
        if a == b { return true }
        func numbers(_ s: String) -> [Double] {
            var out: [Double] = [], now = ""
            for c in s { if c == "+" || c == "-" { if let d = Double(now) { out.append(d) }; now = String(c) } else if c.isNumber || c == "." { now.append(c) } else { if let d = Double(now) { out.append(d) }; now = "" } }
            if let d = Double(now) { out.append(d) }
            return out
        }
        let x = numbers(a), y = numbers(b)
        return x.count >= 2 && y.count >= 2 && abs(x[0] - y[0]) < 0.001 && abs(x[1] - y[1]) < 0.001
    }
    /// 0.6: date and place of a video that does not write them the QuickTime way are written that way into the new one,
    /// so Photos and the Finder find them there. Nothing is added to a video that has the lines already.
    static func carried(_ a: AVAsset) async -> [AVMetadataItem] {
        func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; m.extendedLanguageTag = "und"; return m
        }
        var out: [AVMetadataItem] = []
        if await text(a, .quickTimeMetadataLocationISO6709) == nil, let p = await place(a) { out.append(item(.quickTimeMetadataLocationISO6709, p)) }
        if await text(a, .quickTimeMetadataCreationDate) == nil, let d = await moment(a) {
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
            out.append(item(.quickTimeMetadataCreationDate, f.string(from: d)))
        }
        return out
    }

    /// How much of the old picture's fine detail the new one still shows: 1 = all of it, 0.3 = most of it smeared away.
    /// Five pictures along the video; each pair is drawn in the same small size and in grey, so a smaller picture alone
    /// does not count, only what the making smeared away. nil when it cannot be measured (no picture, a flat picture).
    /// `from`: where the new video begins in the old one (a cut video).
    /// `speed`: a time-lapse shows the same picture that many times as soon.
    public static func detailKept(old: AVAsset, new: AVAsset, from: Double = 0, seconds: Double, speed: Double = 1) async -> Double? {
        guard seconds > 0.5 else { return nil }
        func maker(_ a: AVAsset) -> AVAssetImageGenerator {
            let g = AVAssetImageGenerator(asset: a); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 960, height: 960)
            g.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600); g.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600); return g
        }
        let a = maker(old), b = maker(new)
        var was = 0.0, now = 0.0
        for i in 0..<5 {
            let t = seconds * (0.1 + 0.2 * Double(i))
            guard let x = try? await a.image(at: CMTime(seconds: from + t, preferredTimescale: 600)).image,
                  let y = try? await b.image(at: CMTime(seconds: t / max(speed, 1), preferredTimescale: 600)).image, x.width > 0 else { continue }
            let w = detailWidth, h = max(2, Int((Double(w) * Double(x.height) / Double(x.width)).rounded()))
            // A picture with nothing in it (black, fog) says nothing about what was kept.
            guard let dx = detail(x, w, h), let dy = detail(y, w, h), dx > 0.4 else { continue }
            was += dx; now += dy
        }
        return was > 0 ? now / was : nil
    }
    /// The width both pictures are drawn at for the comparison.
    static let detailWidth = 480
    /// The mean step from one point to its neighbours, in grey levels: the finer the picture, the bigger.
    private static func detail(_ image: CGImage, _ w: Int, _ h: Int) -> Double? {
        var px = [UInt8](repeating: 0, count: w * h)
        let drawn = px.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
        }
        guard drawn else { return nil }
        var sum = 0
        for y in 0..<(h - 1) { let r = y * w; for x in 0..<(w - 1) { let p = Int(px[r + x]); sum += abs(p - Int(px[r + x + 1])) + abs(p - Int(px[r + w + x])) } }
        return Double(sum) / Double((w - 1) * (h - 1))
    }

    /// What would be lost if this video were made smaller, or nil.
    public static func special(_ asset: AVAsset) async -> String? {
        let tracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        if let t = tracks.first {
            if (try? await t.load(.mediaCharacteristics))?.contains(.containsStereoMultiviewVideo) == true { return "Spatial" }
        }
        // The depth of a Cinematic video is a second picture track (a still cover picture is not).
        let all = (try? await asset.load(.tracks)) ?? []
        if all.contains(where: { $0.mediaType.rawValue == "auxv" }) { return "Cinematic" }
        for t in tracks.dropFirst() {
            if let d = try? await t.load(.formatDescriptions).first, ![kCMVideoCodecType_JPEG, 0x706E6720].contains(CMFormatDescriptionGetMediaSubType(d)) { return "Cinematic" }
        }
        return nil
    }
    private static func isHDR(_ d: CMFormatDescription?) -> Bool {
        guard let d, let t = CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String else { return false }
        return t == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String || t == kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String
    }

    private static func write(_ asset: AVAsset, video: AVVideoComposition?, range: CMTimeRange?, plan: Plan, metadataFrom: AVAsset, to url: URL,
                              handle: Handle, seconds: Double, turn quarters: Int = 0, fast: Int = 1, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw EngineError.noPicture }
        // A time-lapse has no sound: sound eight times as fast is only noise.
        let sounds = fast > 1 ? [] : try await asset.loadTracks(withMediaType: .audio)
        let (turn, natural, descriptions) = try await track.load(.preferredTransform, .naturalSize, .formatDescriptions)
        let description = descriptions.first
        let hdr = video == nil ? isHDR(description) : false

        let reader = try AVAssetReader(asset: asset)
        if let range { reader.timeRange = range }
        let pixels: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: hdr ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        let pictureOut: AVAssetReaderOutput
        if let video {
            let o = AVAssetReaderVideoCompositionOutput(videoTracks: try await asset.loadTracks(withMediaType: .video), videoSettings: pixels)
            o.videoComposition = video; pictureOut = o
        } else { pictureOut = AVAssetReaderTrackOutput(track: track, outputSettings: pixels) }
        pictureOut.alwaysCopiesSampleData = false
        guard reader.canAdd(pictureOut) else { throw EngineError.broken("This video cannot be read.") }
        reader.add(pictureOut)

        let writer = try filing { try AVAssetWriter(outputURL: url, fileType: .mov) }
        writer.metadata = await marked(try await metadataFrom.load(.metadata)) + carried(metadataFrom)
        writer.shouldOptimizeForNetworkUse = true
        var pressing: [String: Any] = [
            AVVideoAverageBitRateKey: plan.videoRate,
            AVVideoMaxKeyFrameIntervalDurationKey: 2,
            AVVideoAllowFrameReorderingKey: true,
            AVVideoProfileLevelKey: hdr ? kVTProfileLevel_HEVC_Main10_AutoLevel as String : kVTProfileLevel_HEVC_Main_AutoLevel as String,
        ]
        if hdr { pressing[kVTCompressionPropertyKey_HDRMetadataInsertionMode as String] = kVTHDRMetadataInsertionMode_Auto as String }
        var settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: plan.width, AVVideoHeightKey: plan.height, AVVideoCompressionPropertiesKey: pressing,
        ]
        if video == nil, let d = description,
           let p = CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries),
           let t = CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_TransferFunction),
           let m = CMFormatDescriptionGetExtension(d, extensionKey: kCMFormatDescriptionExtension_YCbCrMatrix) {
            settings[AVVideoColorPropertiesKey] = [AVVideoColorPrimariesKey: p, AVVideoTransferFunctionKey: t, AVVideoYCbCrMatrixKey: m]
        }
        guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw EngineError.broken("This device cannot make this kind of video.") }
        let pictureIn = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        pictureIn.expectsMediaDataInRealTime = false
        if video == nil { pictureIn.transform = fitted(turned(turn, size: natural, quarters: quarters), from: natural, to: CGSize(width: plan.width, height: plan.height)) }
        writer.add(pictureIn)

        var lines: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(pictureOut, pictureIn)]
        if !sounds.isEmpty {
            let o = AVAssetReaderAudioMixOutput(audioTracks: [sounds[0]], audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: max(plan.soundRate, 128_000)])
            i.expectsMediaDataInRealTime = false
            guard reader.canAdd(o), writer.canAdd(i) else { throw EngineError.broken("The sound of this video cannot be read.") }
            reader.add(o); writer.add(i); lines.append((o, i))
        }

        guard reader.startReading() else { throw plain(reader.error) }
        guard writer.startWriting() else { reader.cancelReading(); throw plain(writer.error, reading: false) }
        let start = range?.start ?? .zero
        writer.startSession(atSourceTime: start)

        let work = Work(reader: reader, writer: writer, lines: lines)
        let reach = Reach()
        // A time-lapse keeps one picture of `fast` (of "30 pictures a second": of those it keeps) and shows them `fast` times as soon.
        let every = (plan.every ?? 1) * fast
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let group = DispatchGroup()
            for n in work.lines.indices {
                group.enter()
                let last = Last()
                work.lines[n].1.requestMediaDataWhenReady(on: DispatchQueue(label: "video.line.\(n)", qos: .userInitiated)) {
                    let (o, i) = work.lines[n]
                    guard !last.over else { return }
                    while i.isReadyForMoreMediaData {
                        guard handle.mayGoOn(), work.writer.status == .writing, let b = o.copyNextSampleBuffer() else {
                            last.over = true; i.markAsFinished(); group.leave(); return
                        }
                        if n == 0 { reach.at = max(reach.at, CMSampleBufferGetPresentationTimeStamp(b).seconds) }
                        // "30 pictures a second": of a fast video only every second (third, fourth) picture goes on.
                        if n == 0, every > 1 { last.seen += 1; if (last.seen - 1) % every != 0 { continue } }
                        guard i.append(n == 0 && fast > 1 ? sooner(b, from: start, by: fast) : b) else { last.over = true; i.markAsFinished(); group.leave(); return }
                        if n == 0 {
                            let p = (CMSampleBufferGetPresentationTimeStamp(b) - start).seconds / max(seconds, 0.01)
                            if p - last.told > 0.004 { last.told = p; progress(min(max(p, 0), 0.99)) }
                        }
                    }
                }
            }
            group.notify(queue: .global()) { done.resume() }
        }
        if handle.isStopped { reader.cancelReading(); writer.cancelWriting(); throw EngineError.stopped }
        if reader.status == .failed { writer.cancelWriting(); throw plain(reader.error) }
        if writer.status == .failed { reader.cancelReading(); throw plain(writer.error, reading: false) }
        // 0.9: the new video ends where the old one (or its kept part) ends. Before, it ended with its last picture, so a
        // last picture that stands for a while (a screen recording where nothing moved any more) was cut short, and from
        // 0.6 s on the length check threw the new video away: such a video could never be made smaller.
        let whole = try await asset.load(.duration), stop = range?.end ?? whole
        // 0.9 (second reviewer): since the new video always ends where the old one ends, its length alone no longer shows
        // whether the pictures were read to the end: a picture line that stopped early would simply leave its last picture
        // standing. So the last picture that was read must reach the old video's own last picture (or the end of the kept
        // part), within the same 0.6 s or one hundredth of the length. Not asked where it cannot be told (a joined video).
        if video == nil, let last = await lastPicture(track, before: stop) {
            let must = min(last, stop).seconds
            if must - reach.at > max(0.6, (stop - start).seconds * 0.01) { reader.cancelReading(); writer.cancelWriting(); throw EngineError.broken("The new video was not whole, so it was thrown away.") }
        }
        if stop.isNumeric, stop > start { writer.endSession(atSourceTime: fast > 1 ? start + CMTimeMultiplyByRatio(stop - start, multiplier: 1, divisor: Int32(fast)) : stop) }
        await work.writer.finishWriting()
        guard work.writer.status == .completed else { throw plain(work.writer.error, reading: false) }
        progress(1)
    }

    /// 0.8: how the picture lies when it is turned by quarters to the right, on top of how the camera held it.
    /// The turned picture starts at the corner again, as every player expects.
    static func turned(_ t: CGAffineTransform, size: CGSize, quarters: Int) -> CGAffineTransform {
        let q = Edits.turns(quarters)
        guard q > 0 else { return t }
        // Exact quarter turns (a turn by an angle would leave tiny fractions). In a picture that counts down the page, this one is to the right.
        let r = q == 1 ? CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0) : q == 2 ? CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0) : CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        let m = t.concatenating(r), box = CGRect(origin: .zero, size: size).applying(m)
        return m.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
    }
    /// 0.9: the turn mark for the new, smaller picture. The mark of an upright video also says how far the turned picture
    /// is pushed back into view, counted in points of the old picture (2160 for an upright 4K video). Before, that figure
    /// went into the new video unchanged, so a picture made smaller began beside the corner (by 180 points for 720 → 540).
    /// Now the push shrinks with the picture, and a turned picture begins at the corner again.
    static func fitted(_ t: CGAffineTransform, from old: CGSize, to new: CGSize) -> CGAffineTransform {
        guard old.width > 0, old.height > 0, new != old else { return t }
        let turnOnly = CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: 0, ty: 0)
        let was = CGRect(origin: .zero, size: old).applying(t), now = CGRect(origin: .zero, size: new).applying(turnOnly)
        // Where the old picture began (the corner, as cameras write it) the new one begins, in its own smaller measure.
        let k = min(new.width / old.width, new.height / old.height)
        return CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: was.minX * k - now.minX, ty: was.minY * k - now.minY)
    }
    /// 0.8, time-lapse: the same picture, shown `by` times as soon after the start.
    private static func sooner(_ b: CMSampleBuffer, from start: CMTime, by: Int) -> CMSampleBuffer {
        let at = start + CMTimeMultiplyByRatio(CMSampleBufferGetPresentationTimeStamp(b) - start, multiplier: 1, divisor: Int32(by))
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(b), presentationTimeStamp: at, decodeTimeStamp: .invalid), out: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: b, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleBufferOut: &out)
        return out ?? b
    }

    // MARK: A still picture (0.8)

    /// The picture of the video at this moment, as big as the video shows it, turned by quarters to the right.
    public static func still(_ asset: AVAsset, at seconds: Double, turn: Int = 0) async throws -> CGImage {
        let g = AVAssetImageGenerator(asset: asset); g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        let long = (try? await asset.load(.duration).seconds) ?? seconds
        let i = try await g.image(at: CMTime(seconds: max(0, min(seconds, long - 0.05)), preferredTimescale: 60000)).image
        return turnedPicture(i, quarters: turn) ?? i
    }
    static func turnedPicture(_ i: CGImage, quarters: Int) -> CGImage? {
        let q = Edits.turns(quarters)
        guard q > 0 else { return i }
        let w = i.width, h = i.height, side = q == 2 ? (w, h) : (h, w)
        guard let c = CGContext(data: nil, width: side.0, height: side.1, bitsPerComponent: 8, bytesPerRow: 0, space: i.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        // The drawing space counts up the page, so a turn to the right is a turn by a negative angle there.
        c.translateBy(x: CGFloat(side.0) / 2, y: CGFloat(side.1) / 2); c.rotate(by: -CGFloat(q) * .pi / 2)
        c.draw(i, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2, width: CGFloat(w), height: CGFloat(h)))
        return c.makeImage()
    }
    /// Writes the picture as a photo (HEIC) with the moment it shows and the place of the video, so Photos and the Finder sort it there.
    public static func write(still i: CGImage, to url: URL, date: Date?, place: (lat: Double, lon: Double)?) throws {
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.heic.identifier as CFString, 1, nil) else { throw EngineError.broken("The photo could not be written.") }
        var p: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if let date {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
            p[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: f.string(from: date), kCGImagePropertyExifDateTimeDigitized: f.string(from: date)]
            p[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFDateTime: f.string(from: date), kCGImagePropertyTIFFSoftware: "AMS Video Compress"]
        }
        if let place {
            p[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: abs(place.lat), kCGImagePropertyGPSLatitudeRef: place.lat < 0 ? "S" : "N",
                                               kCGImagePropertyGPSLongitude: abs(place.lon), kCGImagePropertyGPSLongitudeRef: place.lon < 0 ? "W" : "E"]
        }
        CGImageDestinationAddImage(d, i, p as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw EngineError.broken("The photo could not be written.") }
    }
    /// The place a video says it was made at, as two numbers; nil when it says none.
    public static func coordinate(_ a: AVAsset) async -> (lat: Double, lon: Double)? { Edits.coordinate(await place(a)) }
    /// The moment a video says it was made (the line cameras write, then the file's own date).
    public static func madeAt(_ a: AVAsset) async -> Date? {
        if let s = await text(a, .quickTimeMetadataCreationDate) {
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]
            if let d = f.date(from: s) { return d }
            // Cameras write the zone without a colon ("+0200").
            let g = DateFormatter(); g.locale = Locale(identifier: "en_US_POSIX"); g.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
            if let d = g.date(from: s) { return d }
        }
        return await moment(a)
    }

    /// The old video's own facts (date, place), with the app's line added to its caption and its keywords.
    /// Photos shows the caption on every device; other apps and the Finder can read both.
    static func marked(_ old: [AVMetadataItem]) async -> [AVMetadataItem] {
        func text(_ id: AVMetadataIdentifier) async -> String? {
            for m in old where m.identifier == id { if let s = try? await m.load(.stringValue), !s.isEmpty { return s } }
            return nil
        }
        func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; m.extendedLanguageTag = "und"; return m
        }
        let caption = Words.caption(old: await text(.quickTimeMetadataDescription)), keys = Words.keywords(old: await text(.quickTimeMetadataKeywords))
        return old.filter { $0.identifier != .quickTimeMetadataDescription && $0.identifier != .quickTimeMetadataKeywords }
            + [item(.quickTimeMetadataDescription, caption), item(.quickTimeMetadataKeywords, keys)]
    }

    private final class Work: @unchecked Sendable {
        let reader: AVAssetReader, writer: AVAssetWriter, lines: [(AVAssetReaderOutput, AVAssetWriterInput)]
        init(reader: AVAssetReader, writer: AVAssetWriter, lines: [(AVAssetReaderOutput, AVAssetWriterInput)]) { self.reader = reader; self.writer = writer; self.lines = lines }
    }
    private final class Last: @unchecked Sendable { var over = false; var told = -1.0; var seen = 0 }
    /// How far the pictures were read, in seconds of the old video (written by the picture line only, read when all lines are over).
    private final class Reach: @unchecked Sendable { var at = -Double.greatestFiniteMagnitude }
    /// Where the old video's last picture begins, on the video's own time line. nil when it cannot be told: no file of its
    /// own behind the track, or the last picture lies in a part that is not shown.
    /// `before` (second review round): for a video that is cut before its last picture, the last picture that BEGINS before
    /// the end of the kept part. It may begin long before that end (a screen recording that stands still: one picture for
    /// 30 seconds). Before, the end of the kept part itself was asked for, and such a cut was thrown away every time.
    static func lastPicture(_ track: AVAssetTrack, before stop: CMTime? = nil) async -> CMTime? {
        guard let c = track.makeSampleCursorAtLastSampleInDecodeOrder(), let parts = try? await track.load(.segments) else { return nil }
        // A track can show its pictures at other times than it keeps them (a video that was trimmed, or that begins late).
        func shown(_ at: CMTime) -> CMTime? {
            guard at.isNumeric else { return nil }
            for s in parts where !s.isEmpty && s.timeMapping.source.containsTime(at) {
                let m = s.timeMapping; guard m.source.duration.seconds > 0, m.target.start.isNumeric else { return nil }
                return m.target.start + CMTime(seconds: (at - m.source.start).seconds / m.source.duration.seconds * m.target.duration.seconds, preferredTimescale: 600)
            }
            return nil
        }
        guard let end = shown(c.presentationTimeStamp) else { return nil }
        guard let stop, stop.isNumeric, end >= stop else { return end }
        guard let s = parts.first(where: { !$0.isEmpty && $0.timeMapping.target.containsTime(stop) }) else { return nil }
        let m = s.timeMapping; guard m.target.duration.seconds > 0, m.source.start.isNumeric else { return nil }
        let inside = m.source.start + CMTime(seconds: (stop - m.target.start).seconds / m.target.duration.seconds * m.source.duration.seconds, preferredTimescale: 600)
        guard let k = track.makeSampleCursor(presentationTimeStamp: inside) else { return nil }
        // (The picture that begins exactly at the end is not part of the kept part: the one before it is the last.)
        if k.presentationTimeStamp >= inside, k.stepInPresentationOrder(byCount: -1) != -1 { return nil }
        guard k.presentationTimeStamp.isNumeric, k.presentationTimeStamp < inside else { return nil }
        return shown(k.presentationTimeStamp)
    }

    /// Leaving the app can take the video chip away: that is a break, not a fault of the video.
    /// 0.9: never the system's own words. Before, they went to the screen as they came ("Invalid sample cursor" for a
    /// video cut off in the middle, "The operation couldn’t be completed. (OSStatus error -12909.)"). Now a fault while
    /// the old video is read says so, and a fault while the new one is written says that; a full disk is found in both.
    static func plain(_ e: Error?, reading: Bool = true) -> EngineError {
        guard let e = e as NSError? else { return .broken("The video could not be made.") }
        // -11847 = interrupted, -11819 = the media service was restarted.
        if e.domain == AVFoundationErrorDomain, [-11847, -11819].contains(e.code) { return .interrupted }
        if isFull(e) { return .broken("There is not enough free space.") }
        return .broken(reading ? "This video could not be read to its end. It may be damaged, or its disk was disconnected." : "The new video could not be written.")
    }
    /// A full disk, as the video system, the file system or the system below them says it (also as the reason behind another fault).
    private static func isFull(_ e: NSError, depth: Int = 0) -> Bool {
        if e.domain == AVFoundationErrorDomain, e.code == AVError.diskFull.rawValue { return true }
        if e.domain == NSCocoaErrorDomain, e.code == NSFileWriteOutOfSpaceError { return true }
        if e.domain == NSPOSIXErrorDomain, e.code == Int(ENOSPC) { return true }
        guard depth < 4, let under = e.userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
        return isFull(under, depth: depth + 1)
    }

    /// Read the new video back: it must be as long as the old one, with picture and sound, and pictures from five places
    /// along it must open (0.9, his pick 2 of 29 Dec 2026; before, only its last part was opened).
    private static func check(_ url: URL, seconds: Double, sound: Bool) async throws {
        guard await opens(AVURLAsset(url: url), seconds: seconds, sound: sound) else { throw EngineError.broken("The new video was not whole, so it was thrown away.") }
    }
    /// The places along a video where a picture is drawn to see that it opens: the beginning, a quarter, the middle,
    /// three quarters, and its last part (a little before the end, where the last picture still stands).
    public static func lookAt(_ long: Double) -> [Double] { [0, long * 0.25, long * 0.5, long * 0.75, max(0, long - 0.3)] }
    /// 0.9: can this video really be opened? It has a picture (and sound, when `sound`), its length fits (when `seconds`
    /// is given: within 0.6 s or one hundredth), and a picture can be drawn at each of the five places.
    /// Also asked right before an old video is removed, of the new video that takes its place.
    public static func opens(_ a: AVAsset, seconds: Double? = nil, sound: Bool = false) async -> Bool {
        guard let long = try? await a.load(.duration).seconds, long.isFinite, long > 0,
              let pictures = try? await a.loadTracks(withMediaType: .video), !pictures.isEmpty else { return false }
        if let seconds, abs(long - seconds) >= max(0.6, seconds * 0.01) { return false }
        if sound, ((try? await a.loadTracks(withMediaType: .audio)) ?? []).isEmpty { return false }
        guard await endIsThere(a) else { return false }
        let g = AVAssetImageGenerator(asset: a); g.maximumSize = CGSize(width: 64, height: 64)
        // Each place may give a picture from a little beside it, never from the next place: they are a quarter apart.
        let near = CMTime(seconds: min(3, long / 12), preferredTimescale: 600)
        let places = lookAt(long)
        for (i, at) in places.enumerated() {
            // The last place: the sound may run a moment longer than the picture, so a picture from up to 3 s before counts.
            g.requestedTimeToleranceBefore = i == places.count - 1 ? CMTime(seconds: 3, preferredTimescale: 600) : near
            g.requestedTimeToleranceAfter = near
            guard (try? await g.image(at: CMTime(seconds: at, preferredTimescale: 600))) != nil else { return false }
        }
        return true
    }

    /// 0.9: is the end of the video really in its file? A video's index says where each of its pieces lies; the last piece
    /// of the picture and the last piece of the sound must lie inside the file. Before, a file cut off shortly before its
    /// end passed as whole (the last tenth of a three-second clip missing: a picture from up to 3 s earlier counts for the
    /// last of the five places), and the sound was never looked at. True when it cannot be said (not a file of its own).
    static func endIsThere(_ a: AVAsset) async -> Bool {
        guard let u = (a as? AVURLAsset)?.url, u.isFileURL, let size = (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.int64Value else { return true }
        let own = u.resolvingSymlinksInPath().path
        for t in (try? await a.load(.tracks)) ?? [] {
            // Only pieces that lie in this very file (a video can point into another one).
            guard let c = t.makeSampleCursorAtLastSampleInDecodeOrder(), c.currentChunkStorageURL.map({ $0.resolvingSymlinksInPath().path == own }) ?? true else { continue }
            let r = c.currentSampleStorageRange
            if r.offset >= 0, r.length > 0, r.offset + r.length > size { return false }
        }
        return true
    }

    // MARK: Joining

    /// One after the other, each fitted into the frame of the biggest one.
    static func join(_ pieces: [Piece]) async throws -> (AVAsset, AVVideoComposition) {
        let all = AVMutableComposition()
        guard let picture = all.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw EngineError.broken("The videos cannot be joined.") }
        var soundTrack: AVMutableCompositionTrack?
        struct Part { let at: CMTimeRange; let size: CGSize; let turn: CGAffineTransform }
        var parts: [Part] = [], fps: Float = 30, at = CMTime.zero
        for p in pieces {
            guard let t = try await p.asset.loadTracks(withMediaType: .video).first else { throw EngineError.noPicture }
            let (size, turn, rate, own) = try await t.load(.naturalSize, .preferredTransform, .nominalFrameRate, .timeRange)
            let r = p.range.map { $0.intersection(own) } ?? own
            try picture.insertTimeRange(r, of: t, at: at)
            if let s = try await p.asset.loadTracks(withMediaType: .audio).first {
                if soundTrack == nil { soundTrack = all.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) }
                let sr = try await s.load(.timeRange).intersection(r)
                if sr.duration > .zero { try soundTrack?.insertTimeRange(sr, of: s, at: at + (sr.start - r.start)) }
            }
            parts.append(Part(at: CMTimeRange(start: at, duration: r.duration), size: size, turn: turn))
            fps = max(fps, min(rate, 60)); at = at + r.duration
        }
        func shown(_ p: Part) -> CGSize { let r = CGRect(origin: .zero, size: p.size).applying(p.turn); return CGSize(width: abs(r.width), height: abs(r.height)) }
        let frame = parts.map(shown).max { $0.width * $0.height < $1.width * $1.height } ?? CGSize(width: 1920, height: 1080)
        let v = AVMutableVideoComposition()
        v.renderSize = CGSize(width: Rules.evenSide(frame.width), height: Rules.evenSide(frame.height))
        v.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
        v.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2; v.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2; v.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        v.instructions = parts.map { p in
            let s = shown(p), k = min(frame.width / s.width, frame.height / s.height)
            let box = CGRect(origin: .zero, size: p.size).applying(p.turn)
            let m = p.turn.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY)).concatenating(CGAffineTransform(scaleX: k, y: k))
                .concatenating(CGAffineTransform(translationX: (frame.width - s.width * k) / 2, y: (frame.height - s.height * k) / 2))
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: picture)
            layer.setTransform(m, at: p.at.start)
            let i = AVMutableVideoCompositionInstruction()
            i.timeRange = p.at; i.layerInstructions = [layer]
            return i
        }
        return (all, v)
    }
}
