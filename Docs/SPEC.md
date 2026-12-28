# AMS Video Compress: specification (0.5)

## 1. Purpose
Make videos smaller without thinking about technical settings. Mac is the main device; the same app runs on iPad and iPhone.

## 2. Choosing videos
- Sources: the Photos library (after permission) and video files or folders (Add videos / Files; on the Mac also dropped on the window or opened with the app).
- Mac: "Show the videos on this Mac" opens the system's window at the home folder; one click allows it. Other folders and disks can be chosen, several at once; the choice is kept. Settings lists the folders: a cross takes one out, Add a folder or disk adds one. A disk that is not connected is named and comes back by itself. The app looks again when it comes to the front, at most every 5 minutes.
  - Listed: mov, mp4, m4v, qt from 5 MB up. Left out: hidden files, the Library folder, libraries of Photos, iMovie, Final Cut and TV, apps, `node_modules`, and files that cannot be read as video. What was read once is remembered (`mac-facts.json`), so later looks are quick.
  - A file that is only in the cloud is listed with a cloud sign and cannot be ticked. It is never fetched just to list it.
  - A disk that gives no answer: 20 seconds per video, after three in a row the rest of that folder waits for the next look, and the app says how many were left out.
  - Folders the system does not allow are named under the buttons.
- Share › Compress (extension, all devices, up to 200 videos): see 2b.
- Biggest first unless Sort says otherwise. Search, sorting and filters: see 2d (0.5). "Old and big" (over 1 year old and over 500 MB) is one of the filters since 0.5.
- A row shows picture, name, date, length and weight; where it comes from (mark and word: Photos, the folder on the Mac, Files on iPhone and iPad, Shared); and its format.
- Format = picture size (8K, 4K, Full HD, HD, otherwise the shorter side, such as 1440p), packing (H.264, HEVC, ProRes …) and kind of file. The packing of a Photos video is read when its row is seen, only if the video lies on the device; otherwise it is left out until the video is made. The new format is read from the new video itself. New videos are always HEVC in a MOV file.
- Search and filters are hidden while nothing is listed. A Photos video is named by its place when it has one, otherwise by its date.
- Slow motion, Cinematic and Spatial videos carry a lock and cannot be ticked: they would lose what makes them special.

- 0.3, a video that is only in the cloud (Mac): its row says “In the cloud” and has a Fetch button beside it. Fetch asks the system to load the file (any cloud that works through the Finder), shows the percentage when the system tells it, else a turning wheel, and Stop ends it. Before it starts, the app checks for free space (the video plus 1 GB). When the file is here it is read like any other and can be ticked; it is not ticked by itself. A click on the row asks “Fetch this video?” with its weight first. A fetch that fails says why.

## 2b. Share
- The extension only fills a folder that it and the app may open (app group, `Inbox`), under a hidden name first, so half a video is never seen. Parts left by a cut-off Share go after a day.
- Mac, a file in Finder: it stays in place and only the right to open it is handed over, so its old one can go to the Trash later. Passing files and files inside a Photos library are always copied. A file is moved only out of the extension's own temporary folder. Cancel takes back everything handed over so far.
- Everything else is a copy. If exactly one video in Photos has the same weight to the byte and the same length, the app uses that one and drops the copy.
- Otherwise the app keeps the copy (`Shared`, not in the device backup), listed as "Shared", also after a restart, until all its new videos are made and the questions are answered. The cross takes it out. It is never offered for removal and never counts as saved: the old video stays in the other app.
- macOS shows a new Share extension only after it is switched on once in System Settings (Login Items & Extensions, Sharing); a row in the app's Settings opens that page.
- New videos from shared copies go where new videos from files go.
- iPhone and iPad: "Choose a size" opens the app. If the system does not allow it, the page says to open the app. Mac: the app comes to the front by itself.

## 2c. The window on Mac and iPad
Three columns: the videos, with Add videos under them; the sizes, with Add to queue under them; the queue, with the cog for Settings at the bottom right. iPhone: two tabs, Add videos and the cog at the top.

