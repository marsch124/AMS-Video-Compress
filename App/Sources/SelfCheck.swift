import AVFoundation
import SwiftUI
import VideoCore
import VideoEngine
#if os(macOS)
import AppKit
#endif

// 0.9, his pick 1 of 29 Dec 2026: "Check this Mac". One button in Settings takes an invented 3-second video through the
// whole real path: made smaller, saved in the folder for new files, tagged, commented, copied a second time, removed
// into the 30-day folder and put back. Each step ends as passed, failed (with a plain sentence why) or "not part of
// this run". The real, signed app proves these paths on the real Mac, which no test before a release can do.
//
// What the check must never touch, and how that is made sure:
// - His videos and Photos: it only works on the one video it draws itself. No function of Photos is called.
// - History, "Saved so far", the list of made videos, the queue, the list of removed old videos: those are written by
//   AppModel (`notePast`, `count`, `noteMade`, `jobs`, `noteGone`). The check calls none of them: it calls the functions
//   underneath, in `Library`, which the queue itself calls (`save`, `comment`, `copyOut`, `removeTelling`, `putBack`).
// - `Library.save` notes the video as "being saved" (for a start after the app was closed in the middle): the check takes
//   that note back with `Library.saving(id, nil)`, exactly as the queue does after a save.
// - The 30-day list: `removeTelling` adds the invented old video and `putBack` takes it out again. Its id goes into
//   `AppModel.putBackIDs` at once, so it can never be written down as "went to the Trash" (`noteKeptGone`).

/// One step of the check, and how it ended.
struct CheckStep: Identifiable, Equatable {
    enum Kind { case draw, make, save, tag, comment, second, remove, back, tidy }
    /// `left` = not part of this run (switched off, nothing chosen, or a step before it failed).
    enum State: Equatable { case waits, running, passed, failed, left }
    /// Its number on the page, from 1.
    let id: Int
    let kind: Kind
    var state = State.waits
    /// The grey line: what it will do, what it is doing, or how it ended.
    var line: String

    /// Every file the check makes begins with these words, so he recognises one should it ever be left behind.
    static let prefix = "AMS check"
    /// iPhone and iPad have no Finder, no second copy by folder and no 30-day folder: four steps.
    static var kinds: [Kind] {
        #if os(macOS)
        [.draw, .make, .save, .tag, .comment, .second, .remove, .back, .tidy]
        #else
        [.draw, .make, .save, .tidy]
        #endif
    }
    static func plan() -> [CheckStep] { kinds.enumerated().map { CheckStep(id: $0.offset + 1, kind: $0.element, line: $0.element.plan) } }

    var name: String {
        switch kind {
        case .draw: "Draw an invented video"
        case .make: "Make it smaller"
        case .save:
            #if os(macOS)
            "Save it in the folder for new files"
            #else
            "Save it in Files"
            #endif
        case .tag: "Finder tag “\(Library.compressedTag)”"
        case .comment: "The app’s line as Finder comment"
        case .second: "Second copy"
        case .remove: "Remove an old video"
        case .back: "Put it back"
        case .tidy: "Tidy up"
        }
    }
    var symbol: String {
        switch kind {
        case .draw: "paintbrush.pointed.fill"; case .make: "arrow.down.right.and.arrow.up.left"; case .save: "folder.fill"; case .tag: "tag.fill"; case .comment: "text.bubble.fill"
        case .second: "externaldrive.badge.plus"; case .remove: "trash.fill"; case .back: "arrow.uturn.backward"; case .tidy: "eraser.fill"
        }
    }
    var colour: Color {
        switch kind {
        // (Not gold and not green: on this page gold would say "waits" and green "passed".)
        case .draw: Look.violet; case .make: Look.orange; case .save: Look.brown; case .tag: Look.olive; case .comment: Look.navy
        case .second: Look.indigo; case .remove: Look.plum; case .back: Look.blue; case .tidy: Look.slate
        }
    }
    var word: String { switch state { case .waits: "waits"; case .running: "running"; case .passed: "passed"; case .failed: "failed"; case .left: "not part of this run" } }
}
extension CheckStep.Kind {
    /// What the step will do, before a run.
    var plan: String {
        switch self {
        case .draw: "3 seconds, a small picture, with sound, a date and a place"
        case .make: "In the size Memory. The new one must open, be lighter, and keep date, place and length"
        case .save:
            #if os(macOS)
            "The way the queue saves a new file, as “\(CheckStep.prefix) video Memory”"
            #else
            "In the Files app, in Compress, as “\(CheckStep.prefix) video Memory”"
            #endif
        case .tag: "Set on the new file, then read back"
        case .comment: "Written on the new file, then read back"
        case .second: "Copied to the place for second copies, then compared"
        case .remove: "The invented old video goes the way an old file goes: into the app’s \(Trust.keepDays)-day folder, or the Trash"
        case .back: "Out of the \(Trust.keepDays)-day folder, to where it was"
        case .tidy: "Everything the check made is removed for good"
        }
    }
}

/// Something a step could not do, as the plain sentence for its row.
struct CheckFault: Error { let why: String; init(_ w: String) { why = w } }

/// Every file one run makes outside the app's own temporary folder. The last step removes each of them; the list is also
/// kept on the device, so a run that was cut off (the app was closed in the middle) is cleared away by the next one.
final class CheckBag: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String] = [], marks: [String: (mark: Data, bytes: Int64)] = [:]
    /// `mark` and `bytes`: for a file that may go to the Trash, the note that follows it there, and its weight.
    func add(_ u: URL, mark: Data = Data(), bytes: Int64 = 0) {
        lock.lock(); if !paths.contains(u.path) { paths.append(u.path) }; if !mark.isEmpty { marks[u.path] = (mark, bytes) }; let l = paths; lock.unlock()
        CheckBag.keep(l)
    }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return paths }
    func mark(_ path: String) -> (mark: Data, bytes: Int64)? { lock.lock(); defer { lock.unlock() }; return marks[path] }
    /// (Tests and pictures keep nothing.)
    static func keep(_ l: [String]) {
        guard !LaunchArg.has("-demo") else { return }
        if l.isEmpty { UserDefaults.standard.removeObject(forKey: "checkLeft") } else { UserDefaults.standard.set(l, forKey: "checkLeft") }
    }
    static func left() -> [String] { LaunchArg.has("-demo") ? [] : UserDefaults.standard.stringArray(forKey: "checkLeft") ?? [] }
}

