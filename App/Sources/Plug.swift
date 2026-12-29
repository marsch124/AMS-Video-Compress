import Foundation

/// 0.9, his pick 9 of 29 Dec 2026: the pull-the-plug test (Tools/plug-test.sh). `-die:<moment>` ends the app at once, with
/// no tidying up at all (as a power cut does), the first time the named moment is reached; `-die:<moment>:2` the second time.
/// It works only together with `-demo`, so the real app never has it: there `Plug.at` is one look at an empty value.
/// The moments, in the order a video meets them:
///   making    half     a new video is half written                                   AppModel.moved
///             size2    a second size of the same video has just started              AppModel.moved
///   saving    made     the new video is finished in its temporary place, not moved   AppModel.work
///             hidden   it lies in its folder under its hidden name                   Library.put
///             moved    it has its real name, the queue does not know yet             Library.put
///             queued   the queue knows; the note of new videos, the History and the
///                      owed second copy are not written yet                          AppModel.work
///             copy     the second copy is in its folder under its hidden name        Library.copyOut
///             copied   the second copy has its real name, nothing is written down    Library.copyOut
///   removing  kept     an old file is in the app's keeping, its list not written     Library.hold
///             one      one old video is removed, the others not yet                  Library.removeTelling
///             removed  all are removed; History and the list of removed not written  AppModel.removeOld
///   renaming  renamed  the file has its new name, the queue does not know yet        Library.rename
enum Plug {
    private static let want: (moment: String, time: Int)? = {
        guard LaunchArg.has("-demo"), let v = LaunchArg.value("-die") else { return nil }
        let p = v.split(separator: ":")
        return p.isEmpty ? nil : (String(p[0]), p.count > 1 ? max(1, Int(p[1]) ?? 1) : 1)
    }()
    /// The test waits for this moment: places that must look something up first ask this, so the real app looks nothing up.
    static func waits(for moment: String) -> Bool { want?.moment == moment }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var seen = 0
    /// The named moment is reached. From any thread.
    static func at(_ moment: String) {
        guard let w = want, w.moment == moment else { return }
        lock.lock(); seen += 1; let now = seen; lock.unlock()
        guard now >= w.time else { return }
        fputs("PLUG pulled at \(moment)\n", stderr)
        kill(getpid(), SIGKILL)
    }
    /// The moment "renamed" is reached only by a tap on Save in the page "Name all". The test cannot tap, so the app gives
    /// the name itself once that page is open, with the very call the button makes.
    @MainActor static func tap(_ app: AppModel) {
        guard waits(for: "renamed") else { return }
        Task {
            while true {
                if case .nameRun(let run)? = app.sheet { app.nameRun(run, "Winter light", .number); app.sheet = nil; return }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }
}
