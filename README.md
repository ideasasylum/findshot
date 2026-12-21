# Findshot

Search your screenshots by the text in them, the app and window they came from, when they were taken, and a short description. Everything runs on this Mac: Apple's Vision framework reads the text, and Apple's on-device model writes the descriptions.

It has a Mac app and a `findshot` command-line tool, both reading the same index.

## Requirements

- macOS 27 on Apple silicon, with Apple Intelligence turned on (for descriptions)
- Swift 6.4. The Command Line Tools are enough; Xcode isn't needed.

## Build

```sh
make test          # unit tests
make app           # builds build/Findshot.app
make install-cli   # installs findshot to /usr/local/bin (PREFIX=… to change)
```

## Indexing

```sh
findshot index                 # the 50 newest screenshots that still need it
findshot index --limit 500
findshot index --all
findshot index --since 2024-01
findshot index --stage fast    # text and thumbnails only, no descriptions
findshot index --scan-only     # update the list of files; downloads nothing
```

Indexing runs in two stages, newest first:

1. **Fast:** reads the file, recognises its text, makes a "looks like" fingerprint for finding similar screenshots, and saves a small thumbnail.
2. **Describe:** asks the on-device model for the app, window title, a two or three sentence summary, a kind (web page, chat, code, …) and tags. This takes about 5–9 seconds per screenshot.

Each screenshot is saved as soon as it's done, so you can stop with Ctrl-C and run it again later.

**Dropbox:** an online-only file is downloaded to be read, then made online-only again, so indexing doesn't fill the disk. The describe stage downloads it a second time. Pass `--keep-downloaded` to leave files on disk. Indexing stops by itself when less than 500 MB of disk is free.

For GIFs and videos, the frame halfway through is indexed.

## Searching

```sh
findshot stripe webhook
findshot search "zoom meeting" year:2023 --limit 5
findshot search app:Safari heroku --preview     # inline thumbnails in iTerm2
findshot search invoice --open 1                # Quick Look the first result
findshot search kind:terminal --json
findshot show 5432
findshot similar 5432
findshot stats
```

Free words match the text in the image, the description, tags, app, window title and file name, as prefixes. Filters:

| Filter | Example |
|---|---|
| `app:` | `app:Slack`, `app:"Google Chrome"`, `app:Google_Chrome` |
| `kind:` | `kind:code`, `kind:video_call` |
| `ext:` | `ext:mp4` |
| `year:` | `year:2024` |
| `after:` | `after:2024-03`: from the start of March 2024 |
| `before:` | `before:2024-06-30`: up to, not including, 30 June |

With no words or filters, only indexed screenshots are listed. Words and filters also match screenshots that aren't indexed yet, by their file name.

## The app

The search field uses the same syntax. Clicking a year, app or kind in the sidebar adds or removes that filter in the search field. Typing `app:` suggests app names.

- Click a thumbnail to see its details. Double-click it to open it, or press Space for Quick Look.
- The left and right arrow keys move between results.
- Right-click a thumbnail for Reveal in Finder, Copy Image, Copy Text and Show Similar.
- While the app is open it keeps the index up to date. When it starts, it indexes anything added since the last run, then indexes new screenshots a few seconds after they land in the folder. Stop Indexing pauses this until you start a run again or reopen the app. On a fresh index it waits until you start the first run from the welcome screen.
- The refresh button in the toolbar indexes everything not yet indexed; the Index menu can do 50 or 200 at a time. Both run the same indexer as the CLI.
- The sidebar counts follow the search: type some words and the years, apps and kinds show how many matching screenshots each has.
- `open build/Findshot.app --args -query "app:Safari invoice"` opens it with a search already typed.

## Where things are kept

- Index: `~/Library/Application Support/Findshot/index.sqlite`
- Thumbnails: `~/Library/Caches/Findshot/thumbs/`
- Screenshot folder: `~/Library/CloudStorage/Dropbox/Screenshots`, or `--folder` / `FINDSHOT_FOLDER`
- `FINDSHOT_DB` points at a different index, with thumbnails beside it, for experiments.

## Where app names come from

- CleanShot added the app and window title to file names in 2021–23, such as `CleanShot 2022-10-20 at 15.08.03 Safari Sourdough Guide@2x.png`. These are used as they are.
- For other screenshots, the model guesses the app from the image. Those guesses are often wrong; `findshot show` says which source each name came from.

## Notes for development

- The `@Generable` and `@State` macros need plugins that only ship with Xcode. So the description schema is built with `DynamicGenerationSchema`, and the app uses `ViewState`, a typealias for SwiftUI's `State` property wrapper.
- To re-run a stage over everything already indexed, bump its number in `StageVersion` (`Sources/FindshotCore/Models.swift`).
