# Agent notes

Detail moved from AGENTS.md.

## Pinned partner repos

- [filing-agent](https://github.com/mhju0/filing-agent/tree/a2b01cdc7e42ba019d9b6e4c1727cc13091d2fe7)
- [filing-digest](https://github.com/mhju0/filing-digest/tree/f80aaed394ed83c1b960b78832847992a89281ac)

## iOS

- Run one simulator build or test at a time:
  `xcodebuild test -project ios/Footnote.xcodeproj -scheme Footnote -destination 'platform=iOS Simulator,id=<UDID>' CODE_SIGNING_ALLOWED=NO`
  (Mac: `-destination 'platform=macOS'`). Run it through `~/.agents/bin/heavy xcode -- <cmd>`.
- `ios/project.yml` is the source; after editing it, run `xcodegen generate --spec ios/project.yml` and commit the regenerated `ios/Footnote.xcodeproj`.
- A dev data bundle goes in git-ignored `ios/Footnote/Resources/footnote.sqlite`; without it the app uses the FootnoteKit fixture. Never commit a real bundle.
