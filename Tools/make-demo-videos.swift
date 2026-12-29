// Two short invented videos for the Mac screen test (0.9):  swift Tools/make-demo-videos.swift <folder>
// "Harbour morning.mov" and "Birthday dinner.mov": 5 seconds, 1280×720, bands of moving colour with a little noise and a quiet tone.
// The noise keeps the files heavy (about 20 Mbit a second), so the app has something to win. Nothing shows on the screen.
import AVFoundation

struct Fault: Error, CustomStringConvertible { let description: String }

/// The next second of a quiet tone, as sound the writer takes.
func tone(_ second: Int, hertz: Double, rate: Int, format: CMAudioFormatDescription) throws -> CMSampleBuffer {
    let wave = (0..<rate).map { Int16(1500 * sin(2 * .pi * hertz * Double(second * rate + $0) / Double(rate))) }, bytes = rate * 2
    var block: CMBlockBuffer?, out: CMSampleBuffer?
    CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
    guard let block else { throw Fault(description: "no memory for the sound") }
    _ = wave.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: rate, presentationTimeStamp: CMTime(value: CMTimeValue(second * rate), timescale: CMTimeScale(rate)), packetDescriptions: nil, sampleBufferOut: &out)
    guard let out else { throw Fault(description: "the sound could not be made") }
    return out
}

func draw(_ url: URL, tint: (Int, Int, Int), hertz: Double, seconds: Int = 5, fps: Int = 30, w: Int = 1280, h: Int = 720) async throws {
    try? FileManager.default.removeItem(at: url)
    let wr = try AVAssetWriter(outputURL: url, fileType: .mov), rate = 44_100
    let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 20_000_000]])
    let s = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000])
    let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
    var pcm = AudioStreamBasicDescription(mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked, mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
    var format: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &pcm, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
    wr.add(v); wr.add(s)
    guard wr.startWriting(), let pool = a.pixelBufferPool, let format else { throw wr.error ?? Fault(description: "the writer did not start") }
    wr.startSession(atSourceTime: .zero)
    /// Waits until the writer takes more; a writer that gave up says why instead of hanging.
    func ready(_ i: AVAssetWriterInput) async throws {
        let end = Date().addingTimeInterval(60)
        while !i.isReadyForMoreMediaData {
            guard wr.status == .writing, Date() < end else { throw wr.error ?? Fault(description: "the writer takes no more") }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
    }
    // The sound goes in beside the pictures, not after them: the writer weaves both together and waits for the one that is behind.
    let sound = Task {
        for n in 0..<seconds { try await ready(s); guard s.append(try tone(n, hertz: hertz, rate: rate, format: format)) else { throw wr.error ?? Fault(description: "sound refused") } }
        s.markAsFinished()
    }
    for n in 0..<(seconds * fps) {
        try await ready(v)
        var made: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let b = made else { throw Fault(description: "no picture to draw on") }
        CVPixelBufferLockBaseAddress(b, [])
        let row = CVPixelBufferGetBytesPerRow(b), base = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self)
        arc4random_buf(base, row * h)
        for y in 0..<h { let line = base + y * row; for x in 0..<w {
            let p = line + x * 4, band = ((x + y / 2 + n * 6) / 160) % 4 * 40
            p[0] = UInt8(min(255, tint.2 + band + Int(p[0] >> 3))); p[1] = UInt8(min(255, tint.1 + band + Int(p[1] >> 3))); p[2] = UInt8(min(255, tint.0 + band + Int(p[2] >> 3))); p[3] = 255
        } }
        CVPixelBufferUnlockBaseAddress(b, [])
        guard a.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps))) else { throw wr.error ?? Fault(description: "picture refused") }
    }
    v.markAsFinished(); try await sound.value; await wr.finishWriting()
    guard wr.status == .completed else { throw wr.error ?? Fault(description: "the video was not finished") }
    print("made \(url.lastPathComponent)")
}

guard CommandLine.arguments.count == 2 else { print("swift Tools/make-demo-videos.swift <folder>"); exit(2) }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try await draw(folder.appendingPathComponent("Harbour morning.mov"), tint: (20, 60, 110), hertz: 220)
    try await draw(folder.appendingPathComponent("Birthday dinner.mov"), tint: (110, 50, 30), hertz: 330)
} catch { print("not made: \(error)"); exit(1) }
