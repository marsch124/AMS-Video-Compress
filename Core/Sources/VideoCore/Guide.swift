import Foundation

/// "How it works" and its signs as data. A line describes only what is really on a screen in this version.
/// (Pictures follow after 31 Dec 2026: they are paused for every app until then.)
public enum Guide {
    public struct Part: Sendable, Identifiable, Equatable { public let title: String, symbol: String, hex: String, lines: [String]; public var id: String { title } }
    static func p(_ t: String, _ s: String, _ h: String, _ l: String...) -> Part { Part(title: t, symbol: s, hex: h, lines: l) }
    public static let parts: [Part] = [
        p("Choose videos", "film.stack", "6D35D9", "Tick the videos you want smaller; the biggest come first.", "Old and big shows only videos over a year old and over 500 MB.", "Video files and folders can be added too; on the Mac, drop them on the window."),
        p("Pick a size", "iphone", "1F8F36", "Best, iPad, iPhone, Memory, or Under a size you set.", "Tick two sizes to get two new videos.", "The figure on each size is about what the new videos will weigh."),
        p("Compare", "rectangle.split.2x1.fill", "0878B8", "A few seconds are really made in the chosen size, so you see the true result.", "Drag the white line, or look side by side; zoom to see details.", "Tap the strip of small pictures to compare another place in the video."),
        p("Cut and join", "scissors", "4F46D6", "In Compare, drag the ends of the strip to cut the start or the end away.", "Join makes one video out of all you ticked; drag them into order first."),
        p("Name and tags", "tag.fill", "8D5426", "Give the new video a name and tags.", "In Photos a tag is an album; for files on the Mac it is a Finder tag.", "Date and place always stay with the video."),
        p("The queue", "list.bullet", "0878B8", "One video is made at a time; the others wait.", "Drag the three lines to change the order.", "Closed the app in the middle? That video starts again by itself."),
        p("Afterwards", "checkmark.circle.fill", "4F46D6", "First the app asks whether to show the new videos, then whether to remove the old ones.", "Nothing is removed without your yes.", "Old videos from Photos stay 30 days in Recently Deleted; files go to the Trash."),
    ]
    public static let signs: [Part] = [
        p("Tick", "checkmark", "0878B8", "Chosen."), p("Lock", "lock.fill", "6B6980", "Left as it is: slow motion, Cinematic or Spatial."),
        p("Three lines", "line.3.horizontal", "6B6980", "Drag to change the order."), p("Cross in a circle", "xmark.circle.fill", "8A2F9B", "Takes a video out of the queue. The old video stays."),
        p("Tick in a circle", "checkmark.circle.fill", "4F46D6", "The new video is made and saved."), p("Trash", "trash.fill", "8A2F9B", "Removes old videos, after asking."),
        p("Drive", "externaldrive.fill", "4F46D6", "Space saved, counted when an old video is removed."), p("Red words", "exclamationmark.triangle.fill", "C62828", "Something went wrong; the old video is untouched."),
    ]
}

public enum ChangeLog {
    public struct Entry: Sendable, Identifiable, Equatable { public let version: String, date: String, new: [String], changed: [String], fixed: [String]; public var id: String { version } }
    public static let entries: [Entry] = [
        Entry(version: "0.1", date: "28 Dec 2026", new: [
            "The first version, for Mac, iPad and iPhone.",
            "Five sizes: Best (up to 4K), iPad, iPhone (Full HD), Memory (small, to keep), and Under a size you set.",
            "Tick one size or two; each gives its own new video.",
            "Your videos from Photos, biggest first, and a list of the old and big ones.",
            "Video files and folders too. On the Mac you can drop them on the window.",
            "Compare: a few seconds are really made in the chosen size. Slide between old and new, or see them side by side, up to 400 %.",
            "Cut the start or the end away. Join several videos into one.",
            "Give a name and tags: albums in Photos, Finder tags for files on the Mac.",
            "A queue shows what is running and what is waiting. Drag to change the order, pause, go on or stop.",
            "After each run the app asks whether to show the new videos, and then whether to remove the old ones.",
            "Date and place stay with every video, and a new video is never bigger than the old one.",
            "Slow motion, Cinematic and Spatial videos are left as they are.",
            "The space you saved is counted over all your devices.",
        ], changed: [], fixed: []),
    ]
}