/// The folders the check writes into, open from the first step to the last: the Mac lets the app into a chosen
/// folder only between these two calls.
private final class Doors {
    private var held: [URL] = []
    func open(_ u: URL?) { if let u, u.startAccessingSecurityScopedResource() { held.append(u) } }
    func close() { held.forEach { $0.stopAccessingSecurityScopedResource() }; held = [] }
}
/// Something went wrong on another thread.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock(); private var on = false
    func set() { lock.lock(); on = true; lock.unlock() }
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return on }
}
/// Closed by whoever comes first, the work or the clock. True for the one that closed it.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock(); private var shut = false
    func close() -> Bool { lock.lock(); defer { lock.unlock() }; if shut { return false }; shut = true; return true }
}

/// The run itself. One for the whole app: a run goes on, and tidies up, when its page is closed in the middle.
@MainActor @Observable
final class SelfCheck {
    static let shared = SelfCheck()
    private(set) var steps = CheckStep.plan()
    private(set) var running = false
    /// When the last run since the app was opened ended; nil = none yet, or one is running.
    private(set) var ended: Date?
    /// `-run` (tests): each step is also printed, one line beginning with "CHECK".
    @ObservationIgnored private var loud = false
    /// No step may hold the page for longer: a disk that does not answer is left behind, and the step fails.
    nonisolated static let limit = 60.0
    nonisolated static let slow = "It took longer than a minute, so the check went on without it"

