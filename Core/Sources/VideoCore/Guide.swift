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
        Entry(version: "0.7", date: "29 Dec 2026", new: [
            "After the run: your 11 picks of 28 Dec.",
            "Buttons on every finished video: Name, Compare, Show and Share stand under each new video on the card after the run, and on its Done card in the queue while the other videos of the run are still being made. At “Remove the old videos?” the button “Back to the new videos” shows them again. After both questions, Show and Share are in the History.",
            "Show in Finder (Mac): opens the folder with the new video selected. On iPhone and iPad the button says “Show in Files” and opens the app’s folder in Files.",
            "Show in Photos (Mac): for a video saved in Photos, Photos comes to the front with that video. The Mac asks once whether the app may steer Photos. On iPhone and iPad the button says “Open Photos”: Photos cannot be sent to one video there, so the row says under which day it is sorted.",
            "Share: opens the system’s Share window with the new video, for AirDrop, Messages, Mail and the rest. A video saved in Photos is written out as a file first; the button says “Getting ready…” meanwhile.",
            "Compare, old and new side by side: the old and the new video play together from the same moment. “Side by side” shows both whole; “Slide” lays them over each other with a line to drag. The zoom button goes 100, 200, 400 %; drag to move the picture. It is offered while the old video is still there, for a video made from one old video.",
            "One name for a whole run: “Name all 3” on the card after the run. Type one name and choose what follows it: a number (“Summer 1”, “Summer 2”; the oldest video is number 1; from ten videos on “Summer 01”) or the day (“Summer 2026-08-12”; two videos of one day get “… 2”). The page shows every new name before you save. Each size keeps its word at the end.",
            "Ask again in a week: a third answer at “Remove the old videos?”. The old videos stay and the card closes. The run waits in the queue under “Old videos to decide” with the day the app asks again. After seven days the question comes back by itself, with a notice on that day if notices are allowed. “Ask now” brings it back at once. An old video you removed yourself in the meantime is no longer asked about.",
            "History: a button beside the cog on the Mac, and at the top of Queue on iPhone; also in Settings. Every run that made a video, newest first: the day and time, each new video with its size, what it weighs, where it was saved and whether its old one was removed, and “148 MB became 31 MB” for the run. Show and Share work from there too. A video that is no longer where it was saved says so. “Clear the history” empties the list; no video is touched. The history is kept on this device, up to 400 runs.",
            "A second copy of every new video: Settings › After the run › “Second copy of every new video”. Choose a folder or a disk; from then on each new video is also copied there, under the same name. The copies are made behind the queue, so a slow disk never holds it up. While the disk is not connected or is full, the copies wait and are made when it is back; the row and Settings say how many wait and why. A new name goes to the copy too. “Switch off” ends it; copies that are made stay.",
            "Removed old videos, and how to get them back: Settings › After the run › “Removed old videos”. Every old video the app removed is listed with its weight, the day, and where it is now: in Photos’ Recently Deleted with the days left of 30, or in the Trash until it is emptied. Each part says in one line how to get a video back, with a button that opens Photos or the Trash. On the Mac the files the app keeps for 30 days are the first part of the same page, with Put back and Remove now as before.",
            "Mac: the name is also the title in Photos. A new video saved in Photos gets its name as its title there, so Photos finds it by name.",
            "Mac: the tags are also keywords in Photos. The tags you give a video are set as Photos keywords; a tag you take off is taken off there too.",
        ], changed: [
            "The Name button of a finished video stands in a row with the new buttons, under the video. Before, it stood alone at the right of the row.",
            "“Old videos kept” (Mac, Settings › Queue) is now part of “Removed old videos” under Settings › After the run. Before, it was its own page.",
            "Settings has a new part “After the run”: History, Second copy of every new video, Removed old videos.",
            "The card after a run can be 430 points tall before it scrolls. Before: 350.",
            "The ticks at “Remove the old videos?” stay as you set them: when a page opens over the card, when the question comes back after a week, and after the app was closed. Before, they were set anew each time.",
            "iPhone and iPad: the question before removing says “Files go to Recently Deleted in the Files app”. Before, it said “to the Trash”.",
            "A run that waits for “Ask again in a week” is not listed under Done; it stands under “Old videos to decide”.",
        ], fixed: []),
        Entry(version: "0.6", date: "29 Dec 2026", new: [
            "Queue and trust: your 9 picks of 28 Dec, and your 3 of 29 Dec.",
            "Time left: the heading of the queue says “Running · about 4 min left” for the whole queue. It is counted from how fast the videos are really made, so it appears a few seconds after the first one starts and gets better as it goes. On iPhone the Lock Screen says it too.",
            "A notice when the queue is done: “The queue is done · 3 new videos, 120 MB in all”, and how many could not be made. It only comes when the app is not in front. The system asks once whether the app may, when you add the first video. Settings › Queue › “Notice when the queue is done” turns it off.",
            "Two videos at once: Settings › Queue › “Two videos at once”. Off as before; with it on, two cards run side by side and a long queue is done sooner, while each single video takes a little longer. With two sizes of one video running, Stop says “Stop both”.",
            "Try again for all failed: when a video could not be made, “Try again · 2 failed” stands beside Done in the queue and on the card after the run. The failed ones wait once more at the end, and get their own questions when they are made. As long as one of them is not made, its old video is not offered for removal.",
            "Stop on low battery: at 20 % and under, without the charger, the queue waits. A gold card says “Waiting for the charger · Battery at 18 %”. With the charger in it goes on by itself (on iPhone: with the app open). While it waits, the screen may go dark and the Mac may sleep. “Go on anyway” goes on without the charger. Settings › Queue › “Stop on low battery” turns it off; a Mac without a battery has no such switch.",
            "A line after each video: “Date, place and length kept”, with a green seal. The app reads it from the two videos after the new one is made; it is not a promise from the plan. A video from another camera or phone that writes its day and place in its own way now gets them written the Apple way too, so Photos finds them. When the old video has no place, the line says so. When something is missing, the line is red and says what, and that old video is not ticked for removal by itself.",
            "A warning when the new one looks clearly worse: the app compares five pictures of the old and the new video and warns with an orange eye: “Looks clearly less sharp than the old one”. Such an old video is not ticked for removal by itself; the row says “look at it first”. The warning is rare: it comes only when the picture was really smeared.",
            "Mac: old files are kept 30 days in the app. A removed old file no longer goes straight to the Trash: it waits in the app for 30 days and then goes to the Trash by itself. Settings › Queue › “Old videos kept” lists them with their weight and the days left; “Put back” brings one back to its folder, “Remove now” sends it to the Trash. “Keep old files 30 days” turns it off. A file on another disk cannot be kept and goes to the Trash at once; the question before removing says so. Old videos from Photos stay in Photos’ own Recently Deleted for 30 days, as before; on iPhone, files go to Recently Deleted in Files.",
            "Test minute: with a video of a minute and a half or more in front, Sizes has a gold button “Test minute”. It makes one minute from the middle in each ticked size, saves it as “… test”, and asks to show it. Your ticks stay, so “Add to queue” then makes the whole video. A test minute never offers its old video for removal.",
            "Twice: a Remove button on the one that is not needed. The app keeps the one in Photos before a file, and a file in Downloads or from WhatsApp goes first. It asks before it removes, and says where the same video stays. Right before removing it checks again that the other one is there, weighs the same, has the same content from the first byte to the last and is not the very same file (the button says “Comparing…” meanwhile). If it cannot make sure (a video in Photos that is only in iCloud cannot be read), nothing is removed and it says so.",
        ], changed: [
            "Search, filters and sorting are kept: the app starts with the list as you left it. Before, each start showed all videos, biggest first. Clear still puts everything back.",
            "“Tick all” is always there, also without a search or a filter: the line above the list says “34 videos” and has Tick all. Before, it needed a filter.",
            "Under Twice, the one to keep stands first in each pair.",
            "Removing a second copy under Twice counts its weight as saved.",
            "Removed files on the Mac: the words before removing now say “Files are kept 30 days in the app, then go to the Trash”.",
            "The card after a run is as tall as its rows; with many rows it scrolls, as before.",
        ], fixed: []),
        Entry(version: "0.5", date: "28 Dec 2026", new: [
            "Finding the videos worth making smaller: your 14 picks. All of it is on the Videos list; on iPhone the filters are behind the Filter button beside the search.",
            "You could free: the card at the top adds up what the listed videos would free at the size the app recommends for each. With a search or a filter on it says “These could free” and counts only what is listed. What you saved so far stands beside it.",
            "Each row says “frees 54 MB” in green under its weight: what that video would free at its recommended size.",
            "Sort: Biggest (as before) or Most to gain, which puts the video that would free the most at the top.",
            "Search by name: a field above the list. It finds the name you see, the file name, the folder on the Mac and the camera. Capitals and accents do not matter; with several words, all of them must fit.",
            "Quick filters, each with its own colour: 4K, Long (5 minutes and more), Old format (H.264, MPEG-4, Motion JPEG: these get the most out of a new copy), Screen recordings, Twice. Several together narrow the list further. A filter that would show nothing is not offered.",
            "Screen recordings on their own: Photos says which videos are screen recordings; a file counts when its name begins with “Screen Recording” (also the German and Swedish words) or with what iPhone gives a recorded screen.",
            "Twice: the same video lying in two places, with the same weight to the byte and the same length. Each of them says “Twice: also in Backup” in plum, and the filter puts them next to each other. The app only shows them; it removes nothing.",
            "By camera: a menu with every camera or phone your videos name, most videos first (iPhone 15 Pro, GoPro, DJI). Many videos from messengers name none.",
            "By album: a menu with your Photos albums that hold videos. Choose one and “Tick all” ticks the whole album.",
            "By year or trip: a menu with each year, and with trips the app finds by itself: two or more Photos videos made more than 75 km from where you film most often, not more than 3 days apart. A trip is named by its place and days; choosing it lists every video of those days.",
            "Tick all: with a search or a filter on, a line says how many videos are listed and how heavy they are, with one button that ticks them all, and Untick all. At most 200 are ticked at once; with more, the button says “Tick the first 200”. It leaves out a video that has a smaller copy already, and the second of the same video twice; the button then says “Tick 4 of them”.",
            "Show: All, Mac (Files on iPhone and iPad) or Photos, when you have videos from both.",
            "Downloads and WhatsApp: two buttons that show what lies there and how heavy it is together, such as “Downloads · 2.1 GB”. WhatsApp counts files and folders with WhatsApp in the name and Photos albums called WhatsApp.",
            "A smaller copy the app made is no longer listed as a video to make smaller. “Show 3 smaller copies” brings them back; they then say “A smaller copy from this app”.",
            "An old video whose smaller copy exists says “Smaller copy made: iPhone” with the indigo tick, and no longer counts in “You could free”. The app knows it from its own note of what it made on this device, and it also finds a copy made on another device: a video of this app from the same moment, of the same length and lighter. When the copy is removed, the mark goes. A video that was only cut (a part of it kept) does not count as a copy of the whole, so its old video gets no mark.",
            "Mac: “Not listed” opens a page that says what the look through this Mac leaves out and why, with figures: videos under 5 MB, kinds the Mac cannot read (AVI, MKV, WMV and the like), libraries of other apps, the Library folder, hidden folders, folders the system does not allow, disks that gave no answer or are not connected. It is also in Settings.",
            "Mac: on that page, “Choose WhatsApp’s folder” opens the window at the folder where WhatsApp on the Mac keeps the videos of your chats. The Library folder is otherwise never looked through.",
            "The app now reads the format and the camera of every Photos video that lies on the device, quietly, one after the other, and keeps what it read. A line shows how far it is. Before, a Photos video’s format was read only when its row was seen.",
        ], changed: [
            "The two buttons “Biggest” and “Old and big” above the list are gone. Biggest is under Sort; Old and big (over a year old and over 500 MB) is one of the filters and shows when a video fits it.",
            "The card at the top showed only what you saved so far. Now it leads with what you could free.",
            "Search, filters and sorting are back to “all videos, biggest first” each time the app starts. Clear does the same at once.",
            "Mac: the camera and the app’s own line are read from each file once more after this update; the first look through the Mac takes longer one time.",
            "The row of ticked videos above the sizes stays quick with many videos ticked.",
        ], fixed: [
            "A video’s place name, once asked for, is now used for every video made at the same spot, also before its row was seen.",
        ]),
        Entry(version: "0.4", date: "28 Dec 2026", new: [
            "Four new sizes, from your picks. Keep everything: the picture stays as big as it is, with no visible loss, about 211 MB a minute for 4K. Action and drone: up to 4K with more data for fast movement, water and leaves, about 151 MB a minute.",
            "Light Full HD: Full HD at about 23 MB a minute, between iPhone (38) and Memory (15). Send: a small picture of 540 lines for Messages, WhatsApp and mail, about 9 MB a minute.",
            "30 pictures a second: a switch above the sizes. It shows when a ticked video has 50, 60 or more pictures a second (or is a Photos video the app has not read yet), and keeps every second picture of it. The video gets about a quarter lighter and moves a little less smoothly; its length stays. With Under, the limit sets the weight, so there the switch changes little. A video of 120 keeps every fourth picture. The switch is off again each time the app starts.",
            "Recommended: one size card carries this word. It is the size that keeps the picture as big as it is. When that would win less than a third, it is the next lighter one that does: Light Full HD, then Memory. Send and Under are never recommended.",
            "A video made with the switch says “half the pictures” after its format, in the queue and on the finished card. Joined videos keep all their pictures.",
            "The app now reads how many pictures a second a Photos video has, together with its format. Before, every Photos video counted as 30.",
        ], changed: [
            "The sizes now stand in order of weight, the heaviest at the top: Keep everything, Action and drone, Best, iPad, iPhone, Light Full HD, Memory, Send, Under. Compare shows all nine.",
            "Light Full HD on a video whose picture is HD or smaller gives the same video as Memory, and the card says so: it never comes out lighter than Memory.",
            "New file names end in the short word of the size: Keep, Action, Light, Send.",
        ], fixed: [
            "Three sizes that give the same video are now all left out but one when added together; before, only neighbours in the list were compared.",
        ]),
        Entry(version: "0.3", date: "28 Dec 2026", new: [
            "Name after the run: when the new videos are made, each one has a Name button on the card that asks “Show the new videos?”. Name and tags can be given or changed there. A file is renamed where it lies.",
            "A video that is in Photos already cannot be renamed by Photos. With a new name the app saves it once more under that name and removes the first copy; Photos asks you to allow that, once for all sizes. Date, place, favourite, hidden and albums come along; a title or keyword you gave the first copy in Photos yourself does not. The name page says so.",
            "Every new video says “Compressed with AMS Video Compress” in its caption. In Photos you see it in the video’s info on every device, and you can search for it.",
            "Mac: a new video in Photos also gets the keyword “Compressed with AMS Video Compress”. The first time, macOS asks whether the app may control Photos: choose Allow. If it is not allowed, the video is saved without the keyword and the app says so. If Photos does not answer in time, the app asks again the next time it starts.",
            "The card after a run says where each new video is: in Photos beside the old one, with its day, or in which folder.",
            "Mac: a video that is only in the cloud has a Fetch button beside its row. It loads the video onto the Mac and shows how far it is; Stop ends it and sends the half-loaded video back to the cloud. Then the video can be ticked like any other. A click on the row asks first.",
        ], changed: [
            "Best, iPad and iPhone only limit how big the picture may be. For a video that is no bigger, they now give exactly the same new video, with the same weight, and the card says “Same video as iPhone”. Before, a Full HD video showed three slightly different weights, such as 532, 543 and 537 MB.",
            "Two sizes that give the same video can no longer be ticked together; the app says why. If they end up ticked together after you change the videos, the total counts that video once.",
            "A name that is already taken in the folder gets a number before the size word, such as “Boat 2 iPhone”, and the card shows that name.",
            "Tags on a video in Photos: taking a tag off now takes the video out of that tag’s album. Before, tags could only be added.",
            "A video in the cloud no longer shows a grey cloud sign and “open it once in Finder”. Its row says “In the cloud”, and Fetch does the rest.",
        ], fixed: [
            "Mac: a grey frame could appear around a size card after a click. It is gone.",
        ]),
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
