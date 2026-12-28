# AMS Video Compress

Makes videos smaller on Mac, iPad and iPhone: a few clear sizes, a real comparison of old and new, a queue, and a question before anything old is removed. One native SwiftUI app.

- `Core/` — `VideoCore` (sizes, queue, totals, guide texts) and `VideoEngine` (making, cutting and joining with AVFoundation). Tested with `swift test --package-path Core`.
- `App/` — the screens, Photos, files and the background run.
- `UITests/` — two screen tests on invented videos.
- `Docs/SPEC.md` — the written specification.
- `Tools/` — icon, pictures, release and TestFlight-notes scripts.

Build: `xcodegen generate`, then open `AMSVideoCompress.xcodeproj`.

No real videos, photos or places are in this repository.