    var passed: Int { steps.filter { $0.state == .passed }.count }
    var failed: Int { steps.filter { $0.state == .failed }.count }
    var left: Int { steps.filter { $0.state == .left }.count }
    /// "All 9 steps passed" or "2 of 9 steps failed": of the steps that were part of the run.
    var summary: String {
        let n = passed + failed
        return failed == 0 ? "All \(n) steps passed" : "\(failed) of \(n) \(n == 1 ? "step" : "steps") failed"
    }
    /// The short line for the row in Settings: "All passed · 29 Dec 2026".
    private func short(_ day: Date) -> String { (failed == 0 ? "All passed" : "\(failed) \(failed == 1 ? "step" : "steps") failed") + " · " + day.formatted(.dateTime.day().month(.abbreviated).year()) }
    /// The whole result as plain words, to paste into a message.
    var text: String {
        var l = ["AMS Video Compress \(Library.versionWord) · \(Library.deviceWord) · Check this \(Library.deviceWord)"]
        if let ended { l.append("\(summary) · \(SelfCheck.when(ended))" + (left > 0 ? " · \(left) not part of this run" : "")) }
        for s in steps { l.append("\(s.id). \(s.name): \(s.state == .left ? s.line : s.word + " · " + s.line)") }
        return l.joined(separator: "\n")
    }
    nonisolated static func when(_ d: Date) -> String { d.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()) }

    func run(_ app: AppModel, loud: Bool = false) {
        guard !running else { return }
        running = true; ended = nil; steps = CheckStep.plan(); self.loud = loud
        Task {
            await go(app)
            let day = Date(); ended = day; running = false
            if !AppModel.isDemo { UserDefaults.standard.set(short(day), forKey: "lastCheck") }
            if loud { print("CHECK done: \(summary)" + (left > 0 ? " · \(left) not part of this run" : "")); fflush(stdout) }
        }
    }

    // MARK: The rows

    private func begin(_ k: CheckStep.Kind, _ doing: String) { guard let i = steps.firstIndex(where: { $0.kind == k }) else { return }; steps[i].state = .running; steps[i].line = doing }
    private func end(_ k: CheckStep.Kind, _ state: CheckStep.State, _ line: String) {
        guard let i = steps.firstIndex(where: { $0.kind == k }) else { return }
        steps[i].state = state; steps[i].line = state == .left ? "Not part of this run: " + line : line
        let s = steps[i]
        // A failed step is also written into the diary of quiet failures (as a sentence without its full stop).
        if state == .failed { Library.say("Check this \(Library.deviceWord): “\(s.name)” failed: \(line.hasSuffix(".") ? String(line.dropLast()) : line)") }
        if loud { print("CHECK \(s.id) \(s.word): \(s.name) · \(line)"); fflush(stdout) }
    }
    private func end(_ k: CheckStep.Kind, _ ok: Bool, _ line: String) { end(k, ok ? .passed : .failed, line) }

    // MARK: One run

    private func go(_ app: AppModel) async {
        let fm = FileManager.default, bag = CheckBag(), doors = Doors()
        let tmpOld = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov"), tmpNew = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        // The folders the check writes into stay open for the whole run.
        let folder = try? Library.newFolder()
        doors.open(folder)
        #if os(macOS)
        let second = Library.secondFolder()
        doors.open(second)
        // The switches as they stand in Settings when the run begins.
        let tagOn = app.tagNew, commentOn = app.commentNew, keepOn = app.keepOld
        let keptBefore = Set(Library.keptList().map(\.id))
        #else
        let tagOn = false
        #endif
        // What an earlier run left behind when the app was closed in the middle of it.
        if !CheckBag.left().isEmpty { await Task.detached { SelfCheck.clearLeft() }.value; refresh(app) }

        // 1. The invented video.
        begin(.draw, "Drawing 3 seconds with sound, a date and a place")
        var old: Int64?   // its weight; nil = there is none
        switch await SelfCheck.within(SelfCheck.limit, { await SelfCheck.attempt { try await SelfCheck.draw(to: tmpOld) } }) {
        case .success(let b)?: old = b; end(.draw, true, "3 seconds · \(Words.size(b)) · with sound, a date and a place")
        case .failure(let e)?: end(.draw, false, SelfCheck.words(e))
        case nil: end(.draw, false, SelfCheck.slow)
        }

        // 2. Smaller, with the real engine, and judged the way the queue judges a new video.
        var new: Int64?
        if let old {
            begin(.make, "Making it smaller in the size Memory")
            let h = Handle()
            switch await SelfCheck.within(SelfCheck.limit * 1.5, { await SelfCheck.attempt { try await SelfCheck.make(tmpOld, old, to: tmpNew, h) } }) {
            case .success(let r)?: new = r.bytes; end(.make, true, r.line)
            case .failure(let e)?: end(.make, false, SelfCheck.words(e))
            case nil: h.stop(); end(.make, false, SelfCheck.slow)
            }
        } else { end(.make, .left, "the invented video could not be drawn") }

        // 3. Saved the way the queue saves a new file. (Never "beside the old video": the old one lies in the app's own temporary folder.)
        var made: Place?
        let oldPlace = Place.file(bookmark: Library.bookmark(tmpOld), path: tmpOld.path)
        var job = Job(run: UUID(), clips: [Clip(id: "file:" + tmpOld.path, place: oldPlace)], name: "\(CheckStep.prefix) video \(SizeChoice.memory.word)", tags: [], choice: .memory, limitMB: 500, oldBytes: old ?? 0, planBytes: new ?? 0)
        if let new {
            job.newBytes = new
            begin(.save, "Saving it" + (folder.map { " in “\($0.lastPathComponent)”" } ?? ""))
            let j = job
            // (Saved after the minute was over: cleared away when it arrives.)
            let r = await SelfCheck.within(SelfCheck.limit, late: { r in if let p = r.place { SelfCheck.clear(p) } }) { await SelfCheck.save(tmpNew, j, tag: tagOn, bag) }
            made = r?.place
            end(.save, r?.ok ?? false, r?.line ?? SelfCheck.slow)
        } else { end(.save, .left, old == nil ? "the invented video could not be drawn" : "no new video was made") }
        let saved = steps.first { $0.kind == .save }?.state == .passed

        #if os(macOS)
        // 4. The Finder tag, read back from the file.
        if !tagOn { end(.tag, .left, "switched off in Settings") }
        else if let made, saved {
            begin(.tag, "Reading the tag of the new file")
            let ok = await SelfCheck.within(SelfCheck.limit) { SelfCheck.hasTag(made) }
            end(.tag, ok ?? false, ok == nil ? SelfCheck.slow : ok == true ? "The new file carries the tag “\(Library.compressedTag)”" : "The tag is not on the new file. Its folder or disk may not take Finder tags.")
        } else { end(.tag, .left, "the new video was not saved") }

        // 5. The Finder comment: only when the setting is on, since the Mac may then ask its one question.
        if !commentOn { end(.comment, .left, "switched off in Settings") }
        else if let made, saved, let old, let new {
            begin(.comment, AppModel.isDemo ? "Writing the app’s line into the new file" : "Giving the app’s line to the Finder. The Mac may ask once whether the app may")
            let line = Words.comment(SizeChoice.memory.word, old: old, new: new, day: Date())
            let r = await SelfCheck.within(SelfCheck.limit) { await SelfCheck.comment(made, line) }
            end(.comment, r?.ok ?? false, r?.line ?? SelfCheck.slow)
        } else { end(.comment, .left, "the new video was not saved") }

        // 6. The second copy: only when a place for it is chosen and can be reached now.
        if let name = Library.secondName() {
            if let made, saved {
                if let second {
                    begin(.second, "Copying it to “\(name)”")
                    let n = job.name
                    let r = await SelfCheck.within(SelfCheck.limit, late: { r in if let u = r.copy { try? FileManager.default.removeItem(at: u) } }) { await SelfCheck.second(made, name: n, to: second, label: name, bag) }
                    end(.second, r?.ok ?? false, r?.line ?? SelfCheck.slow)
                } else { end(.second, .left, "“\(Library.secondDisk() ?? name)” is not connected now") }
            } else { end(.second, .left, "the new video was not saved") }
        } else { end(.second, .left, "no second copy is chosen in Settings") }

        // 7. An old file is removed the way the app removes one: the invented old video is laid into the folder for new files
        // first, then goes through the app's own removal, with the 30-day keeping as the setting says.
        var kept: KeptOld?, oldHome: URL?
        if let made, saved, let old, let new, let folder {
            begin(.remove, "Removing the invented old video the way the app removes an old file")
            let r = await SelfCheck.within(SelfCheck.limit, late: { r in if let u = r.home { SelfCheck.clearOld(u, r.mark) } }) { await SelfCheck.remove(tmpOld, old, in: folder, new: made, new, keep: keepOn, bag) }
            kept = r?.kept; oldHome = r?.home
            // Never written down as "went to the Trash" when it leaves the 30-day list again.
            if let k = r?.kept { app.putBackIDs.insert(k.id) }
            end(.remove, r?.ok ?? false, r?.line ?? SelfCheck.slow)
        } else { end(.remove, .left, folder == nil ? "the folder for new files is not there" : "the new video was not saved") }

        // 8. Back out of the 30-day folder, with the app's own "Put back".
        if let k = kept, let home = oldHome, let old {
            begin(.back, "Putting it back where it was")
            let r = await SelfCheck.within(SelfCheck.limit, late: { r in if let u = r.at { try? FileManager.default.removeItem(at: u) } }) { SelfCheck.back(k, home: home, old, bag) }
            end(.back, r?.ok ?? false, r?.line ?? SelfCheck.slow)
        } else if steps.first(where: { $0.kind == .remove })?.state == .passed { end(.back, .left, "the old video went to the Trash, not into the \(Trust.keepDays)-day folder") }
        else { end(.back, .left, "no old video was removed") }
        #endif

        // The last step always runs: every file the check made is removed for good.
        begin(.tidy, "Removing everything the check made")
        let id = job.id
        #if os(macOS)
        let mine = kept
        #else
        let mine: KeptOld? = nil
        #endif
        let stuck = await SelfCheck.within(SelfCheck.limit) { SelfCheck.tidy(bag, tmp: [tmpOld, tmpNew], job: id, kept: mine) }
        refresh(app)
        // Should the Mac have looked through that folder in these seconds: the two invented videos leave the list of videos again.
        if let made { app.forget([made]) }
        #if os(macOS)
        if let oldHome { app.forget([.file(bookmark: Data(), path: oldHome.path)]) }
        #endif
        if var stuck {
            #if os(macOS)
            // The 30-day list must be as it was: nothing of the check may still be named in it.
            if Library.keptList().contains(where: { !keptBefore.contains($0.id) && $0.name.hasPrefix(CheckStep.prefix) }) { stuck.left.append("The invented old video is still in the \(Trust.keepDays)-day list: remove it under Settings › Removed old videos.") }
            let list = " The \(Trust.keepDays)-day list is as it was."
            #else
            let list = ""
            #endif
            if stuck.left.isEmpty { end(.tidy, true, (stuck.removed == 0 ? "The check left nothing behind." : "\(stuck.removed) \(stuck.removed == 1 ? "file" : "files") removed for good: nothing of the check is left.") + list) }
            else { end(.tidy, false, stuck.left.joined(separator: " ")) }
        } else { end(.tidy, false, SelfCheck.slow) }
        doors.close()
    }
    /// The 30-day list of the app is read anew (Mac), so its page and its row in Settings show what is really there.
    private func refresh(_ app: AppModel) {
        #if os(macOS)
        app.refreshKept()
        #endif
    }

    // MARK: Small tools

    /// The answer of `work`, or nil when it takes longer than `seconds`. The work is left behind, never waited for;
    /// what it still makes when it ends at last is given to `late`, to be cleared away.
    nonisolated private static func within<T: Sendable>(_ seconds: Double, late: @escaping @Sendable (T) -> Void = { _ in }, _ work: @escaping @Sendable () async -> T) async -> T? {
        let gate = Gate(), (s, c) = AsyncStream<T?>.makeStream()
        Task.detached(priority: .userInitiated) { let v = await work(); if gate.close() { c.yield(v); c.finish() } else { late(v) } }
        let clock = Task.detached { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled, gate.close() { c.yield(nil); c.finish() } }
        defer { clock.cancel() }
        for await x in s { return x }
        return nil
    }
    nonisolated private static func attempt<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, Error> { do { return .success(try await work()) } catch { return .failure(error) } }
    /// An error as the plain sentence for a row.
    nonisolated static func words(_ e: Error) -> String {
        switch e {
        case let f as CheckFault: return f.why
        case EngineError.refused(let r): return r.words
        case EngineError.notSmaller: return Refusal.alreadySmall.words
        case EngineError.noPicture: return Refusal.unreadable.words
        case EngineError.broken(let s): return s
        case EngineError.stopped, EngineError.interrupted: return "The making was stopped."
        default: return (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
        }
    }
    nonisolated private static func weight(_ u: URL) -> Int64 { ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0 }
    nonisolated private static func there(_ u: URL) -> Bool { FileManager.default.fileExists(atPath: u.path) }

    // MARK: 1. Drawing

    /// The day and the place of the invented video (a lake in the mountains), written into it the way a camera does.
    nonisolated static let day = Date(timeIntervalSince1970: 1_752_499_920)   // 14 Jul 2025, 13:32 UTC
    /// Draws the invented video: 3 seconds of coloured noise (so there is weight to lose), a quiet tone that is never
    /// played, a date and a place. Its file gets the same day, which the saved new video must show too. Gives its weight.
    nonisolated static func draw(to url: URL) async throws -> Int64 {
        let w = 640, h = 360, fps = 30, seconds = 3, rate = 44_100.0
        try? FileManager.default.removeItem(at: url)
        let wr = try AVAssetWriter(outputURL: url, fileType: .mov)
        func item(_ id: AVMetadataIdentifier, _ v: String) -> AVMetadataItem { let m = AVMutableMetadataItem(); m.identifier = id; m.value = v as NSString; m.dataType = kCMMetadataBaseDataType_UTF8 as String; return m }
        wr.metadata = [item(.quickTimeMetadataCreationDate, "2025-07-14T15:32:00+0200"), item(.quickTimeMetadataLocationISO6709, "+39.0968-120.0324/")]
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000]])
        nonisolated(unsafe) let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h])
        nonisolated(unsafe) let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000])
        guard wr.canAdd(picture), wr.canAdd(sound) else { throw CheckFault("This \(Library.deviceWord) could not begin a video file.") }
        wr.add(picture); wr.add(sound)
        guard wr.startWriting() else { throw CheckFault("The invented video could not be written: \(wr.error?.localizedDescription ?? "no reason given").") }
        wr.startSession(atSourceTime: .zero)
        // Each track is fed when the writer asks for it, and both at the same time: the writer lays picture and sound side by
        // side and holds one back until the other has caught up (fed in turn by hand, it stood still in the middle).
        // (A writer that never asks again is ended by the time limit of the step.)
        let line = DispatchQueue(label: "com.schabbauer.AMSVideoCompress.check-draw"), chunk = Int(rate) / 3, fault = Flag()
        async let pictures: Void = feed(picture, count: seconds * fps, on: line, fault) { n in
            var b: CVPixelBuffer?
            guard let pool = frames.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b) == kCVReturnSuccess, let b else { return false }
            CVPixelBufferLockBaseAddress(b, []); if let p = CVPixelBufferGetBaseAddress(b) { arc4random_buf(p, CVPixelBufferGetBytesPerRow(b) * h) }; CVPixelBufferUnlockBaseAddress(b, [])
            return frames.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(fps)))
        }
        async let sounds: Void = feed(sound, count: seconds * 3, on: line, fault) { n in tone(from: n * chunk, count: chunk, rate: rate).map(sound.append) ?? false }
        _ = await (pictures, sounds)
        guard !fault.isSet else { wr.cancelWriting(); throw CheckFault("The invented video could not be written: \(wr.error?.localizedDescription ?? "the writer took no more pictures or sound").") }
        await wr.finishWriting()
        guard wr.status == .completed else { throw CheckFault("The invented video could not be written: \(wr.error?.localizedDescription ?? "no reason given").") }
        try? FileManager.default.setAttributes([.creationDate: day, .modificationDate: day], ofItemAtPath: url.path)
        let bytes = weight(url)
        guard bytes > 0 else { throw CheckFault("The invented video is empty.") }
        return bytes
    }
    /// Gives one track its pieces (`one`: piece number n, false = it could not be given) whenever the writer is ready for more.
    nonisolated private static func feed(_ i: AVAssetWriterInput, count: Int, on line: DispatchQueue, _ fault: Flag, _ one: @escaping @Sendable (Int) -> Bool) async {
        nonisolated(unsafe) let i = i
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            var n = 0, over = false
            i.requestMediaDataWhenReady(on: line) {
                while !over, i.isReadyForMoreMediaData {
                    if n < count, one(n) { n += 1; continue }
                    if n < count { fault.set() }
                    over = true; i.markAsFinished(); c.resume()
                }
            }
        }
    }
    /// A piece of a quiet tone, as sound a video file takes.
    nonisolated private static func tone(from: Int, count: Int, rate: Double) -> CMSampleBuffer? {
        var d = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var f: CMAudioFormatDescription?
        guard CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f) == noErr, let f else { return nil }
        let samples = (0..<count).map { Int16(sin(Double(from + $0) * 2 * .pi * 440 / rate) * 2500) }, size = count * 2
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: size, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block else { return nil }
        guard samples.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: size) }) == noErr else { return nil }
        var out: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: f, sampleCount: count, presentationTimeStamp: CMTime(value: CMTimeValue(from), timescale: CMTimeScale(rate)), packetDescriptions: nil, sampleBufferOut: &out) == noErr else { return nil }
        return out
    }

    // MARK: 2. Making it smaller

    /// The real engine, and then what the queue reads from a new video (AppModel.work): it opens from beginning to end,
    /// it is lighter, and it kept date, place and length of the old one.
    nonisolated static func make(_ old: URL, _ oldBytes: Int64, to out: URL, _ h: Handle) async throws -> (bytes: Int64, line: String) {
        let was = AVURLAsset(url: old)
        let bytes = try await Compressor.make([Piece(asset: was)], choice: .memory, limitMB: 500, oldBytes: oldBytes, out: out, handle: h) { _ in }
        let new = AVURLAsset(url: out), long = (try? await was.load(.duration).seconds) ?? 3
        guard await Compressor.opens(new, seconds: long, sound: true) else { throw CheckFault("\(Words.size(oldBytes)) became \(Words.size(bytes)), but the new video does not open from beginning to end.") }
        guard bytes < oldBytes else { throw CheckFault("The new video is not lighter: \(Words.size(oldBytes)) became \(Words.size(bytes)).") }
        let kept = await Compressor.kept(old: was, new: new, seconds: long)
        // (The invented video has a date and a place: "the old one has none" would be a fault too.)
        guard kept.date == true, kept.place == true, kept.length else { throw CheckFault("\(Words.size(oldBytes)) became \(Words.size(bytes)), but: \(Trust.line(kept)).") }
        return (bytes, "\(Words.size(oldBytes)) became \(Words.size(bytes)) · it opens from beginning to end · date, place and length kept")
    }

    // MARK: 3. Saving

    /// `Library.save` is what the queue calls for every new video. Then the saved file is looked at: it is there, with
    /// its weight, it opens, and it shows the day of its old video.
    nonisolated static func save(_ new: URL, _ job: Job, tag: Bool, _ bag: CheckBag) async -> (place: Place?, ok: Bool, line: String) {
        var made: Place?
        do {
            let folder = try Library.newFolder()
            guard Library.hasRoom(for: job.planBytes) else { throw CheckFault("There is not enough free space.") }
            let (p, _) = try await Library.save(new, job: job, way: Library.SaveWay(beside: false, tag: tag))
            made = p
            // The note "being saved" is taken back at once, as the queue does: nothing of the check stays in the app's notes.
            Library.saving(job.id, nil)
            guard case .file(let b, let path) = p else { throw CheckFault("The new video was not saved as a file.") }
            bag.add(Library.url(b, path: path))
            let name = (path as NSString).lastPathComponent
            #if os(macOS)
            let place = "In “\(folder.lastPathComponent)” as “\(name)”"
            #else
            _ = folder
            let place = "In the Files app, in Compress, as “\(name)”"
            #endif
            guard Library.exists(p) else { throw CheckFault("The new video is not where it was saved.") }
            let bytes = Library.bytes(p)
            guard bytes == job.newBytes else { throw CheckFault("\(place), but with \(Words.size(bytes)) where it should have \(Words.size(job.newBytes)).") }
            let v = try await Library.open(p)
            guard await Compressor.opens(v.asset, seconds: 3, sound: true) else { throw CheckFault("\(place), but it does not open from beginning to end.") }
            guard Library.keptWhereSaved(p, old: job.clips[0].place).date == true else { throw CheckFault("\(place), but it does not show the day of its old video.") }
            return (p, true, "\(place) · \(Words.size(bytes)) · it opens · it shows the day of its old video")
        } catch { Library.saving(job.id, nil); return (made, false, words(error)) }
    }
    /// A video of the check that arrived after its step was given up: removed for good.
    nonisolated static func clear(_ p: Place) {
        guard case .file(let b, let path) = p else { return }
        let u = Library.url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        if u.lastPathComponent.hasPrefix(CheckStep.prefix) { try? FileManager.default.removeItem(at: u) }
    }

    #if os(macOS)
    // MARK: 4 and 5. Finder tag and Finder comment

    /// Read from the file anew (a file remembers its first answer).
    nonisolated static func hasTag(_ p: Place) -> Bool {
        guard case .file(let b, let path) = p else { return false }
        let u = Library.url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        return ((try? URL(fileURLWithPath: u.path).resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []).contains(Library.compressedTag)
    }
    /// The comment is written by `Library.comment`, as for every new file, and read back the two ways it is written:
    /// the line in the file itself (Spotlight finds it), and what the Finder shows in Get Info.
    nonisolated static func comment(_ made: Place, _ line: String) async -> (ok: Bool, line: String) {
        guard case .file(let b, let path) = made else { return (false, "The new video is not a file.") }
        Library.comment(made, line)
        let u = Library.url(b, path: path); let held = u.startAccessingSecurityScopedResource(); defer { if held { u.stopAccessingSecurityScopedResource() } }
        guard written(u.path) == line else { return (false, "The line could not be written into the new file. Its folder or disk may not take such notes.") }
        // Tests and pictures never ask the Finder (`Library.comment` does not either).
        if LaunchArg.has("-demo") { return (true, "“\(line)” is written in the new file. The Finder is not asked in a test run") }
        let inFile = "The line is written in the file all the same."
        // The Mac may be asking its one question right now: waited for up to 40 seconds. Once the app may, the Finder
        // gets a few seconds to take the line (`Library.comment` hands it over away from the screen).
        let until = Date().addingTimeInterval(40)
        var since: Date?, deaf = 0
        while Date() < until {
            switch finderMay() {
            case 0:
                if since == nil { since = Date() }
                let shown = await finderShows(u.path)
                if shown == line { return (true, "Get Info shows “\(line)”, and the line is written in the file") }
                if shown == nil { deaf += 1 }
                if deaf > 1 { return (false, "The Finder does not answer, so the comment could not be read back. \(inFile)") }
                if let since, Date().timeIntervalSince(since) > 12 { return (false, "The Finder did not take the line, so Get Info shows no comment. \(inFile)") }
            case -1743: return (false, "The Mac does not let the app tell the Finder, so Get Info shows no comment. To allow it: System Settings › Privacy & Security › Automation › AMS Video Compress › Finder. \(inFile)")
            case -1744: break   // not asked yet, or the question is on the screen
            default: return (false, "The Finder cannot be asked now, so Get Info shows no comment. \(inFile)")
            }
            try? await Task.sleep(for: .milliseconds(700))
        }
        return (false, "The Mac’s question whether the app may tell the Finder was not answered in time. Answer it, then run the check again. \(inFile)")
    }
    /// The line in the file itself.
    nonisolated private static func written(_ path: String) -> String? {
        let name = "com.apple.metadata:kMDItemFinderComment", n = getxattr(path, name, nil, 0, 0, 0)
        guard n > 0 else { return nil }
        var d = Data(count: n)
        guard d.withUnsafeMutableBytes({ getxattr(path, name, $0.baseAddress, n, 0, 0) }) == n else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? String
    }
    /// May the app tell the Finder? 0 = yes; -1744 = the Mac has not asked yet, or its question is open; -1743 = no.
    /// Only looked up, never asked from here: the question itself comes from `Library.comment`, as in a real run.
    nonisolated private static func finderMay() -> Int {
        let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        return Int(AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, false))
    }
    /// What the Finder itself gives as the comment of a file; nil when it did not answer.
    @MainActor private static func finderShows(_ path: String) -> String? {
        let quoted = "\"" + path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        var e: NSDictionary?
        let r = NSAppleScript(source: "with timeout of 5 seconds\ntell application \"Finder\" to get comment of (POSIX file \(quoted) as alias)\nend timeout")?.executeAndReturnError(&e)
        return e == nil ? r?.stringValue ?? "" : nil
    }

    // MARK: 6. Second copy

    /// `Library.copyOut` is what makes every second copy. Then the copy is compared with the new video: the same weight,
    /// and the same content from beginning to end (`Library.isOtherCopy`, the app's own comparison).
    nonisolated static func second(_ made: Place, name: String, to folder: URL, label: String, _ bag: CheckBag) async -> (copy: URL?, ok: Bool, line: String) {
        var copy: URL?
        do {
            let u = try await Library.copyOut(made, name: name, to: folder, label: label)
            copy = u; bag.add(u)
            let place = "In “\(label)” as “\(u.lastPathComponent)”", a = Library.bytes(made), b = weight(u)
            guard b > 0, a == b else { throw CheckFault("\(place), but with \(Words.size(b)) where the new video has \(Words.size(a)).") }
            guard await Library.isOtherCopy(made, .file(bookmark: Library.bookmark(u), path: u.path)) else { throw CheckFault("\(place), but it is not the same as the new video from beginning to end.") }
            return (u, true, "\(place) · \(Words.size(b)) · the same as the new video from beginning to end")
        } catch { return (copy, false, words(error)) }
    }

    // MARK: 7 and 8. Removing an old file, and putting it back

    /// The invented old video is laid into the folder for new files, then removed by `Library.removeTelling`: the function
    /// under the card "Remove the old videos?". First the new video is looked at, as the card does before an old one goes.
    /// `home`: where the old video lay; `mark`: the note that follows it into the Trash, for the tidying up.
    nonisolated static func remove(_ tmp: URL, _ bytes: Int64, in folder: URL, new: Place, _ newBytes: Int64, keep: Bool, _ bag: CheckBag) async -> (home: URL?, mark: Data, kept: KeptOld?, ok: Bool, line: String) {
        let fm = FileManager.default
        var home: URL?, mark = Data()
        do {
            guard Library.exists(new), Library.bytes(new) == newBytes else { throw CheckFault("The new video is not where it was saved, so nothing was removed.") }
            // The same second look the card takes since 0.9: the new video is opened and five pictures of it are drawn.
            guard await Library.opensNow(new) != false else { throw CheckFault("The new video could not be opened just now, so nothing was removed.") }
            let free = Words.freeName("\(CheckStep.prefix) old video") { fm.fileExists(atPath: folder.appendingPathComponent($0 + ".mov").path) }
            let u = folder.appendingPathComponent(free + ".mov")
            do { try fm.copyItem(at: tmp, to: u) } catch { throw CheckFault("The invented old video could not be laid into “\(folder.lastPathComponent)”: \(error.localizedDescription)") }
            mark = Library.bookmark(u); home = u; bag.add(u, mark: mark, bytes: bytes)
            let before = Set(Library.keptList().map(\.id))
            let took = await Library.removeTelling([.file(bookmark: mark, path: u.path)], keep: keep)
            guard let t = took.first else { throw CheckFault("The old video could not be removed: neither the app’s \(Trust.keepDays)-day folder nor the Trash took it.") }
            guard !there(u) else { throw CheckFault("The app says the old video is removed, but it still lies in “\(folder.lastPathComponent)”.") }
            if t.kept {
                guard let k = Library.keptList().first(where: { !before.contains($0.id) && $0.name == u.lastPathComponent }) else { throw CheckFault("The old video left its folder, but the \(Trust.keepDays)-day list does not know it.") }
                let at = Library.keptPlace(k)
                guard there(at), weight(at) == bytes, k.bytes == bytes else { return (u, mark, k, false, "The old video is in the \(Trust.keepDays)-day list, but its file is not whole in the app’s folder.") }
                return (u, mark, k, true, "It waits in the app’s \(Trust.keepDays)-day folder · \(Words.size(bytes)), as before · the list knows where it was")
            }
            let why = keep ? "the folder for new files is on another disk than the app’s \(Trust.keepDays)-day folder" : "“Keep old files \(Trust.keepDays) days” is off in Settings"
            guard let now = trashed(u, mark, bytes) else { return (u, mark, nil, true, "It went to the Trash, since \(why)") }
            return (u, mark, nil, weight(now) == bytes, weight(now) == bytes ? "It went to the Trash, since \(why) · \(Words.size(bytes)), as before" : "It went to the Trash, but not with its whole weight.")
        } catch { return (home, mark, nil, false, words(error)) }
    }
    /// Where a trashed file lies now: its note follows it; else it is looked for in the Trash of its disk by name and weight.
    nonisolated private static func trashed(_ home: URL, _ mark: Data, _ bytes: Int64) -> URL? {
        let fm = FileManager.default
        if !mark.isEmpty {
            let now = Library.url(mark, path: home.path); let held = now.startAccessingSecurityScopedResource(); defer { if held { now.stopAccessingSecurityScopedResource() } }
            if now.path != home.path, there(now), Library.inTrash(now) { return now }
        }
        guard let trash = try? fm.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: home, create: false) else { return nil }
        let stem = home.deletingPathExtension().lastPathComponent
        return ((try? fm.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.hasPrefix(stem) && $0.hasSuffix(".mov") }.map { trash.appendingPathComponent($0) }.first { bytes == 0 || weight($0) == bytes }
    }
    /// `Library.putBack` is what the button "Put back" calls. Then: it lies where it was, with its weight, and the list let it go.
    nonisolated static func back(_ k: KeptOld, home: URL, _ bytes: Int64, _ bag: CheckBag) -> (at: URL?, ok: Bool, line: String) {
        do {
            let u = try Library.putBack(k)
            bag.add(u)
            guard u.resolvingSymlinksInPath().path == home.resolvingSymlinksInPath().path else { return (u, false, "Its old folder could not be used: it was put into “\(u.deletingLastPathComponent().lastPathComponent)” as “\(u.lastPathComponent)”.") }
            guard there(u), weight(u) == bytes else { return (u, false, "It is back in “\(u.deletingLastPathComponent().lastPathComponent)”, but not with its whole weight.") }
            guard !Library.keptList().contains(where: { $0.id == k.id }) else { return (u, false, "It is back in its folder, but the \(Trust.keepDays)-day list still names it.") }
            return (u, true, "Back in “\(u.deletingLastPathComponent().lastPathComponent)” as “\(u.lastPathComponent)” · \(Words.size(bytes)), as before · the list let it go")
        } catch { return (nil, false, words(error)) }
    }
    /// An old video of the check that was removed after its step was given up: cleared away wherever it went.
    nonisolated static func clearOld(_ home: URL, _ mark: Data) {
        let fm = FileManager.default
        try? fm.removeItem(at: home)
        for k in Library.keptList() where k.name.hasPrefix(CheckStep.prefix) && URL(fileURLWithPath: k.from).resolvingSymlinksInPath().path == home.resolvingSymlinksInPath().path { try? fm.removeItem(at: Library.keptPlace(k).deletingLastPathComponent()) }
        _ = Library.sweepKept()
        if let t = trashed(home, mark, 0) { let held = t.startAccessingSecurityScopedResource(); try? fm.removeItem(at: t); if held { t.stopAccessingSecurityScopedResource() } }
    }
    #endif

    // MARK: 9. Tidying up

    /// Removes every file of the run for good, wherever it is now: in its folder, in the 30-day folder, or in the Trash.
    /// `left`: a sentence for each file that could not be removed, with where it lies.
    nonisolated static func tidy(_ bag: CheckBag, tmp: [URL], job: UUID, kept: KeptOld?) -> (removed: Int, left: [String]) {
        let fm = FileManager.default
        var removed = 0, left: [String] = []
        for u in tmp { try? fm.removeItem(at: u) }
        Library.saving(job, nil)
        #if os(macOS)
        // Still in the 30-day folder (it was not put back): its own small folder goes, and the app's sweep takes it off the list.
        if let k = kept {
            let room = Library.keptPlace(k).deletingLastPathComponent()
            if there(room) { if (try? fm.removeItem(at: room)) != nil { removed += 1 } else { left.append("“\(k.name)” is left in the app’s \(Trust.keepDays)-day folder: remove it under Settings › Removed old videos.") } }
        }
        #endif
        for p in bag.all {
            let u = URL(fileURLWithPath: p)
            // Only what the check named itself is ever removed.
            guard u.lastPathComponent.hasPrefix(CheckStep.prefix) else { continue }
            if there(u) { if (try? fm.removeItem(at: u)) != nil { removed += 1 } else { left.append("“\(u.lastPathComponent)” could not be removed: it is left in “\(u.deletingLastPathComponent().lastPathComponent)”.") }; continue }
            #if os(macOS)
            // Not in its folder, not in the 30-day folder: it went to the Trash, and is removed from there where the Mac allows it.
            if let m = bag.mark(p), let t = trashed(u, m.mark, m.bytes) {
                let held = t.startAccessingSecurityScopedResource(); defer { if held { t.stopAccessingSecurityScopedResource() } }
                if (try? fm.removeItem(at: t)) != nil { removed += 1 } else { left.append("“\(t.lastPathComponent)” is left in the Trash: the Mac does not let the app take it out. It is the invented video and can go.") }
            }
            #endif
        }
        if left.isEmpty { CheckBag.keep([]) }
        return (removed, left)
    }
    /// At the start of the app (second reviewer): a check that was cut off by closing the app is cleared up now, away from
    /// the screen, not only when the check is run the next time. Before, its invented videos could stay in the folder for
    /// new files and in the 30-day list.
    @MainActor static func tidyAtStart(_ app: AppModel) {
        guard !CheckBag.left().isEmpty else { return }
        Task {
            await Task.detached(priority: .utility) {
                // (The folders must be open for this, as they are during a check: otherwise nothing can be removed in them.)
                var doors = [try? Library.newFolder()]
                #if os(macOS)
                doors.append(Library.secondFolder())
                #endif
                let held = doors.compactMap { $0 }.filter { $0.startAccessingSecurityScopedResource() }
                SelfCheck.clearLeft()
                held.forEach { $0.stopAccessingSecurityScopedResource() }
            }.value
            app.refreshKept()
        }
    }
    /// At the start of a run: what an earlier run left when the app was closed in the middle of it.
    nonisolated static func clearLeft() {
        let fm = FileManager.default, left = CheckBag.left()
        for p in left where (p as NSString).lastPathComponent.hasPrefix(CheckStep.prefix) { try? fm.removeItem(atPath: p) }
        #if os(macOS)
        let homes = Set(left.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path })
        for k in Library.keptList() where k.name.hasPrefix(CheckStep.prefix) && homes.contains(URL(fileURLWithPath: k.from).resolvingSymlinksInPath().path) { try? fm.removeItem(at: Library.keptPlace(k).deletingLastPathComponent()) }
        #endif
        // What is still there (the folder could not be written, or its disk is away) stays on the list for the next time.
        CheckBag.keep(left.filter { p in fm.fileExists(atPath: p) || !fm.fileExists(atPath: (p as NSString).deletingLastPathComponent) })
    }
}