## 2d. Finding (0.5)
Everything here only changes which videos are listed and in what order. Nothing is removed or changed by it. The choices are not kept: each start shows all videos, biggest first; Clear does the same at once.

**Where it is.** Mac and wide iPad: a search field above the list and a filter card as the first thing in the list (it scrolls away with it). iPhone and narrow windows: the search field with a Filter button beside it; the button opens the Filter page (half or full height, Done closes it, the count at its top changes while you choose) and says “Filter · 2” in full colour when two things narrow the list.

**You could free (pick 23).** The card at the top says “You could free X by making N videos smaller”: for every listed video, its weight minus the weight at the size the app recommends for that video alone (the Recommended rule of 0.4), counted only when that is more than nothing. With a search or filter on it says “These could free” and counts only the listed ones. Videos that count nothing: left-as-they-are videos (slow motion, Cinematic, Spatial, only in the cloud), smaller copies this app made, and old videos whose smaller copy exists. What was saved so far follows in the same card; with nothing to free, the card shows only what was saved, as before. Each row says “frees X” in green under its weight when X is more than nothing.

**Sort (24).** Biggest (default) or Most to gain (most freed first; equal gains by weight). With Twice on, the order is by weight, then length, so the two of a pair stand together.

**Search (25).** All words must be found, in any order, whatever the capitals and accents, in: the name shown, the file name, the folder name (Mac; “Files”, “Photos”, “Shared” otherwise) or the camera. The cross empties the field.

**Quick filters (26, 27, 28, 30).** Chips in the line “Only”; several together narrow further (all must fit). A chip is offered only when at least one video fits it, or while it is on.
- Old and big: over 1 year old and over 500 MB (brown).
- 4K: the shorter side of the picture is 2000 or more (navy).
- Long: 5 minutes or more (orange).
- Old format: H.264, MPEG-4 or Motion JPEG (slate). For a Photos video the format must have been read (see “Reading formats and cameras”).
- Screen recordings (blue): Photos marks them itself; a file counts when its name begins with “Screen Recording”, “ScreenRecording”, “RPReplay”, “Simulator Screen Recording”, “Bildschirmaufnahme” or “Skärminspelning” (capitals and accents do not matter).
- Twice (plum, two squares): two or more listed videos with the same weight to the byte and a length within half a second. Smaller copies of this app and the kept copies of shared videos are not compared. Each row says “Twice: also in <place>” (Photos, the folder, Files), each place once. The app does not remove a twin.
- Downloads · weight (olive): files whose path has a Downloads folder in it. WhatsApp · weight (green): files whose path or name has “whatsapp” in it, and Photos videos in an album whose name has “WhatsApp” in it. The weight is that of all videos there.

**Show (19).** All, Mac (Files on iPhone and iPad), Photos: offered when there are videos of both kinds. If the last video of the chosen kind goes, the choice falls back to All.

**Smaller copies (17, 18).**
- A video is “a smaller copy of this app” when (a) it is a Photos video the app noted when it saved it (`made.json`, the last 5000, on this device) and it is still there, or (b) a file carries the app’s caption line (for files only this counts, so another file that later lies where a copy was is never taken for one), or (c) a Photos video’s file name ends in a size word of the app and `.mov` in small letters (the app’s own way of naming; a number after the size word does not count here). For (c) the name is only a first guess: once the video itself was read (see “Reading formats and cameras”), its own caption line decides, so “Northern Light.mov” is listed as soon as it was read. A Photos video that is only in iCloud keeps the guess.
- Such copies are left out of the list. The line “Show” then has “Show N smaller copies”; pressed, they are listed with the mark “A smaller copy from this app” (indigo tick in a circle, the mark of Done in the queue) and the button says “Hide the smaller copies”. When every listed video is such a copy, the empty list says so and offers “Show them”.
- An old video says “Smaller copy made: iPhone, Memory” (the sizes made; “(joined)” where that applies) when the note names it, the new video is still there (a file: with the weight it was saved with), the new video holds the whole old one (a cut video does not, so it never marks its old one) and the old video still has the weight it had when the copy was made (another video that later lies at the same path is not marked; an old video whose weight was not known then is not marked), or when a smaller copy of this app in the list has the same moment (within 1.5 seconds) and the same length (within 0.6 seconds) and is lighter: that finds a copy made on another device. The old video stays listed and can be ticked again; it counts nothing in “You could free”.
- Whether the noted new videos are still there is checked at start, whenever Photos says its library changed, after old videos were removed, and when the app comes to the front (then at most every 20 seconds); one question to Photos, only when Photos is allowed; files by looking. Until the first check after a start is back, no old video is marked from the note. A renamed new video is noted under its new place.

