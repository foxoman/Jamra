# Jamra

Jamra (جمرة, "ember") is a Hacker News reader made with [Retro Nim UI](https://github.com/foxoman/retroui)
in its flat **Harmony** look. One Nim program for Windows, macOS, Linux, Android and the web, from a
phone's single pane to a wide window with the feeds, the stories and the discussion side by side.

**[Open Jamra in your browser](https://foxoman.github.io/Jamra/)** · **[Download it](https://github.com/foxoman/Jamra/releases/latest)**
for Windows, macOS, Linux and Android.

[![build](https://github.com/foxoman/Jamra/actions/workflows/build.yml/badge.svg)](https://github.com/foxoman/Jamra/actions/workflows/build.yml)
[![pages](https://github.com/foxoman/Jamra/actions/workflows/pages.yml/badge.svg)](https://github.com/foxoman/Jamra/actions/workflows/pages.yml)

It is a rebuild, in Nim, of [Ember](https://github.com/FerroUI/Ember), FerroUI's Hacker News reader
(see [NOTICE.md](NOTICE.md)).

![Jamra on an Android tablet, in the Windows 11 look](docs/jamra-tablet.jpg)

| | |
|---|---|
| ![On a desktop](docs/jamra-desktop.png) | ![Dark](docs/jamra-desktop-dark.png) |
| ![Find in a discussion](docs/jamra-find.png) | ![A profile](docs/jamra-profile.png) |

<img src="docs/jamra-phone-dark.png" width="260"> <img src="docs/jamra-phone-discussion.png" width="260"> <img src="docs/jamra-settings.png" width="300">

Five looks, chosen in the settings: Harmony (above), and Glass, Gloss, Web and Windows 11:

![The Glass, Gloss, Web and Windows 11 looks](docs/jamra-looks.png)

## What it does

- **Feeds**: Front page, Latest, Best, Ask HN, Show HN, Jobs; more pages as you scroll; pull down
  (or `R`) to refresh. A story not read yet has a dot and a bold headline; a read one is gray and
  shows the comments it got since ("+3"). **All / Unread** switches the list (a story you read
  stays where it is until you refresh); the check marks all of it read, with Undo; stories that could not be
  loaded are counted and asked for again from the list's foot.
- **Discussions**: ranked, newest or oldest; a reply's top line folds it (the count of replies under
  it shown); **Find** marks the matches and keeps the replies above each for context, **In context**
  takes you to one in the whole thread; **New replies** since your last visit; polls with their
  shares; a reply's menu goes to its parent, the replies beside it, copies its text or link.
  Long threads load 120 items, then 200 more at a time; what is not loaded is counted, not hidden.
- **Replies are bubbles**: a comment on the story in the card's color, an answer in a tint of the
  accent (the story's author's stronger), each tied by a line to what it answers, with the
  author's avatar.
- **Link cards**: the links in a reply get a card -- the page's title, a line about it, its
  picture; a film's still; a picture itself; a Hacker News item's title and points -- shimmering
  while it comes. Each linked site is asked for it: Settings turns the cards off.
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
- **Offline**: Download a discussion to keep it on the device (its icon turns and counts the items
  as they come); it is read with no network and
  cleaning never takes it. Everything shown says where it came from: fresh, a kept copy, an offline copy.
- **Sharing**: a story's or a reply's link through the system's share sheet (copied where there is
  none). On Android, Hacker News links open in Jamra, and a link or words shared to it are opened
  or searched for.
- **Settings**: System, Light, Dark or a background of your own; six accents or one of your own;
  preferences are previewed, then applied or discarded; type size and line spacing of the reading text;
  mute rules by domain, author and title word; storage use and cleaning; the reading data copied out
  as JSON and pasted back.

- **Account**: Sign in is beside the page's tools (your initial once you are in, with Sign out in
  its menu); signing in and out are shown for a moment over the page. Sign in to Hacker News, then reply to a story or a comment, vote up, and submit a
  story, from Jamra's own sheets.
- **Links** open in Jamra (the system's web view) or in the browser: Settings, Open links.

### The account, plainly

Hacker News has no API for signing in, replying, voting or submitting. Jamra does what every other
client does: it posts the web site's own forms (`src/jamra/account.nim`). So:

- it can stop working when Hacker News changes a page; Jamra then says what it could not find and
  sends nothing;
- your password goes to `https://news.ycombinator.com/login`, once, and is not kept; the session
  Hacker News answers with is kept in the system's keyring (`retroui/secrets`) until you sign out,
  and is not in a backup;
- when Hacker News wants a check only its page can show, sign in once in the browser from the same
  network and try again.

### New in 0.8

- **Follow a story** (its More menu) and be told of new comments; **replies to you** are told too --
  every ten minutes while Jamra is open, every half hour or so while it is closed.
- **Reader mode**: an article's own words in the reading type (`Reader`, beside `Read article`),
  kept with a download.
- **Your activity** (More, signed in): your stories and comments, Favourites, Upvoted; what you
  voted up from Jamra is marked; **Edit** and **Delete** on your own comments.
- **In a discussion**: a button to the next comment on the story, a line that shows how far you
  have read, **Highlight this author**, **Only this author**; a reply tapped twice folds.
- **Gestures**: from the screen's edge, back; a link's card held, its menu.
- **Tablet and desktop**: the bar between the list and the discussion is dragged; with nothing
  open the stories are in two columns.
- **Reading comfort**: Sans, Serif or Mono; true black; dark between the hours you set.
- **Arabic interface**, right to left (the fixed words; stories stay as written).
- **Home screen widget** (Android): the front page's first story.
- `tools/aab.sh` (Google Play), `.github/workflows/build.yml` (Linux, Windows, macOS, Android),
  [docs/privacy.md](docs/privacy.md), [store/listing.md](store/listing.md).

## Keys

`Ctrl+K` search · `J` / `K` next, previous story · `R` refresh · `U` unread only · `M` mark all read · `S` save ·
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

For each system, with retroui's tools (`retrokit`, `retroapk`, `retroweb`, `retroios`) on the PATH:

```sh
sh tools/linux.sh            # for this machine alone: .deb, .rpm, .tar.gz with install.sh, PKGBUILD
sh tools/linux.sh x86_64     # to give away: the same and an AppImage, in build/linux-x86_64/out (zig 0.15)
sh tools/linux.sh arm64      # the same for arm64, from any machine (zig 0.15)
sh tools/windows.sh          # build/win-x86_64/Jamra.exe, from Linux or macOS (zig 0.15)
sh tools/windows.sh arm64    # build/win-arm64/Jamra.exe (Windows on Arm)
sh tools/mac.sh              # build/mac/Jamra.app and .zip, on a Mac (Apple silicon and Intel)
sh tools/ios.sh              # build/ios/Jamra.ipa and the Simulator's app, on a Mac with Xcode
sh tools/apk.sh              # jamra.apk (Android, arm64; --abi:x86_64 for the other)
sh tools/termux.sh           # build/termux/jamra-termux_VERSION_aarch64.deb (Termux, on Termux:X11)
sh tools/bsd.sh freebsd      # build/freebsd/...tar.gz (or netbsd), from Linux or macOS (zig 0.15)
sh tools/web.sh              # build/web: the page's folder, for any web server
```

zig 0.15 is `pip install ziglang==0.15.2`. The version is written once, in `jamra.nimble`.

The Linux files on the releases page run on any x86-64 or arm64 processor, with glibc 2.31 or newer
(Ubuntu 20.04, Debian 11, Fedora 32 and later). The AppImage needs no installing:
`chmod +x Jamra-*.AppImage`, then run it; where FUSE is missing, with `--appimage-extract-and-run`.

GitHub builds all of them (`.github/workflows/build.yml`) when a version's tag is pushed and puts
the files on that tag's release; `pages.yml` puts the web page on GitHub Pages when `main` is
pushed (once, in the repository: Settings > Pages > Source: GitHub Actions).

| System | Processors | Tried |
|---|---|---|
| Linux | x86_64, arm64 | x86_64 run; arm64 built |
| Android, Termux | arm64, x86_64 | arm64 on a tablet; x86_64 and Termux built |
| Windows | x86_64, arm64 | built, x86_64 run by hand |
| macOS | Apple silicon, Intel | built by CI |
| iOS | arm64 | not yet built or run; not signed |
| FreeBSD 14, NetBSD 10 | x86_64 | built, not run |
| The web | any browser | run in Chrome |

### In a browser

The web page is the same program. A browser lets a page ask only the sites that allow it, so
there it reads -- the feeds, discussions, profiles, the search, saving and history -- and leaves
out what needs Hacker News's own forms or other sites' pages: signing in, replying, voting, link
cards, reader mode and the page in the app (a link opens in a new tab).

The data is kept in `reader.sqlite3` in the system's folder for the app's data; `JAMRA_DATABASE`
names another file.

## When it crashes

Settings > Diagnostics shows, copies or shares a report: the device, the kit's fault log, and the
steps Jamra took in this run and in the one before (`jamra-log.txt` beside the database -- written
a line at a time, so the steps before a crash are there after it). `sh tools/apk.sh --debuggable`
builds an APK whose crash reports name the functions.

## Test

```sh
nimble test                                            # the core and the account, no window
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
| `src/jamra/account.nim` | signing in, replying, voting, submitting: the site's own forms, read then posted |
| `src/jamra/preview.nim` | a link's card: the page's own title, words and picture, kept a week |
| `src/jamra/repo.nim` | cache first, refresh, offline; eight requests at once; threads level by level |
| `src/jamra.nim` | the window: every control is the kit's, drawn each frame; nothing waits in a frame |

Records are fresh for 60 s (feeds), 120 s (items), 900 s (profiles), 300 s (searches); a stale one
is shown, and said to be, when the network fails.

## Not yet

Notifications and the widget on systems other than Android are the kit's best effort and were
not tried; most of the builds are made by CI and not run by hand (the table under "Build" says which); OpenBSD
(no compiler here builds for it from another system); a signed iOS build (it needs Apple's signing).

## Credits

Developed by Sultan Al Isaiee ([@foxoman](https://github.com/foxoman), www.foxoman.net), with Claude
as co-author. MIT, see [LICENSE](LICENSE).