/// Settings › Check this Mac.
struct CheckSheet: View {
    /// What the last check found, for the row in Settings; nil = never run.
    static var last: String? { UserDefaults.standard.string(forKey: "lastCheck") }
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var copied = false
    private var check: SelfCheck { .shared }
    var body: some View {
        // One button leads: "Run the check" before and during a run, Done after it.
        let done = check.ended != nil && !check.running
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Text("Check this \(Library.deviceWord)").font(Look.title).lineLimit(1); Spacer(minLength: 4)
                Button { dismiss() } label: { SymbolLabel("Done", "checkmark") }.buttonStyle(Pill(colour: Look.act, soft: !done)).keyboardShortcut(.cancelAction).accessibilityIdentifier("check-done")
            }.padding(.bottom, 2)
            Scroll { VStack(spacing: 6) {
                Note(words: "An invented video of 3 seconds goes through the whole real path on this \(Library.deviceWord), and is removed again at the end. None of your videos is touched.", symbol: "checkmark.shield.fill", colour: Look.green)
                if done { result } else { start }
                Parts { ForEach(check.steps) { row($0) } }
                Text("Photos is not part of this check: the app adds nothing to your library.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4).accessibilityIdentifier("check-photos")
            } }
        }.paper().macSheet(560, 620).boxID("check")
        .onChange(of: check.running) { _, _ in copied = false }
    }
    /// Before and during a run.
    private var start: some View {
        let now = check.steps.first(where: { $0.state == .running || $0.state == .waits })?.id ?? check.steps.count
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Button { check.run(app) } label: { SymbolLabel("Run the check", "play.fill") }.buttonStyle(Pill(colour: Look.act)).disabled(check.running).accessibilityIdentifier("check-run")
                if check.running {
                    ProgressView().controlSize(.small)
                    Text("Step \(now) of \(check.steps.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                } else { Text("It takes less than a minute.").font(.subheadline).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }
            #if os(macOS)
            // The Finder comment is the one step where the Mac itself may put a question on the screen.
            if app.commentNew, !AppModel.isDemo { Text("The Mac may ask once whether the app may tell the Finder. That is for the Finder comment on the new file.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("check-finder-note") }
            #endif
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
    }
    /// After a run: what it found, with the day and time, and the two quiet buttons.
    private var result: some View {
        let bad = check.failed > 0, ink = bad ? Look.alarm : Look.ink(Look.green, scheme)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: bad ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").imageScale(.large).foregroundStyle(ink).accessibilityHidden(true)
                Text(check.summary + (check.ended.map { " · " + SelfCheck.when($0) } ?? "")).font(.headline).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("check-summary")
            }
            if check.left > 0 { Text("\(check.left) \(check.left == 1 ? "step was" : "steps were") not part of this run. Each says why.").font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 6) {
                Button { check.run(app) } label: { SymbolLabel("Run again", "arrow.clockwise") }.buttonStyle(Pill(colour: Look.act, soft: true)).accessibilityIdentifier("check-run")
                Button { Library.copy(check.text); copied = true } label: { SymbolLabel(copied ? "Copied" : "Copy result", copied ? "checkmark" : "doc.on.doc") }.buttonStyle(Pill(colour: Look.slate, soft: true)).help("Copies every line of the result, to paste into a message").accessibilityIdentifier("check-copy")
                Spacer(minLength: 0)
            }
        }.card(8)
    }
    private func row(_ s: CheckStep) -> some View {
        HStack(spacing: 9) {
            Badge(symbol: s.symbol, colour: s.colour, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(s.name).font(.body.weight(.semibold))
                Text(s.line).font(.caption).foregroundStyle(s.state == .failed ? AnyShapeStyle(Look.alarm) : AnyShapeStyle(.secondary)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            mark(s.state)
        }.line().accessibilityElement(children: .combine).accessibilityIdentifier("check-step-\(s.id)")
    }
    /// How a step stands: the green tick in a circle = passed, the red warning sign = failed (as a video that failed in
    /// the queue), a grey line in a circle = not part of this run, the wheel = being done now.
    @ViewBuilder private func mark(_ s: CheckStep.State) -> some View {
        switch s {
        case .waits: Color.clear.frame(width: 22, height: 22).accessibilityHidden(true)
        case .running: ProgressView().controlSize(.small).frame(width: 22, height: 22).accessibilityLabel("Being done now")
        case .passed: Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Look.ink(Look.green, scheme)).accessibilityLabel("Passed")
        case .failed: Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 20)).foregroundStyle(Look.alarm).accessibilityLabel("Failed")
        case .left: Image(systemName: "minus.circle").font(.system(size: 22)).foregroundStyle(Look.dim).accessibilityLabel("Not part of this run")
        }
    }
}