**Camera (29).** A menu of every camera named by the videos (maker and model as the video says, the maker not said twice), most videos first, with the number of videos. Files: read from the file with its other facts (once more after the update to 0.5). Photos: see below. “All cameras” takes the choice off. Gold.

**Album (20).** A menu of the Photos albums that hold at least one video (your own albums and those synced or shared into the library), by name, with the number of videos. Choosing one lists its videos; with “Tick all” the whole album is ticked. “All albums” takes the choice off; an album that is removed while chosen falls off. Rose.

**Year or trip (21).** Blue. A menu of the years of your videos, newest first, with the number of videos; and, with Photos videos that carry a place, trips. A trip is a run of two or more Photos videos (the app’s own copies not counted) made more than 75 km from home, with not more than 3 days between one and the next. Home is the half-degree square of the map with videos on the most different days. A trip is named by the place of its first video (asked from Apple once and kept; up to 30 trips, newest first) and its days; without a name it shows the days alone. Choosing a trip lists every video dated within its days, also those without a place and files. Without internet a trip shows its days alone; the name is asked again when the app comes to the front.

**Tick all (20, 21).** With a search or a filter on, a line above the rows says “N videos · weight” and has one button: “Tick all N”; when everything listed is ticked, “Untick all” (it unticks only the listed ones). At most 200 videos are ticked at once: beyond that the button says “Tick the first N” for the room that is left, and at 200 the line says so. Left-as-they-are videos are never ticked. Also not ticked by the button: a smaller copy of this app, a video that has one already, and the second (third …) of the same video twice; the button then says “Tick N of them”. They can still be ticked by hand; of a pair where one is ticked already, the other is left out.

**Reading formats and cameras.** Photos does not say how a video is packed or which camera made it. The app opens each Photos video that lies on the device once, quietly, one after the other, never fetching one from iCloud for it, and keeps what it read (`photo-facts.json`: format, pictures a second, camera). While it reads, a line in the filter card says “Reading formats and cameras · 300 of 2400” and the list is brought up to date every few seconds. The same reading tells whether a Photos video is one of the app’s own copies. A video that is only in iCloud stays unknown: it is not in Old format or under a camera until it was made once.

**Not listed, and why (31, Mac).** The button “Not listed” at the end of the filter card (and a row in Settings) opens a page that says what the look through the chosen folders left out, with the figures of the last look: videos under 5 MB (number and weight); kinds the Mac cannot read, from 5 MB (avi, mkv, wmv, webm, flv, mts, m2ts, vob, divx, mpg, mpeg; number and weight); libraries of other apps (Photos, iMovie, Final Cut, TV; those met are named); the Library folder; hidden folders and the inside of apps; folders the system did not allow; videos a disk gave no answer for; folders and disks not connected. A chosen folder that lies inside another chosen one is looked through with the outer one, so nothing is counted twice; a chosen folder the outer look never enters (in the Library folder, hidden, inside an app or a library) is looked through by itself. “Choose WhatsApp’s folder” opens the system’s window at `~/Library/Group Containers/group.net.whatsapp.WhatsApp.shared/Message/Media` (hidden files shown), where WhatsApp for Mac keeps the videos of the chats; chosen, it is looked through like any other folder. “Add a folder or disk” is there too.

**Signs added in 0.5.** Weight on a scale = what could be freed (the card, Most to gain). Green “frees X” = that video’s part of it. Indigo tick in a circle on a row = a smaller copy exists or this is one (the same mark as Done in the queue: a new video is made). Two squares, plum = the same video twice. Crossed eye, slate = not listed.

