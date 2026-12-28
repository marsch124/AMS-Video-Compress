import Foundation

/// "How it works" and its signs as data. A line describes only what is really on a screen in this version.
/// (Pictures follow after 31 Dec 2026: they are paused for every app until then.)
public enum Guide {
    public struct Part: Sendable, Identifiable, Equatable { public let title: String, symbol: String, hex: String, lines: [String]; public var id: String { title } }
    static func p(_ t: String, _ s: String, _ h: String, _ l: String...) -> Part { Part(title: t, symbol: s, hex: h, lines: l) }
    public static let parts: [Part] = [
        p("Choose videos", "film.stack", "6D35D9", "Tick the videos you want smaller. Biggest puts the heaviest first; Old and big shows only those over a year old and over 500 MB.", "On the Mac, Show the videos on this Mac lists your home folder; in Settings you add more folders or disks.", "Add videos picks single files or folders; on the Mac you can also drop them on the window."),
        p("Share", "square.and.arrow.up", "8A2F9B", "In Photos, Files, Finder or another app: Share, then Compress. On the Mac, switch it on once in Settings of this app.", "The video waits in the app, already ticked. The old one stays where it was shared from, unless the app finds it in Photos or it is a file on the Mac."),
        p("Pick a size", "iphone", "1F8F36", "Best, iPad, iPhone, Memory, or Under a size you set.", "Tick two sizes to get two new videos.", "Each size shows about what the new videos will weigh, and their format."),
        p("Compare", "rectangle.split.2x1.fill", "0878B8", "A few seconds are really made in the chosen size, so you see the true result.", "Drag the white line, or look side by side; zoom to see details.", "Tap the strip of small pictures to compare another place in the video."),
        p("Cut and join", "scissors", "4F46D6", "In Compare, drag the ends of the strip to cut the start or the end away.", "Join makes one video out of all you ticked; drag them into order first."),
        p("Name and tags", "tag.fill", "8D5426", "Click Name before you add a video to the queue, or on its card in the queue until it is saved.", "In Photos the name is the file name, seen in the video’s info; a tag is an album; for files on the Mac it is a Finder tag.", "Date and place always stay with the video."),
        p("The queue", "list.bullet", "0878B8", "Each video has one card with its sizes; they are made one after the other.", "Drag the three lines to change the order.", "Closed the app in the middle? That video starts again by itself."),
        p("Afterwards", "checkmark.circle.fill", "4F46D6", "First the app asks whether to show the new videos, then whether to remove the old ones.", "Nothing is removed without your yes.", "Old videos from Photos stay 30 days in Recently Deleted; files go to the Trash."),
    ]
    public static let signs: [Part] = [
        p("Tick", "checkmark", "0878B8", "Chosen."), p("Lock", "lock.fill", "6B6980", "Left as it is: slow motion, Cinematic or Spatial."),
        p("Three lines", "line.3.horizontal", "6B6980", "Drag to change the order."), p("Cross in a circle", "xmark.circle.fill", "8A2F9B", "Takes this size out of the queue, or a shared video or a folder out of the list. Nothing is removed from the disk."), p("Cloud with an arrow", "icloud.and.arrow.down", "6B6980", "Only in the cloud: open it once in Finder first."),
        p("Tick in a circle", "checkmark.circle.fill", "4F46D6", "The new video is made and saved."), p("Trash", "trash.fill", "8A2F9B", "Removes old videos, after asking."),
        p("Pictures", "photo.on.rectangle", "1F8F36", "This video is in Photos."), p("Folder", "folder.fill", "8D5426", "This video is a file; on the Mac with its folder's name."), p("Arrow out of a box", "square.and.arrow.up", "8A2F9B", "This video was shared from another app."),
        p("Drive", "externaldrive.fill", "4F46D6", "Space saved, counted when an old video is removed."), p("Red bar or red words", "exclamationmark.triangle.fill", "C62828", "Something went wrong; the old video is untouched."),
    ]
}

public enum ChangeLog {
    public struct Entry: Sendable, Identifiable, Equatable { public let version: String, date: String, new: [String], changed: [String], fixed: [String]; public var id: String { version } }
    public static let entries: [Entry] = [
        Entry(version: "0.2", date: "28 Dec 2026", new: [
            "Mac: Biggest and Old and big now list the videos on your Mac. Click Show the videos on this Mac once and allow your home folder, or choose another folder or disk.",
            "Each video says where it comes from: a green picture sign for Photos, a brown folder with the folder's name for a file.",
            "Format before and after: picture size, how it is packed and the kind of file, such as 4K · H.264 · MOV. In the list, over the sizes, in the queue and when a video is done.",
            "Share: choose Compress in the Share menu of Photos, Files, Finder and other apps. The videos wait in the app, already ticked. On the Mac it must be switched on once: Settings, Compress in the Share menu.",
            "Name is also on each card in the queue: a video can get its name and tags until it is saved.",
            "A shared video that is also in Photos is taken from there, so its old one can be removed as usual.",
            "Settings on the Mac: add more folders or disks to look through, or take one out.",
        ], changed: [
            "The queue shows each video once. With two sizes ticked, both are on the same card, each on a bar in its own full colour: one is running, the other is next.",
            "Mac and iPad: Add videos stands under the list of videos, and Settings is a cog at the bottom right.",
            "The hand points to the list on the left, where you tick the videos.",
            "A video named by its day no longer shows the day twice.",
            "Only one button adds files. Add video files did the same as Add videos and is gone; on iPhone, Files is now also called Add videos.",
            "Biggest and Old and big appear only when there are videos to sort.",
        ], fixed: [
            "Mac: the app closed by itself when you chose Show to watch the new video. It plays now.",
            "iPad: Compare opens again after the window was made wider while choosing a size.",
            "An old video is never offered for removal while another waiting copy still needs it, even after its folder was read again.",
        ]),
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
