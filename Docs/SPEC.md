# AMS Video Compress: specification (0.4)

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
- Always biggest first. "Old and big" shows only videos over 1 year old and over 500 MB.
- A row shows picture, name, date, length and weight; where it comes from (mark and word: Photos, the folder on the Mac, Files on iPhone and iPad, Shared); and its format.
- Format = picture size (8K, 4K, Full HD, HD, otherwise the shorter side, such as 1440p), packing (H.264, HEVC, ProRes …) and kind of file. The packing of a Photos video is read when its row is seen, only if the video lies on the device; otherwise it is left out until the video is made. The new format is read from the new video itself. New videos are always HEVC in a MOV file.
- The two sorting buttons are hidden while nothing is listed. A Photos video is named by its place when it has one, otherwise by its date.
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
- Nothing is sent anywhere else, except asking Apple for place names.

## 10. Test switches
`-demo:<folder>` works on that folder only (no Photos, no iCloud, no saved queue, new files in `<folder>-new` on the Mac); `-open:`, `-sizes:`, `-look:`, `-side`, `-page:`; `-inbox:<folder>` uses that folder as the Share box (kept copies in `<folder>-app`); on the Mac `-mac:<folder>` as the allowed folder, `-quiet` and `-shot:<file>`; `-cloud:<part of a name>` shows that video as if it were only in the cloud. With `-demo`, what is known about Mac videos is kept in its own file (mac-facts-demo.json).