## 3. Sizes
- Best (up to 4K), iPad, iPhone (Full HD), Memory (small), Under a limit the user sets (each video, 500 MB at first).
- One or two sizes at a time; each gives its own new video, named with the size at the end.
- A picture is never made larger than the old one. If two sizes would give the same video, it is made once.
- A video that would not get smaller is left out, and the app says so. Cut and joined videos are made anyway, never heavier than they were.
- Sound becomes stereo; the extra spatial sound of newer iPhones is not kept.
- Figures before the run are estimates. Format: HEVC; HDR stays for single videos, joined videos become standard colour.
- Exact limits, bit rates and rules: `Core/Sources/VideoCore/Sizes.swift`, with tests.

- 0.3: Best, iPad and iPhone are one quality with three limits for the picture (short side 2160, 1440, 1080). The data rate is taken from the smallest of the three the new picture fits in, so a video that is no bigger than a limit gives exactly the same plan in every size above it (a Full HD video: Best = iPad = iPhone). The card of the bigger size then reads “Same video as iPhone” (or iPad), and the two cannot be ticked together: the app says they give the same video. Memory (720, a thriftier rate) and Under are not part of this.

### 3b. The sizes of 0.4 (his picks 1, 3, 4, 5, 6, 11 of 28 Dec 2026)
- Nine choices, in order of weight, the heaviest first: Keep everything, Action and drone, Best, iPad, iPhone, Light Full HD, Memory, Send, Under. This is the order on the sizes screen, in Compare and in which they are added to the queue.
- The data rate of each, for its full picture at 30 pictures a second (video only; sound adds 0.16 Mbit): Keep everything 28 Mbit at 2160 lines (211 MB a minute) and no limit on the picture, so an 8K video stays 8K · Action and drone 20 Mbit, up to 2160 (151) · Best 15, up to 2160 (116) · iPad 8, up to 1440 (61) · iPhone 5, up to 1080 (38) · Light Full HD 3, up to 1080 (23) · Memory 2, up to 720 (15) · Send 1, up to 540 (9). A smaller picture gets less by the same curve as before (its share of points to the power of 0.8); more than 35 pictures a second get more.
- Light Full HD on a picture of 720 lines or less is Memory (same plan): it must never be lighter than Memory. The card then says “Same video as Memory”, and the two cannot be ticked together. For every picture size the eight stand in order of weight (test `testNewSizesStandInOrder`).
- The short word of a size (Keep, Action, Best, iPad, iPhone, Light, Memory, Send, Under) ends file names and stands in tags and Compare chips; the card shows the full name. Colours: navy, orange, violet, blue, green, olive, gold, slate, plum. Symbols: diamond, hare, 4K screen, iPad, iPhone, leaf, heart, paper plane, ruler.
- 30 pictures a second: a card above the sizes in the look of a size card (indigo, the figure 30). It is shown while a ticked video has 45 pictures a second or more, or is a Photos video whose rate is not known yet, or while the switch is on (so it is never on unseen). On: every fast video keeps one picture of N, N = its rate divided by 30, rounded, at least 2 (48, 50 and 60 → every 2nd, 120 → every 4th, 240 → every 8th); its data rate is worked out as for the slower video; a video under 45 (24, 25, 30, 40) is untouched, since 40 would fall to 20. The engine drops the pictures while reading; the length stays. Joined videos keep all their pictures (their rates may differ). The switch belongs to the whole selection, is kept in each queue job (`thirty`), is used by Compare, and is off at every start of the app. The new format then ends with “half the pictures” (or “1 of N pictures”), in the queue from the plan and on the finished card from the two videos themselves.
- Pictures a second of a Photos video: Photos does not say. The app reads it together with the format when the row is seen (only when the video lies on this device, never fetched for this) and again when a video is made. Until then it counts as 30: the weights shown are those of a video of 30, and the switch is offered so it can still be used.
- Recommended: the word on one size card, for the ticked videos together, with their cuts. Rule: of Best, iPad and iPhone the smallest that gives the same videos as Best (the size that keeps every picture as big as it is). If that wins less than a third of the whole selection (new > 67 % of the old weight; a video the size cannot make smaller counts with its old weight), then Light Full HD if it does (left out where it is Memory), then Memory. If none wins a third: the first of them that can be made at all. Send, Under, Keep everything and Action and drone are never recommended. Nothing can be made smaller: no mark. The mark stands in the card's second line, before the format, so the name and the weight are never cut for it; where the format does not fit beside the mark it drops its last parts (“Full HD · HEVC”) and is never cut in the middle.
- Light Full HD is never lighter than Memory: its data rate is at least Memory's for the same video (a picture of 800 lines would otherwise fall below).
- Adding: of several ticked sizes that give the same plan for a video, one is added (all are compared, not only neighbours).
- A queue saved by 0.3 opens in 0.4 (no `thirty` = off). A queue saved by 0.4 with one of the four new sizes cannot be read by 0.3; the queue is kept on each device by itself, so this only matters when going back to an older version.

