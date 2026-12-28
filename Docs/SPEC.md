# AMS Video Compress: specification (0.1)

## 1. Purpose
Make videos smaller without thinking about technical settings. Mac is the main device; the same app runs on iPad and iPhone.

## 2. Choosing videos
- Sources: the Photos library (after permission) and video files or folders (Add videos / Files; on the Mac also dropped on the window or opened with the app).
- Always biggest first. "Old and big" shows only videos over 1 year old and over 500 MB.
- A row shows picture, name, date, length and weight. A Photos video is named by its place when it has one, otherwise by its date.
- Slow motion, Cinematic and Spatial videos carry a lock and cannot be ticked: they would lose what makes them special.

## 3. Sizes
- Best (up to 4K), iPad, iPhone (Full HD), Memory (small), Under a limit the user sets (each video, 500 MB at first).
- One or two sizes at a time; each gives its own new video, named with the size at the end.
- A picture is never made larger than the old one. If two sizes would give the same video, it is made once.
- A video that would not get smaller is left out, and the app says so. Cut and joined videos are made anyway, never heavier than they were.
- Sound becomes stereo; the extra spatial sound of newer iPhones is not kept.
- Figures before the run are estimates. Format: HEVC; HDR stays for single videos, joined videos become standard colour.
- Exact limits, bit rates and rules: `Core/Sources/VideoCore/Sizes.swift`, with tests.

## 4. Compare
- About 6 seconds from the play line are really compressed in the chosen size and played together with the old video.
- Slide (a white line to drag) or side by side; zoom 100, 200, 400 %, drag to move.
- Tapping or dragging in the strip chooses another place. The five sizes are on top; tapping one makes a new sample.
- Dragging the ends of the strip cuts the video. "Use …" takes the size and the cut; Cancel (Escape) changes nothing.

## 5. Name, tags, join
- Name and tags per video. Photos: a tag is an album. Files on the Mac: a Finder tag.
- Join makes one video of all ticked ones, in the order set by dragging, oldest first to begin with.

## 6. Queue
- One video at a time. Waiting ones can be reordered by their handle or taken out. Pause, Go on, Stop (Stop leaves that one out; the next one starts).
- The queue is kept on the device. A video that was running when the app closed starts again from its beginning.
- iPhone and iPad (iOS 26): the queue asks the system to go on in the background, with its progress on the Lock Screen. If the system says no, it waits until the app is open again.

## 7. Afterwards
1. "Show the new videos?": Show plays them in the app; Not now goes on.
2. "Remove the old videos?": each old video can be unticked. A cut video is not ticked by itself, because what was cut away lives only in the old one.
- Before removing, the app checks that every new video is really there. Photos asks once more and keeps old videos 30 days in Recently Deleted; files go to the Trash.
- Also not ticked by itself: videos joined from HDR (their full colours live only in the old ones) and files with a second sound track. The row says why.
- A new video that was thrown into the Trash, or has another size than the one made, does not count as saved.
- An old video is offered only when all its copies in the run are made and no other job still needs it.

## 8. Where new videos go
- From Photos: into Photos, with date, place, favourite and albums of the old one.
- From files: Mac, Movies/AMS Video Compress or a folder chosen in Settings; iPhone and iPad, the app's folder in Files. Dates are kept. If the chosen folder is not there, the job stops and says so; nothing is saved in another place.

## 9. Data
- Queue: on the device only. iCloud key-value storage: space saved per device (added up in the app) and the list of tags.
- "Saved" counts only when an old video is really removed.
- Nothing is sent anywhere else, except asking Apple for place names.

## 10. Test switches
`-demo:<folder>` works on that folder only (no Photos, no iCloud, no saved queue, new files in `<folder>-new` on the Mac); `-open:`, `-sizes:`, `-look:`, `-side`, `-page:`; on the Mac `-quiet` and `-shot:<file>`.
