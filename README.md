# Jamra

Jamra (جمرة, "ember") is a Hacker News reader made with [Retro Nim UI](https://github.com/foxoman/retroui)
in its flat **Harmony** look. One Nim program for Windows, macOS, Linux and Android, from a phone's
single pane to a wide window with the feeds, the stories and the discussion side by side.

It is a rebuild, in Nim, of [Ember](https://github.com/FerroUI/Ember), FerroUI's Hacker News reader
(see [NOTICE.md](NOTICE.md)).

![Jamra on a desktop](docs/jamra-desktop.png)

| | |
|---|---|
| ![Dark](docs/jamra-desktop-dark.png) | ![Find in a discussion](docs/jamra-find.png) |
| ![A profile](docs/jamra-profile.png) | ![Settings](docs/jamra-settings.png) |

<img src="docs/jamra-phone-dark.png" width="260"> <img src="docs/jamra-phone-discussion.png" width="260">

## What it does

- **Feeds**: Front page, Latest, Best, Ask HN, Show HN, Jobs; more pages as you scroll; pull down
  (or `R`) to refresh; **Unread** shows only what you have not opened; stories that could not be
  loaded are counted and asked for again from the list's foot.
- **Discussions**: ranked, newest or oldest; a reply's top line folds it (the count of replies under
  it shown); **Find** marks the matches and keeps the replies above each for context, **In context**
  takes you to one in the whole thread; **New replies** since your last visit; polls with their
  shares; a reply's menu goes to its parent, the replies beside it, copies its text or link.
  Long threads load 120 items, then 200 more at a time; what is not loaded is counted, not hidden.
- **Texts** are read into a document that can do nothing (`src/jamra/hnhtml.nim`): scripts, styles,
  frames, forms, SVG and MathML are left out, pictures are their alternative text, only `http` and
  `https` links with a host and no credentials can be opened. Hacker News's own links open in Jamra.
  A code sample has its line count, Wrap and Copy.
- **Profiles**: karma, age, biography, the five latest submissions, all stories or comments by the
  author, Mute in feeds.
- **Search** (Algolia): stories, comments, Ask, Show, polls; by relevance or date; author,
  discussion, points, comments, a period or a range of dates; recent searches; a pasted Hacker News link opens at once.
- **Library**: Saved, History, Hidden, each with Find; Undo after saving or hiding. Swipe a story
  left to save it, right to hide it (hold it, or right click, for its menu).
- **Offline**: Download a discussion to keep it on the device; it is read with no network and
  cleaning never takes it. Everything shown says where it came from: fresh, a kept copy, an offline copy.
- **Sharing**: a story's or a reply's link through the system's share sheet (copied where there is
  none). On Android, Hacker News links open in Jamra, and a link or words shared to it are opened
  or searched for.
- **Settings**: System, Light, Dark or a background of your own; six accents or one of your own;
  preferences are previewed, then applied or discarded; type size and line spacing of the reading text;
  mute rules by domain, author and title word; storage use and cleaning; the reading data copied out
  as JSON and pasted back.

Voting, replying and submitting open Hacker News in the browser: the official API is read-only.

## Keys

`Ctrl+K` search · `J` / `K` next, previous story · `R` refresh · `U` unread only · `S` save ·
`O` open the article · `Ctrl+F` find · `Enter` / `Shift+Enter` next, previous match ·
`Ctrl+Enter` read in context · `F` focus reading · `Ctrl+Z` undo · `Esc` back

## Build

Nim 2.4.4 or newer and a C compiler.

```sh
nimble install retroui
nim c -r -d:release src/jamra.nim                      # run it
nim c -r -d:release src/jamra.nim 8863                 # ... open an item (a number or its HN link)
sh tools/apk.sh                                        # Android: jamra.apk
```

With a clone of retroui beside this folder (`../retroui`) that clone is used.

The data is kept in `reader.sqlite3` in the system's folder for the app's data; `JAMRA_DATABASE`
names another file.

## Test

```sh
nimble test                                            # the core, no window
JAMRA_FIXTURES=tests/fixtures JAMRA_DATABASE=/tmp/j.db ./jamra      # the app on recorded data
JAMRA_FIXTURES=offline ./jamra                         # ... with every request failing
tools/shot.sh NAME 1280x860 "wait:1;click:@350,120"    # its picture, under Xvfb (shots/NAME.png)
```

`tests/fixtures` is invented data written by `tools/makefixtures.py`.

## How it is made

| File | What |
|---|---|
| `src/jamra/model.nim` | items, users and search hits read tolerantly; links checked; small texts |
| `src/jamra/hnhtml.nim` | Hacker News's HTML into a safe document, and back as the HTML the kit lays out |
| `src/jamra/store.nim` | the reader's state as versioned JSON; the SQLite cache; downloads' pins |
| `src/jamra/repo.nim` | cache first, refresh, offline; eight requests at once; threads level by level |
| `src/jamra.nim` | the window: every control is the kit's, drawn each frame; nothing waits in a frame |

Records are fresh for 60 s (feeds), 120 s (items), 900 s (profiles), 300 s (searches); a stale one
is shown, and said to be, when the network fails.

## Not yet

A build for the web.

## Credits

Developed by Sultan Al Isaiee ([@foxoman](https://github.com/foxoman), www.foxoman.net), with Claude
as co-author. MIT, see [LICENSE](LICENSE).