## 4. Compare
- About 6 seconds from the play line are really compressed in the chosen size and played together with the old video.
- Slide (a white line to drag) or side by side; zoom 100, 200, 400 %, drag to move.
- Tapping or dragging in the strip chooses another place. The five sizes are on top; tapping one makes a new sample.
- Dragging the ends of the strip cuts the video. "Use …" takes the size and the cut; Cancel (Escape) changes nothing.

## 5. Name, tags, join
- Name and tags per video, before it is queued or on its card in the queue; there it counts for every size not saved yet, and the app says so when one was saved already. The size word is added at the end.
- In Photos the name is the file name of the new video (seen in its info; Photos shows no names under pictures). Photos: a tag is an album. Files on the Mac: a Finder tag.
- Join makes one video of all ticked ones, in the order set by dragging, oldest first to begin with.

- 0.3, a name after the run: every finished size on the card of the two questions has a Name button; it opens the same page. Save renames each saved size of that video (“name + size word”) and sets its tags. A file is renamed in its folder (“Boat 2” when the name is taken; tags replace its Finder tags on the Mac). A video in Photos cannot be renamed there: when the name changed, its file is written out of Photos, saved as a new video under the new name with date, place, favourite, albums and (Mac) the keyword of the first copy, and the first copy is removed, for which Photos asks. If the user says no, both stay and the app says “The copy with the old name is still in Photos”. Only tags changed: the video is added to those albums, nothing is saved again. While this runs the card shows “Giving the new name” and its buttons wait. A size that is being written to its place in that very moment keeps its old name, and the app says so.

## 5b. The app's line in every new video (0.3)
- Every new video carries “Compressed with AMS Video Compress” in its caption (QuickTime description) and in its keywords tag, each only once, added to what the old video had there. Photos takes the caption over when the video is saved (checked on the simulator, 28 Dec 2026): it shows in the video's info on iPhone, iPad and Mac and is found by search.
- Photos takes NO keyword from a video file (four ways of writing it were tried, 28 Dec 2026; from pictures it does), and its library gives apps no way to set one. So on the Mac the app asks Photos itself by script, after saving: the keyword is added to those the video has. For this the Mac app may send Apple events to Photos only (entitlements: automation, scripting target com.apple.Photos library.read-write, and the apple-events exception for com.apple.Photos); macOS asks the user once. Photos is opened hidden when it is not running. Not allowed, or no answer after four tries: the row says “Saved, without the keyword”, and once the app says where to allow it (System Settings › Privacy & Security › Automation). iPhone and iPad have no keywords in Photos.

- 0.3, rules found by the second reviewer and built in the same version:
  - Renames after the run go one after the other, and each size is read again when its turn comes; a second name given quickly never saves the same Photos video twice. While one runs, every Name button waits; Done, Not now and Keep old stay usable.
  - A taken file name gets its number before the size word (“Boat 2 iPhone”), and that real name is shown.
  - The Photos re-save copies date, place, favourite, hidden and albums. A title, caption or keyword the user gave the first copy inside Photos is not readable by apps and does not come along; the name page says so.
  - Tags taken off: on a video that stays where it is, it leaves the album of that tag; on a re-saved one, that album is not copied.
  - A file whose folder is no longer the save folder cannot be renamed by the sandboxed Mac app: the message says so and names the folder.
  - Mac keyword: the permission is asked away from the main thread (the system question may stay open for minutes; the app goes on working), the script itself runs on the main thread with an 8 second limit. Videos still waiting are kept (at most 30) and asked for again at the next start; a refusal is not asked again for that video. The note “Saved, without the keyword” is only written when the job still points at that same video.
  - Stop during a fetch sends a still cloud-only file back (evict), so the system stops loading it. A look through the Mac that began before a fetch ended does not show the fetched video as “In the cloud” again.
  - The total counts a video once when two ticked sizes give the same plan for it.
## 6. Queue
- One card per old video, with a full-colour bar for each size (the bar fills while it is made): its symbol, weight and its percentage, "Next", a tick, or why it was left out. A video stands in one part only: Running, Waiting or Done. The count on Waiting and on the iPhone tab counts videos.
- One new video is made at a time. Dragging the handle moves a video with all its sizes; the cross takes one size out. Pause, Go on, Stop (Stop leaves the running size out; the next one starts; with several sizes the button names it).
- The queue is kept on the device. A video that was running when the app closed starts again from its beginning.
- iPhone and iPad (iOS 26): the queue asks the system to go on in the background, with its progress on the Lock Screen. If the system says no, it waits until the app is open again.

## 7. Afterwards
1. "Show the new videos?": Show plays them in the app; Not now goes on.
2. "Remove the old videos?": each old video can be unticked. A cut video is not ticked by itself, because what was cut away lives only in the old one.
- Before removing, the app checks that every new video is really there. Photos asks once more and keeps old videos 30 days in Recently Deleted; files go to the Trash.
- Also not ticked by itself: videos joined from HDR (their full colours live only in the old ones) and files with a second sound track. The row says why.
- A new video that was thrown into the Trash, or has another size than the one made, does not count as saved.
- An old video is offered only when all its copies in the run are made and no other job still needs it.

- 0.3: on the card, each finished size says where it is: “In Photos, beside the old one: 16 Jun 2026” (the day it is sorted under), “In the folder …” on the Mac, “In Files, in Compress” on iPhone and iPad.

## 8. Where new videos go
- From Photos: into Photos, with date, place, favourite and albums of the old one.
- From files: Mac, Movies/AMS Video Compress or a folder chosen in Settings; iPhone and iPad, the app's folder in Files. Dates are kept. If the chosen folder is not there, the job stops and says so; nothing is saved in another place.

## 9. Data
- Queue: on the device only. iCloud key-value storage: space saved per device (added up in the app) and the list of tags.
- "Saved" counts only when an old video is really removed.
- 0.5, kept on the device only: the note of the new videos the app made and their old ones (`made.json`, places and size words, no pictures), what was read of Photos videos (`photo-facts.json`), the file names of Photos videos (in the app’s settings, to tell screen recordings and the app’s own copies), and the names of places asked for once.
- Nothing is sent anywhere else, except asking Apple for place names (a video’s place, and the middle of a trip).

## 10. Test switches
`-demo:<folder>` works on that folder only (no Photos, no iCloud, no saved queue, new files in `<folder>-new` on the Mac); `-open:`, `-sizes:`, `-look:`, `-side`, `-page:`; `-inbox:<folder>` uses that folder as the Share box (kept copies in `<folder>-app`); on the Mac `-mac:<folder>` as the allowed folder, `-quiet` and `-shot:<file>`; `-cloud:<part of a name>` shows that video as if it were only in the cloud. With `-demo`, what is known about Mac videos is kept in its own file (mac-facts-demo.json), and so is the note of new videos (made-demo.json). 0.5: `-find:gain,twice,4k,long,old,oldformat,screen,copies,downloads,whatsapp` sets sorting and filters, `-search:<words>` the search, `-none` unticks everything, `-open:filters` opens the Filter page and `-open:left` the page “Not listed, and why”. With `-demo` no trips are named and no Photos videos are read.
