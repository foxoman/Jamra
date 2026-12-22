## Jamra (جمرة, "ember") -- a Hacker News reader made with Retro Nim UI in its flat Harmony look:
## the six public feeds, discussions with folding, sorting, Find and new replies, polls, profiles,
## full-text search, a library of saved, read and hidden stories, discussions kept for reading
## offline, mute rules, and a backup of the reading data. One layout from a phone to a wide
## desktop window.
##
## A rebuild, in Nim, of Ember (https://github.com/FerroUI/Ember, MIT) -- see NOTICE.md.
##
##   nim c -r -d:release src/jamra.nim
##   sh tools/apk.sh        (Android)
##
## Developed by Sultan Al Isaiee @foxoman -- www.foxoman.net

import std/[os, strutils, tables, sets, json, atomics, math, times, hashes]
import retroui/uirelays/services
import retroui, retroui/[feed, mobile, htmlview, jobs, native, device, system, secrets, motion, picture, notify, bgcheck, business]
import jamra/[model, hnhtml, store, repo, account, preview, article, watch, lang_ar]

const
  AppName = "Jamra"
  AppVersion = block:
    ## (the version, as jamra.nimble has it: written in one place)
    var v = ""
    for line in staticRead("../jamra.nimble").splitLines:
      if line.startsWith("version"): v = line.split('"')[1]
    v

# ---- what the app keeps ---------------------------------------------------------------------------

type
  Dest = enum dFront, dLatest, dBest, dAsk, dShow, dJobs, dSaved, dHistory, dHidden, dSearch, dMore
  Shape = enum shPhone, shStrip, shRail, shWide
  DetailKind = enum dkNone, dkThread, dkProfile, dkSettings, dkKeys, dkWeb, dkArticle
  Entry = object
    kind: DetailKind
    id: int
    user: string             # (a profile's name; a web page's address)
  ListState = object
    items: seq[Item]
    ids: seq[int]
    page, pages, total: int
    failed: seq[int]
    job: Job[FeedPage]
    sjob: Job[SearchResult]
    rjob: Job[ItemsResult]
    feed: Feed
    asked, loaded: bool
    source: Source
    at: int64
    error: string
    shown: seq[int]          # (the items a list shows now: their places in `items`)
    shownAt: int             # (the `version` they were worked out for)
    unread: int
    subtitle, unreadLabel: string
  CRow = object
    id, depth, hiddenReplies: int
    folded, context: bool
    more: uint32             # (bit L: at depth L a reply of the same parent comes further down)
  RowText = object
    source, left, points, replies, preview, freshText, line, liftKey: string
    fresh: int
  Reader = object
    id: int
    cutTitle, headSource, headLine: string   # (texts of the page's top, made when they change)
    cutRoom, headKey: int
    thread: Discussion
    has, loading: bool
    job: Job[Discussion]
    budget, order: int
    rows: seq[CRow]
    rowsAt: int
    feed: Feed
    findOpen: bool
    find, needle: string
    findTyped: int
    matches: seq[int]
    matchSel: int
    newOnly: bool
    newSince, newCount: int
    docs: Table[int, Doc]
    htmls: Table[int, string]
    htmlsAt: int
    links: Table[int, seq[string]]
    wrapOff: HashSet[int]
    codeSel: Table[int, int]
    counts, title, footer: string
    placed: bool
    mark, onlyBy: string       # (an author whose replies are marked; the only one shown)
    tapRow, tapAt: int         # (the last tap on a reply: a second soon after folds it)
  PvState = object
    state: int               # 0 not asked for, 1 coming, 2 here, 3 none to show
    pv: Preview
    job: Job[Preview]
  Profile = object
    name: string
    job: Job[UserPage]
    page: UserPage
    has: bool
    about: string
    aboutAt: int

var
  dbPath = getEnv("JAMRA_DATABASE", dataDir(AppName) / "reader.sqlite3")
  st = initState()
  stateError = ""              # (the state could not be read: nothing is written over it)
  version = 1                  # (goes up with every change a list or a row's text depends on)
  themeAt = 0                  # (goes up when the colors or the reading type change)
  dirty = false
  dirtyAt = 0
  saveJob: Job[bool]
  dest = dFront
  lists: array[Dest, ListState]
  unreadOnly = false
  keptShown: HashSet[int]      # (read while Unread is on: they stay in the list until it is refreshed)
  listSel = 0                  # (All, Unread: the list's switch)
  trail: seq[Entry]            # (the pages opened in the detail pane; the last is shown)
  toOpen: seq[Entry]           # (pages asked for while a page was being drawn: opened as the next frame starts)
  toGoBack = 0
  reader: Reader
  profile: Profile
  focusRead = false
  rowTexts: Table[int, RowText]
  themeKey: Hash = -1
  hourAt, langAt, darkAt: int
  systemDark: bool
  backText: string
  backColor: Color
  hourNow: int
  systemArabic: bool
  themeWindow, themeText: Color
  listW = 0                    # (the story list's width beside a page, design pixels; 0: not set yet)
  listGrab = 0
  undoWork: proc () {.closure.}
  menuRow = 0                  # (the reply its menu is open for)
  # the search form
  sText, sAuthor, sStory, sPoints, sComments = ""
  sKind, sSort, sSince = 0
  sMore = false
  sError = ""
  sQuery: SearchQuery
  findBox = ""                 # (Find in a collection)
  findOpen = false
  # a download going on
  dlJob: Job[DownloadResult]
  dlId = 0
  dlStop: Atomic[bool]
  dlCount: Atomic[int]         # (the items it has got so far)
  dlShown = (n: -1, text: "")
  # settings
  storage: Job[StorageUse]
  storageText = ""
  askClear = 0                 # (1 temporary, 2 content, 3 history: the question is open)
  askOpen = false
  backupText = ""
  importText, importNote = ""
  importState: ReaderState
  importReady = false
  ruleKind = 0
  ruleDraft: array[3, seq[string]]
  ruleText = ""
  rulesLoaded = false
  topSearch = ""
  draft: Prefs                 # (preferences being tried in Settings: shown, not kept, until applied)
  draftOn = false
  accentBox, backBox = ""
  hexNote = ""
  sFrom, sTo = ""
  onlyDownloads = false        # (Saved shows the discussions kept offline)
  swipe: tuple[id, x, y, mode, dx, frame: int]
  # the member's account
  session: Session
  signOpen, signBusy = false
  acctBox, pwBox, signNote = ""
  signJob: Job[tuple[session: Session, error: string]]
  replyOpen = false
  replyTo = 0
  replyIsComment = false
  replyText, replyNote, replyUnder = ""
  submitOpen = false
  subTitle, subUrl, subText, subNote = ""
  actJob: Job[string]          # (a reply, a vote or a story on its way)
  actKind = 0                  # (1 a reply, 2 a vote, 3 a story)
  webTitle = ""
  webCard: tuple[open: bool, url, site: string, drag, relFrom, relAt: int]   # (a web page: a card over the page)
  webLogged = ""
  backLaterWeb = false
  webDark = -1
  webFrames = 0
  reportOpen = false
  reportText = ""
  followed: HashSet[int]       # (the stories whose new comments are told)
  watchJob: Job[seq[Notice]]
  watchedAt = 0
  splitPos = 0                 # (where the list ends and the discussion begins, pixels; 0: not set yet)
  art: tuple[url: string, job: Job[Article], has: bool, a: Article, html: string, at: int]
  idsJob: Job[ItemsResult]     # (Favourites, Upvoted: their items on the way)
  idsOrder: seq[int]
  listJob: Job[tuple[ids: seq[int], error: string]]
  listTitle = ""               # (what the search list shows instead of a search: "Favourites")
  replyEdit = false            # (the reply sheet changes a comment of the member's)
  askDelete = 0
  askDeleteOpen = false
  voteId = 0
  edge: tuple[on: bool, x, y: int]   # (a finger that came in from the screen's edge: Back)
  langKey = ""
  widgetLine = ""
  sampleHtml = ""              # (Settings: a few lines in the reading text as it is set)
  sampleAt = -1
  accountOpen = false          # (the account's menu, out of its button)
  accountFrom: Rect
  moment: tuple[kind, since: int, name: string]   # (1 signing in, 2 welcome, 3 goodbye: shown over the page)
  previews: Table[string, PvState]   # (the links' cards, by address)
  pvComing: seq[string]
  webBusy = false   # (a story being swiped: mode 1 sideways, 2 not)
  focusOn = 0                  # (the box that takes the keys next: 1 the form, 2 a list's Find, 3 a discussion's)

const
  PublicFeeds = [dFront, dLatest, dBest, dAsk, dShow, dJobs]
  DestNames: array[Dest, string] = ["Front page", "Latest", "Best", "Ask HN", "Show HN", "Jobs",
                                    "Saved for later", "History", "Hidden stories", "Search", "More"]
  DestGlyphs: array[Dest, string] = [nfHome, nfClock, nfStar, nfComment, nfLightbulb, nfBriefcase,
                                     nfBookmark, nfHistory, nfEyeSlash, nfSearch, nfEllipsisH]
  SinceNames = ["Any time", "Past 24 hours", "Past week", "Past month", "Past year"]
  SinceDays = [0, 1, 7, 31, 365]
  BaseReadPx = 15

when defined(jamraCount):
  import std/tables as spotTables
  var spotSums: CountTable[string]
  var spotLast: int
  proc spot(name: string) =
    let n = cast[array[2, int]](getAllocStats())[0]
    spotSums.inc(name, n - spotLast)
    spotLast = cast[array[2, int]](getAllocStats())[0]
  proc spotReport*() =
    spotSums.sort()
    for k, v in spotSums: stderr.writeLine "spot " & k & ": " & $v
else:
  template spot(name: string) = discard

proc feedKind(d: Dest): FeedKind = FeedKind(ord(d))
proc isPublic(d: Dest): bool = d <= dJobs
proc isLibrary(d: Dest): bool = d in {dSaved, dHistory, dHidden}

# ---- what happened, kept for a report -------------------------------------------------------------
#
# A line a step, written to a file at once -- so the steps before a crash are there after it.
# The file of the run before is kept beside it. Nothing of it leaves the device unless the
# reader copies or shares the report (Settings > Diagnostics).

let
  logPath = dbPath.parentDir / "jamra-log.txt"
  logBefore = dbPath.parentDir / "jamra-log-before.txt"
var crumbsOn = true

proc crumb(what: string) =
  if not crumbsOn: return
  try:
    var f: File
    if open(f, logPath, fmAppend):
      f.writeLine(now().format("HH:mm:ss'.'fff") & "  " & what)
      f.close()
  except CatchableError: crumbsOn = false

proc startLog() =
  try:
    createDir(logPath.parentDir)
    if fileExists(logPath):
      # (the run before: its last lines are what a report of a crash needs)
      var lines = readFile(logPath).splitLines
      if lines.len > 400: lines = lines[^400 .. ^1]
      writeFile(logBefore, lines.join("\n"))
    writeFile(logPath, "")
  except CatchableError: crumbsOn = false
  crumb(AppName & " " & AppVersion & " started, retroui " & RetroVersion)

proc diagnostics(): string =
  ## The report: the app, the device, what went wrong (the kit's fault log, Java's last error),
  ## the steps of the run before and of this one.
  result = AppName & " " & AppVersion & " · retroui " & RetroVersion & " · " & now().format("yyyy-MM-dd HH:mm") & "\n"
  for (k, v) in deviceFacts(): result.add k & ": " & v & "\n"
  result.add "web view: " & (if useSystemWebView: "the system's (Android)" else: webEngineNames().join(", ")) & "\n"
  result.add "open links: " & ["in Jamra", "in the browser"][st.prefs.openLinks] & " · appearance " & $st.prefs.appearance & "\n"
  let faults = peekFaults()
  result.add "\n== Faults ==\n" & (if faults.len > 0: faults else: "(none logged)\n")
  if javaError().len > 0: result.add "Java: " & javaError() & "\n"
  result.add "\n== The run before ==\n"
  try: result.add (if fileExists(logBefore): readFile(logBefore) else: "(none)")
  except CatchableError: result.add "(could not be read)"
  result.add "\n\n== This run ==\n"
  try: result.add readFile(logPath)
  except CatchableError: result.add "(could not be read)"

proc touchState() =
  ## The reader's state changed: lists follow, and it is written soon.
  inc version
  dirty = true
  dirtyAt = ui.now
  wakeIn(900)

var noEntry: Entry

proc current(): lent Entry =
  ## The page shown (itself, not a copy: it is asked for many times a frame).
  if trail.len > 0: result = trail[^1]
  else: result = noEntry

proc shape(): Shape =
  if ui.w >= dp(600) and ui.w < dp(960) and ui.h <= dp(500): shStrip
  elif ui.w < dp(760): shPhone
  elif ui.w < dp(1120): shRail
  else: shWide

proc onePane(): bool = shape() in {shPhone, shStrip}

# ---- colors and type ------------------------------------------------------------------------------

proc hexColor(h: string): Color =
  try: color(parseHexInt(h[1 .. 2]), parseHexInt(h[3 .. 4]), parseHexInt(h[5 .. 6]))
  except CatchableError: color(0xC4, 0x50, 0x1B)

proc hexOf(c: Color): string =
  "#" & toHex(int(c.r), 2) & toHex(int(c.g), 2) & toHex(int(c.b), 2)

proc prefs(): ptr Prefs =
  ## The preferences shown: those being tried in Settings, else the ones kept (themselves, not a
  ## copy of them: they are read many times a frame).
  if draftOn: addr draft else: addr st.prefs

var ages: Table[int, string]
var agesMinute: int64

proc ageKept(id: int; time: int64): lent string =
  ## "3 hours ago" for an item: made once a minute, not for every reply of every frame.
  let m = nowUnix() div 60
  if m != agesMinute or ages.len > 6000:
    agesMinute = m
    ages.clear()
  if id notin ages: ages[id] = ageText(time, nowUnix())
  ages[id]

var barHs: array[4, int]        # (each bar's height, as it was laid out the frame before)
var barInk: Color               # (the color of words on the bar being drawn)

template onBar(slot: int; main: bool; body: untyped) =
  ## A row of the app's own tools on the look's bar: the title bar's face under the app's bar
  ## and a page's (`main`: Gloss's glossy bar, Glass's pane, Harmony the window), a tool bar's
  ## under a pane's tools. Words on it take `barInk`.
  block:
    let by = layoutY()
    let clip = clipRect()
    let h = if barHs[slot] > 0: barHs[slot] else: dp(48)
    # (as wide as its pane -- to the window's edge where the pane ends there --, up to the
    # window's top when nothing is over it)
    let (bx, _) = layoutOrigin()
    let top = if by - clip.y <= dp(14): clip.y else: by - dp(4)
    let left = if bx - clip.x <= dp(20): clip.x else: bx - dp(6)
    let right = if clip.x + clip.w - (bx + layoutWidth()) <= dp(20): clip.x + clip.w else: bx + layoutWidth() + dp(6)
    let band = rect(left, top, right - left, by + h + dp(4) - top)
    if main:
      titleBar(band, true)
      barInk = titleColors(true).fg
      if glossLook(): glossBarShadow(band)
      elif modernGlass(): hline(band.x, band.y + band.h - 1, band.w, glassHair())
    else:
      barFace(band)
      barInk = ui.theme.text
      if not flatLook(): hline(band.x, band.y + band.h - 1, band.w, mixColor(ui.theme.window, ui.theme.text, 0.18))
    body
    let used = layoutY() - by
    if used != barHs[slot]:
      barHs[slot] = used
      ui.redraw = true
    if not flatLook(): space(dp(6))


proc onTool(caption, tip: string; on: bool; size = 1.0): bool =
  ## A tool button that is switched on or off: on, a ring of the accent round its face (the kit's
  ## `down` draws 3.1's dithering there, which is not this look's).
  # (a glyph: a tool button, its glyph in the accent when on; words: a button -- Glass draws a
  # tool button's face round, for a glyph)
  if caption.len > 0 and caption[0] < '\x80': result = button(caption)
  else: result = toolButton(caption, tip, size = size, checked = on)
  if on:
    let b = inset(ui.lastRect, max(1, dp(1)))
    roundFrame(b, float(min(b.w, b.h)) / 2, float(max(1, dp(2))), accentColor())

const InBrowser = defined(wasm)
  ## Jamra as a web page: a browser lets a page ask only the sites that allow it -- the Hacker
  ## News API and the search do; Hacker News's own forms (sign in, reply, vote) and other sites'
  ## pages (link cards, reader mode) do not, so those parts are left out there.

# ---- a finger or a mouse, on a desktop --------------------------------------------------------------
#
# A phone's or a tablet's app knows a finger from a mouse by itself. A desktop's window is given
# both as a mouse's presses, so a finger's drag selected instead of scrolling: Jamra says which it
# is -- the reader's choice in Settings, else, on Windows, what the system shows (it hides the
# mouse's pointer while a finger or a pen is used).

when defined(windows):
  type CursorInfo {.pure.} = object
    cbSize, flags: uint32
    hCursor: pointer
    x, y: int32
  proc GetCursorInfo(info: ptr CursorInfo): int32 {.stdcall, dynlib: "user32", importc.}
  proc GetSystemMetrics(index: int32): int32 {.stdcall, dynlib: "user32", importc.}

var pointingNow = -1      # what was last said to the kit: 0 a mouse, 1 fingers; -1 nothing yet

proc followPointing() =
  ## Says to the kit whether the screen is touched or a mouse's, when that changes.
  when defined(android) or defined(ios) or defined(wasm): discard
  else:
    var want = -1
    case prefs().pointing
    of 1: want = 1
    of 2: want = 0
    else:
      when defined(windows):
        const SmDigitizer = 94'i32          # (SM_DIGITIZER: 0x01 a touch screen built in, 0x02 one plugged in)
        if (GetSystemMetrics(SmDigitizer) and 0x03) != 0:
          var ci = CursorInfo(cbSize: uint32(sizeof(CursorInfo)))
          if GetCursorInfo(addr ci) != 0:
            if (ci.flags and 2) != 0: want = 1        # (CURSOR_SUPPRESSED: a finger or a pen is in use)
            elif (ci.flags and 1) != 0: want = 0      # (CURSOR_SHOWING: the mouse)
          if want < 0 and pointingNow < 0: want = 1   # (a touch screen, nothing used yet: fingers)
    if want >= 0 and want != pointingNow:
      pointingNow = want
      setTouchScreen(want == 1)
      crumb("pointing: " & (if want == 1: "fingers" else: "a mouse"))
      ui.redraw = true

var
  voteBack = false                 # (the vote asked for takes one back)
  selectOpen = false               # (the sheet a text is selected in)
  selectTitle, selectText = ""
  linksOpen = false                # (the sheet of a reply's links)
  linkChoices, linkShown: seq[string]

proc selectFrom(title, text: string) =
  selectTitle = title
  selectText = text
  selectOpen = true

var sideW = 0        # (the side column's width, measured again when the look or the language changes)

proc luminance(c: Color): float =
  (0.2126 * c.r.float + 0.7152 * c.g.float + 0.0722 * c.b.float) / 255

proc applyTheme() =
  ## The Harmony look in the reader's colors: light, dark or as the system is, their accent.
  let p {.cursor.} = prefs()[]
  if p.background != backText or backText.len == 0:
    backText = p.background
    backColor = hexColor(p.background)
  let back = backColor
  if ui.now - darkAt > 1000 or darkAt == 0:
    darkAt = max(1, ui.now)                    # (the system's look asked once a second)
    systemDark = systemDarkMode()
  let dark = case p.appearance
             of 1: false
             of 2: true
             of 3: luminance(back) < 0.42
             else:
               # (the system's, or -- between the hours the reader set -- dark)
               if ui.now - hourAt > 20_000 or hourAt == 0:
                 hourAt = max(1, ui.now)      # (the clock's hour asked now and then, not each frame)
                 hourNow = now().hour
               let h = hourNow
               systemDark or (p.nightFrom != p.nightTo and
                 (if p.nightFrom < p.nightTo: h >= p.nightFrom and h < p.nightTo
                  else: h >= p.nightFrom or h < p.nightTo))
  var key = hash(dark) !& hash(p.appearance) !& hash(p.background) !& hash(p.accent) !& hash(p.textSize)
  key = !$(key !& hash(p.lineSpacing) !& hash(p.trueBlack) !& hash(p.readFont) !& hash(p.look))
  # the interface's language: the reader's choice, else the system's
  let lang = case p.language
             of 1: "en"
             of 2: "ar"
             else:
               if ui.now - langAt > 20_000 or langAt == 0:
                 langAt = max(1, ui.now)
                 systemArabic = systemLanguage().toLowerAscii.startsWith("ar")
               (if systemArabic: "ar" else: "en")
  if lang != langKey:
    langKey = lang
    if lang == "ar": setUiLanguage("ar", Arabic) else: setUiLanguage("")
    inc version
    sideW = 0
    ui.redraw = true
  # (the colors are Jamra's own: if anything put others in their place -- the system's light
  # ones came back as a web page opened -- they are set again)
  if key == themeKey and ui.theme.window == themeWindow and ui.theme.text == themeText: return
  let putBack = key == themeKey
  themeKey = key
  let acc = hexColor(p.accentHex)
  var sc = if dark: SchemeColors(accent: acc, paper: color(0x1E, 0x1D, 0x1C), ink: color(0xF3, 0xF0, 0xEB), dark: true)
           else: SchemeColors(accent: acc, paper: color(0xF4, 0xF2, 0xEE), ink: color(0x1D, 0x1B, 0x19), dark: false)
  if p.appearance == 3: sc.paper = back
  elif dark and p.trueBlack: sc.paper = color(0, 0, 0)
  # (said opaque outright: while a web page is shown on Android the app's picture is see-through
  # and its alpha kept -- a color with none said was taken for clear there, and the window
  # showed the white behind it under dark's light words)
  sc.paper = withAlpha(sc.paper, 255)
  sc.ink = withAlpha(sc.ink, 255)
  sc.accent = withAlpha(sc.accent, 255)
  crumb("colors: dark " & $dark & ", appearance " & $p.appearance & (if putBack: " (put back: something had changed them)" else: ""))
  # the look: Harmony's flat one in Jamra's own colors, or another of the kit's in its own light
  # or dark ones with Jamra's accent (and its background, when the reader chose one)
  const Looks = [lookHarmony, lookGlass, lookGloss, lookWeb]
  let look = Looks[clamp(p.look, 0, Looks.high)]
  if uiLook != look: setLook(look)
  if look == lookHarmony: ui.theme = schemeOf(sc)
  else:
    var t = case look
            of lookGlass: (if dark: GlassDark else: GlassLight)
            of lookGloss: (if dark: GlossDark else: GlossLight)
            else: (if dark: WebDark else: WebLight)
    let onAccent = if luminance(sc.accent) > 0.6: color(0x1D, 0x1B, 0x19) else: color(255, 255, 255)
    t.select = sc.accent
    t.selectText = onAccent
    t.link = sc.accent
    t.accent = sc.accent
    t.accentText = onAccent
    if p.appearance == 3 or (dark and p.trueBlack): t.window = sc.paper
    t.window = withAlpha(t.window, 255)
    t.text = withAlpha(t.text, 255)
    ui.theme = t
  # the band under the system's status bar is the window's own color in every look (the kit's
  # default, the title bar's darker, showed as a gray band over a white window); Gloss's side
  # menu its charcoal, not the accent's hue
  mobileStyle.statusBar = withAlpha(ui.theme.window, 255)
  mobileStyle.sideMenu = if look == lookGloss: color(44, 45, 48) else: Color()
  sideW = 0
  themeWindow = ui.theme.window
  themeText = ui.theme.text
  inc themeAt
  ui.redraw = true

proc htmlColors(): HtmlColors =
  let t = ui.theme
  HtmlColors(text: hexOf(t.text), muted: hexOf(secondaryText()), link: hexOf(flatInk()),
             rule: hexOf(mixColor(t.window, t.text, 0.35)),
             mark: hexOf(mixColor(t.window, accentColor(), 0.45)), markText: hexOf(t.text),
             codeBack: hexOf(mixColor(t.window, t.text, 0.08)),
             font: ["", "serif", "monospace"][prefs().readFont], dir: "ltr")   # (Hacker News is written in English)

proc readBlock(html: string; pick = false): HtmlEvent {.discardable.} =
  ## A reply's, a story's or an article's text. `pick`: its words are chosen as a page's are --
  ## dragged over with the mouse, a word held with a finger, then Copy (the kit's, 0.99.43). Not
  ## in a discussion: a block in a `feed`'s row is not given the press as of 0.99.44, so a
  ## reply's text is chosen in its "Select text" sheet.
  htmlBlock(html, selectable = pick)

proc readPx(): int = BaseReadPx * prefs().textSize div 100

# ---- messages, undo -------------------------------------------------------------------------------

proc say(msg: string; undo: proc () {.closure.} = nil) =
  undoWork = undo
  showSnackbar(msg, if undo != nil: "Undo" else: "", 6000)

proc copyText(text, what: string) =
  putClipboardText(text)
  say(what & " copied")

proc shareLink(title, url: string) =
  ## The system's share sheet; where there is none, the link is copied.
  if not share(text = title, url = url, title = title): copyText(url, "Link")

# ---- the story lists ------------------------------------------------------------------------------

proc textsOf(it: Item): lent RowText =
  ## A row's words, made once for an item (again when the lists change).
  if it.id notin rowTexts:
    if rowTexts.len > 4000: rowTexts.clear()
    var r = RowText(source: sourceText(it))
    let age = ageText(it.time, nowUnix())
    r.left = if it.by.len > 0 and age.len > 0: it.by & " · " & age else: it.by & age
    if it.kind notin {ikJob, ikComment}:
      r.points = $it.score
      r.replies = $it.descendants
    if it.kind == ikComment: r.preview = parseHtml(it.text).preview(180)
    r.line = r.source & " · " & r.left
    rowTexts[it.id] = r
  rowTexts[it.id]

proc startFeed(d: Dest; page: int; policy: Policy) =
  ## Asks for a page of a public feed (on a worker).
  if lists[d].job != nil and lists[d].job.running: return
  let path = dbPath
  let kind = feedKind(d)
  let known = if page > 0: lists[d].ids else: @[]
  lists[d].asked = true
  lists[d].error = ""
  lists[d].feed.error = ""
  if page == 0 and lists[d].loaded: lists[d].feed.refreshing = true
  else: lists[d].feed.loading = true
  lists[d].job = job(proc (): FeedPage = loadFeed(path, kind, page, policy, known))

proc takeFeed(d: Dest) =
  ## A page asked for has come: into the list.
  template L: untyped = lists[d]
  if L.job == nil or not L.job.ended: return
  L.feed.refreshing = false
  L.feed.loading = false
  if L.job.failed:
    L.error = L.job.error
    L.job = nil
    if not L.loaded: L.feed.error = L.error
    return
  let p = L.job.take
  L.job = nil
  L.error = p.error
  if p.source == srcMissing:
    if not L.loaded: L.feed.error = (if p.error.len > 0: p.error else: "The feed could not be loaded.")
    else: say("Could not refresh: " & p.error)
    return
  if p.page == 0:
    L.items = p.items
    L.failed = p.failed
    L.ids = p.ids
    rowTexts.clear()
    keptShown.clear()
  else:
    var have = initHashSet[int]()
    for it in L.items: have.incl it.id
    for it in p.items:
      if it.id notin have: L.items.add it
    L.failed.add p.failed
  L.page = p.page
  L.source = p.source
  if p.at > 0: L.at = p.at
  L.loaded = true
  inc version

proc hasMore(d: Dest): bool =
  if isPublic(d): (lists[d].page + 1) * PageSize < lists[d].ids.len
  elif d == dSearch: lists[d].page + 1 < lists[d].pages
  else: false

proc startSearch(page: int; policy = poCacheFirst) =
  template L: untyped = lists[dSearch]
  if L.sjob != nil and L.sjob.running: return
  let path = dbPath
  let q = sQuery
  L.asked = true
  L.error = ""
  L.feed.error = ""
  if page == 0:
    L.items.setLen 0
    L.loaded = false
    inc version
  L.feed.loading = true
  L.page = page
  L.sjob = job(proc (): SearchResult = runSearch(path, q, page, policy))

proc takeSearch() =
  template L: untyped = lists[dSearch]
  if L.sjob == nil or not L.sjob.ended: return
  L.feed.loading = false
  if L.sjob.failed:
    L.feed.error = L.sjob.error
    L.sjob = nil
    return
  let r = L.sjob.take
  L.sjob = nil
  if r.source == srcMissing:
    L.feed.error = if r.error.len > 0: r.error else: "The search could not be run."
    return
  L.items.add r.page.hits
  L.pages = r.page.pages
  L.total = r.page.total
  L.source = r.source
  L.loaded = true
  inc version

proc libraryIds(d: Dest): seq[int] =
  case d
  of dSaved:
    if onlyDownloads:
      var ids: seq[int]
      for id in st.downloads.keys: ids.add id
      ids
    else: st.saved
  of dHistory: st.history
  of dHidden: st.hidden
  else: @[]

proc refreshShown(d: Dest) =
  ## Works out which items the list shows (the filters, Find), once for each change.
  template L: untyped = lists[d]
  if L.shownAt == version: return
  L.shownAt = version
  L.shown.setLen 0
  L.unread = 0
  if isLibrary(d):
    L.items.setLen 0
    let words = findBox.toLowerAscii.splitWhitespace
    for id in libraryIds(d):
      if id notin st.heads: continue
      let it = itemOf(id, st.heads[id])
      if findOpen and words.len > 0:
        let hay = (it.title & " " & it.by & " " & domainOf(it.url)).toLowerAscii
        var all = true
        for w in words:
          if w notin hay: all = false
        if not all: continue
      L.items.add it
    for i in 0 ..< L.items.len: L.shown.add i
    L.loaded = true
  else:
    for i in 0 ..< L.items.len:
      if not st.shownIn(L.items[i]): continue
      let unread = not st.isRead(L.items[i].id)
      if unread: inc L.unread
      if unreadOnly and not unread and L.items[i].id != reader.id and L.items[i].id notin keptShown: continue
      L.shown.add i
  # the line under the title
  if d == dSearch:
    L.subtitle = if not L.loaded: "" else: plural(L.total, "result", "results")
  elif isLibrary(d):
    L.subtitle = plural(L.shown.len, "story", "stories")
  else:
    L.subtitle = plural(L.shown.len, "story", "stories")
    if L.loaded:
      L.subtitle.add(case L.source
                     of srcStale: " · Offline copy"
                     of srcCache: " · Kept copy"
                     else: " · Updated")
  L.unreadLabel = if L.unread > 0: tr("Unread") & "  " & $L.unread else: "Unread"

# ---- opening things -------------------------------------------------------------------------------

proc leaveReader() =
  ## The discussion shown is about to give way: its place is kept.
  if reader.has and reader.rows.len > 0 and not reader.findOpen and not reader.newOnly:
    let top = clamp(reader.feed.first - 1, 0, reader.rows.len - 1)
    if reader.feed.first > 1: st.place[reader.id] = reader.rows[top].id
    else: st.place.del reader.id
    dirty = true
    dirtyAt = ui.now

proc loadReader(policy = poCacheFirst) =
  let path = dbPath
  let id = reader.id
  let budget = reader.budget
  reader.loading = true
  reader.feed.error = ""
  if reader.has: reader.feed.refreshing = true else: reader.feed.loading = true
  reader.job = job(proc (): Discussion = loadThread(path, id, budget, policy))

proc showEntry(e: Entry) =
  if e.kind in {dkThread, dkProfile} and not (e.kind == dkThread and e.id == reader.id): leaveReader()
  case e.kind
  of dkThread:
    if reader.id != e.id or not reader.has:   # (back from an article: the discussion as it was)
      reader = Reader(id: e.id, budget: FirstBudget, order: reader.order)
      loadReader()
  of dkProfile:
    profile = Profile(name: e.user)
    let path = dbPath
    let name = e.user
    profile.job = job(proc (): UserPage = loadUser(path, name, poCacheFirst))
  else: discard

proc push(e: Entry) =
  ## Opens a page in the detail pane -- as the next frame starts: a page is never changed under
  ## the code that is drawing it (a link tapped in a reply opens another discussion).
  toOpen.add e
  ui.redraw = true

proc pushNow(e: Entry) =
  if trail.len > 0 and trail[^1] == e: return
  crumb("open " & $e.kind & " " & (if e.user.len > 0: e.user else: $e.id))
  # (settings and the keys are places, not history: one of each)
  if e.kind in {dkSettings, dkKeys}:
    var i = 0
    while i < trail.len:
      if trail[i].kind == e.kind: trail.delete(i) else: inc i
  trail.add e
  if trail.len > 24: trail.delete(0)
  showEntry(e)
  ui.redraw = true

proc openItem(id: int) = push(Entry(kind: dkThread, id: id))
proc openUser(name: string) = push(Entry(kind: dkProfile, user: name))

proc closeWeb() =
  ## The web page's card put away: the page it was over is as it was left.
  if not webCard.open: return
  crumb("web: closing")
  webCard.open = false
  webCard.drag = 0
  webClose("article")
  crumb("web: closed")
  ui.redraw = true

proc goBack(): bool =
  ## The page before, in the detail pane: false when there was none.
  if webCard.open:
    crumb("web: back")
    if webGoBack("article"): return true      # (the page before, in the web page shown)
    closeWeb()
    return true
  if trail.len == 0: return false
  leaveReader()
  trail.setLen(trail.len - 1)
  focusRead = false
  if trail.len > 0:
    if trail[^1].kind != dkThread or trail[^1].id != reader.id: showEntry(trail[^1])
  else: reader = Reader(order: reader.order)
  ui.redraw = true
  true

proc backLater() =
  ## Back, from inside a page: done as the next frame starts.
  inc toGoBack
  ui.redraw = true

proc pageBar(title: string) =
  ## A page's bar with its way back: the kit's navigation bar, in the look now.
  if navBar(title, back = "Back") == npBack: backLater()

proc applyNavigation() =
  while toGoBack > 0:
    dec toGoBack
    discard goBack()
  if toOpen.len > 0:
    let all = toOpen
    toOpen.setLen 0
    for e in all: pushNow(e)

proc webHere(): bool =
  ## This system can show a web page inside the app: Android's and iOS's own web view (reached
  ## through the system), or an engine the kit found on a desktop.
  webAvailable() or getEnv("JAMRA_FORCE_WEB") == "1"   # (the last: a test's)

proc openLink(url: string) =
  ## A link in a text: Hacker News's own items and profiles open here, the rest in the browser.
  let safe = safeLink(url)
  if safe.len == 0:
    say("That link cannot be opened.")
    return
  let h = parseHnLink(safe)
  case h.kind
  of lkItem: openItem(h.id)
  of lkUser: openUser(h.user)
  of lkNone:
    # (Hacker News's own pages always in Jamra; the rest as the reader chose -- but a file, which
    # a page's view does not show, goes to the system: its viewer, or the browser's download)
    if isFileLink(safe):
      if openUrl(safe): say("Opened outside Jamra: " & domainOf(safe)) else: copyText(safe, "Link")
    elif (prefs().openLinks == 0 or domainOf(safe) == "news.ycombinator.com") and webHere():
      webTitle = ""
      webCard = (true, safe, domainOf(safe), 0, 0, 0)       # (over the page it was opened from, which stays as it is)
      ui.redraw = true
    elif not openUrl(safe): copyText(safe, "Link")

proc submitSearch(text: string) =
  ## The search box's Enter: a pasted Hacker News link opens; else the search runs.
  let t = text.strip
  let h = parseHnLink(t)
  if h.kind == lkItem:
    openItem(h.id)
    return
  if h.kind == lkUser:
    openUser(h.user)
    return
  sError = ""
  if t.len > MaxSearchText:
    sError = "A search can be " & $MaxSearchText & " characters at most."
    return
  var q = SearchQuery(text: t, kind: SearchKind(sKind), byDate: sSort == 1, sinceDays: SinceDays[sSince])
  let a = sAuthor.strip.strip(chars = {'@'})
  if a.len > 0:
    if not validUser(a):
      sError = "An author's name is 2 to 15 letters, digits, - or _."
      sMore = true
      return
    q.author = a
  if sStory.strip.len > 0:
    let l = parseHnLink(sStory)
    if l.kind == lkItem: q.story = l.id
    else:
      try: q.story = parseInt(sStory.strip)
      except ValueError:
        sError = "The discussion is an item's number or its Hacker News link."
        sMore = true
        return
  for (src, dst) in [(sPoints, addr q.minPoints), (sComments, addr q.minComments)]:
    if src.strip.len > 0:
      try: dst[] = max(0, parseInt(src.strip))
      except ValueError:
        sError = "Points and comments are whole numbers."
        sMore = true
        return
  q.fromTime = parseDay(sFrom)
  q.toTime = parseDay(sTo, endOfDay = true)
  if q.fromTime < 0 or q.toTime < 0 or (q.toTime > 0 and q.fromTime > q.toTime):
    sError = "Dates are written 2026-03-09 (UTC), the first not after the last."
    sMore = true
    return
  if q.text.len == 0 and q.author.len == 0 and q.story == 0:
    sError = "Type what to search for."
    return
  sQuery = q
  listTitle = ""
  if t.len > 0:
    st.addRecent(t)
    touchState()
  dest = dSearch
  startSearch(0)

# ---- the member's account -------------------------------------------------------------------------

proc askSignIn(why = "") =
  if InBrowser:
    say("Signing in, replying and voting need Jamra's app: a web page may not use Hacker News's forms.")
    return
  signNote = why
  pwBox = ""
  if acctBox.len == 0: acctBox = session.user
  signOpen = true
  focusFirstText(inDialog = true)

proc startReply(parent: int; isComment: bool; under: string) =
  if not session.signedIn:
    askSignIn("Sign in to reply.")
    return
  if replyTo != parent or replyEdit: replyText = ""
  replyEdit = false
  replyTo = parent
  replyIsComment = isComment
  replyUnder = under
  replyNote = ""
  replyOpen = true
  focusFirstText(inDialog = true)

proc startVote(id: int) =
  if not session.signedIn:
    askSignIn("Sign in to vote.")
    return
  if actJob != nil and actJob.running: return
  voteId = id
  voteBack = id in st.voted           # (voted already: the vote is taken back)
  let (s, back) = (session, voteBack)
  actKind = 2
  actJob = job(proc (): string = (if back: unvote(s, id) else: upvote(s, id)))

proc signOut() =
  moment = (3, ui.now, session.user)
  haptic(hTap)
  session = Session()
  deleteSecret(AppName, "hn-session")
  deleteSecret(AppName, "hn-user")

proc takeAccount() =
  ## What the account's work on the workers has answered.
  if signJob != nil and signJob.ended:
    signBusy = false
    if signJob.failed:
      moment.kind = 0
      askSignIn(signJob.error)
    else:
      let r = signJob.take
      if r.error.len > 0:
        moment.kind = 0
        askSignIn(r.error)
      else:
        session = r.session
        moment = (2, ui.now, session.user)
        haptic(hSuccess)
        if not (saveSecret(AppName, "hn-session", session.cookie) and saveSecret(AppName, "hn-user", session.user)):
          say("Signed in until Jamra closes: the system keeps no secrets here")
    signJob = nil
  if actJob != nil and actJob.ended:
    let err = if actJob.failed: actJob.error else: actJob.take
    actJob = nil
    if err == SignedOut:
      session.cookie = ""
      deleteSecret(AppName, "hn-session")
      askSignIn(SignedOut)
    case actKind
    of 1:
      if err.len == 0:
        replyText = ""
        replyTo = 0
        say("Posted")
        if current().kind == dkThread: loadReader(poRefresh)
      else:
        replyNote = err
        if err != SignedOut: replyOpen = true      # (what was written is still in the sheet)
    of 2:
      if err.len == 0:
        if voteBack: st.voted.excl voteId else: st.voted.incl voteId
        touchState()
        haptic(hSuccess)
        rowTexts.clear()
      say(if err.len > 0: err elif voteBack: "Vote taken back" else: "Voted up")
    of 4:
      if err.len == 0:
        say("Deleted")
        if current().kind == dkThread: loadReader(poRefresh)
      else: say(err)
    of 3:
      if err.len == 0:
        (subTitle, subUrl, subText) = ("", "", "")
        say("Story submitted")
        if dest == dLatest: startFeed(dLatest, 0, poRefresh)
      else:
        subNote = err
        if err != SignedOut: submitOpen = true
    else: discard
    actKind = 0

proc accountButton() =
  ## The account, where the page's tools are: Sign in, or the member's face with its menu.
  if InBrowser: space(0)             # (no account in a web page: see `InBrowser`)
  elif signBusy: spinner(dp(20))
  elif session.signedIn:
    if avatar(session.user, 26):
      accountFrom = ui.lastRect
      accountOpen = true
    tooltip("Signed in as " & session.user)
  elif onePane():
    if toolButton(nfUser, "Sign in to Hacker News: reply, vote, submit", size = 1.2): askSignIn()
  elif toolButton("Sign in", "Sign in to Hacker News: reply, vote, submit"): askSignIn()

proc accountMenu() =
  case actionSheet(accountOpen, session.user, ["My profile", "Submit a story", "Sign out"], destructive = 2,
                   message = "Signed in to Hacker News", anchor = accountFrom)
  of 0: openUser(session.user)
  of 1:
    subNote = ""
    submitOpen = true
    focusFirstText(inDialog = true)
  of 2: signOut()
  else: discard

proc ease(t: float): float =
  let u = clamp(t, 0.0, 1.0)
  1 - (1 - u) * (1 - u) * (1 - u)

proc accountMoment() =
  ## Signing in, signed in, signed out, said over the page for a moment: a ring going round
  ## the member's initial while Hacker News answers; closing into a whole one with a check as
  ## it does; unwinding as the member leaves. A card that rises in and sinks away.
  if moment.kind == 0: return
  if moment.since < 0: moment.since = ui.now
  let still = reducedMotion()
  let age = ui.now - moment.since
  let life = case moment.kind
             of 2: 1700
             of 3: 1300
             else: high(int)
  if age >= life:
    moment.kind = 0
    ui.redraw = true
    return
  let coming = if still: 1.0 else: ease(age / 240)
  let going = if still or life == high(int): 0.0 else: ease((age - (life - 260)) / 260)
  let shown = coming * (1 - going)
  pushLayer(LayerPopup)
  fill(rect(0, 0, ui.w, ui.h), withAlpha(color(0, 0, 0), int(70 * shown)))
  let (cw, ch) = (dp(250), dp(190))
  let card = rect((ui.w - cw) div 2, (ui.h - ch) div 2 + int(float(dp(26)) * (1 - shown)), cw, ch)
  if shown > 0.05:
    cardFace(card, 22.0, elevation = 2)
    let (cx, cy) = (float(card.x + cw div 2), float(card.y + dp(74)))
    let rad = float(dp(34))
    let w = float(dp(4))
    let part = float(age mod 1000) / 1000.0
    let track = mixColor(ui.theme.window, ui.theme.text, 0.12)
    var words = ""
    case moment.kind
    of 1:
      words = "Signing in…"
      disc(cx, cy, rad - w * 1.6, mixColor(flatCard(), accentColor(), 0.18))
      ring(cx, cy, rad, w, track)
      let a = -PI / 2 + 2 * PI * (if still: 0.2 else: part)
      arc(cx, cy, rad, a, a + PI * 0.8, w, accentColor())
    of 2:
      words = "Welcome, " & moment.name
      let t = if still: 1.0 else: ease(age / 520)
      disc(cx, cy, (rad - w * 1.6) * (0.85 + 0.15 * t), mixColor(flatCard(), goodColor(), 0.22))
      ring(cx, cy, rad, w, track)
      arc(cx, cy, rad, -PI / 2, -PI / 2 + 2 * PI * t, w, goodColor())
      # the check, drawn as the ring closes: its short stroke, then its long one
      let k = if still: 1.0 else: ease((age - 300) / 380)
      if k > 0:
        let u = rad * 0.38
        let (ax, ay) = (cx - u, cy + u * 0.05)
        let (bx, by) = (cx - u * 0.25, cy + u * 0.75)
        let (ex, ey) = (cx + u * 1.05, cy - u * 0.7)
        let k1 = min(1.0, k * 2)
        let k2 = clamp(k * 2 - 1, 0.0, 1.0)
        for o in -1 .. 1:
          line(int(ax), int(ay) + o, int(ax + (bx - ax) * k1), int(ay + (by - ay) * k1) + o, goodColor())
          if k2 > 0: line(int(bx), int(by) + o, int(bx + (ex - bx) * k2), int(by + (ey - by) * k2) + o, goodColor())
    else:
      words = "Signed out"
      let t = if still: 1.0 else: ease(age / 700)
      disc(cx, cy, (rad - w * 1.6) * (1 - 0.35 * t), mixColor(flatCard(), ui.theme.text, 0.10))
      ring(cx, cy, rad, w, track)
      if t < 1: arc(cx, cy, rad, -PI / 2 + 2 * PI * t, 3 * PI / 2, w, secondaryText())
    if moment.kind != 2 and moment.name.len > 0:
      let st = style(bold = true, size = 1.5)
      text(int(cx), int(cy) - lineHeight(st) div 2, moment.name[0 .. 0].toUpperAscii, ui.theme.text, alCenter, st)
    text(card.x + cw div 2, card.y + dp(132), words, ui.theme.text, alCenter, style(bold = true, size = 1.1))
    if moment.kind == 3:
      text(card.x + cw div 2, card.y + dp(156), "See you, " & moment.name, secondaryText(), alCenter, style(size = 0.85))
    elif moment.kind == 2:
      text(card.x + cw div 2, card.y + dp(156), "Reply, vote and submit are yours", secondaryText(), alCenter,
           style(size = 0.85))
  popLayer()
  if not still or moment.kind != 1: wakeIn(16)
  ui.redraw = true

proc textSheets() =
  ## A text to select from -- a reply's or a story's, in a box of the system's kind: its words
  ## are selected with the mouse or a finger's handles and copied -- and the links of a reply,
  ## to choose one of (a finger finds a line of a list sooner than a word in a text).
  if beginModalSheet(selectOpen, "Select text", done = "Copy all"):
    if selectTitle.len > 0: label(selectTitle, 0.85, color = secondaryText())
    editArea(selectText, lines = (if onePane(): 12 else: 16), readOnly = true)
    label("Select with the mouse, or hold a finger on a word. Copy all takes the whole text.", 0.85,
          color = secondaryText())
    if endModalSheet(selectOpen) == shDone: copyText(selectText, "Text")
  if linksOpen or linkShown.len > 0:
    if linksOpen and linkShown.len != linkChoices.len:
      linkShown.setLen 0
      for l in linkChoices: linkShown.add (if l.len > 64: l[0 .. 60] & "…" else: l)
    let c = actionSheet(linksOpen, "Links in this comment", linkShown, message = "")
    if c >= 0 and c < linkChoices.len: openLink(linkChoices[c])
    if not linksOpen: linkShown.setLen 0

proc accountSheets() =
  ## The sheets to sign in, to reply and to submit a story.
  if beginModalSheet(signOpen, "Sign in to Hacker News", done = "Sign in",
                     doneEnabled = acctBox.strip.len > 0 and pwBox.len > 0):
    if signNote.len > 0: noticeCard(nfUser, "Hacker News", signNote, bkInfo)
    form(100):
      field("&Name:"): edit(acctBox, maxLen = 15)
      field("&Password:"): edit(pwBox, password = true, maxLen = 72)
    label("Your password goes to news.ycombinator.com over HTTPS, once, and is not kept. Jamra keeps " &
          "the session Hacker News answers with, in the system's keyring, until you sign out.",
          0.85, color = secondaryText())
    if endModalSheet(signOpen) == shDone:
      let (u, pw) = (acctBox.strip, pwBox)
      pwBox = ""
      signBusy = true
      moment = (1, ui.now, u)
      signJob = job(proc (): tuple[session: Session, error: string] = login(u, pw))
    elif not signOpen: pwBox = ""
  if beginModalSheet(replyOpen, (if replyEdit: "Edit your comment" elif replyIsComment: "Reply" else: "Add a comment"),
                     done = (if replyEdit: "Save" else: "Post"),
                     doneEnabled = replyText.strip.len > 0 and actJob == nil):
    if replyUnder.len > 0: label(replyUnder, 0.85, color = secondaryText())
    if replyNote.len > 0: noticeCard(nfBan, "Not posted", replyNote, bkWarning)
    editArea(replyText, lines = 9)
    label("As " & session.user & ". A blank line starts a paragraph; *asterisks* make italics; " &
          "lines indented two spaces are code.", 0.85, color = secondaryText())
    if endModalSheet(replyOpen) == shDone:
      let (s, id, isC, text, editing) = (session, replyTo, replyIsComment, replyText, replyEdit)
      actKind = 1
      actJob = job(proc (): string = (if editing: editComment(s, id, text) else: reply(s, id, isC, text)))
  case alertBox(askDeleteOpen, "Delete your comment?", "Hacker News removes it for everyone. This cannot be undone.",
                ["Cancel", "Delete"], cancel = 0)
  of 1:
    let (s, id) = (session, askDelete)
    actKind = 4
    actJob = job(proc (): string = deleteComment(s, id))
  else: discard
  if beginModalSheet(submitOpen, "Submit a story", done = "Submit",
                     doneEnabled = subTitle.strip.len > 0 and (subUrl.strip.len > 0 or subText.strip.len > 0) and
                                   actJob == nil):
    if subNote.len > 0: noticeCard(nfBan, "Not submitted", subNote, bkWarning)
    form(70):
      field("&Title:"): edit(subTitle, maxLen = 80)
      field("&Link:"): edit(subUrl, hint = "https://")
    label("Or a text, for a question or a discussion:", 0.85, color = secondaryText())
    editArea(subText, lines = 6)
    if endModalSheet(submitOpen) == shDone:
      let (s, t, u, x) = (session, subTitle, subUrl, subText)
      actKind = 3
      actJob = job(proc (): string = submit(s, t, u, x))

# ---- following, the member's lists ------------------------------------------------------------------

proc toggleFollow(it: Item) =
  let on = it.id notin followed
  if on: followed.incl it.id else: followed.excl it.id
  let (path, copy) = (dbPath, it)
  discard job(proc (): bool =
    setFollowed(path, copy, on)
    true)
  say(if on: "Following: you are told of new comments" else: "No longer following")

proc tell(n: Notice) =
  if not notify(n.title, n.body, app = AppName, tag = n.tag): say(n.title & " · " & n.body)

proc watchNow() =
  ## Every ten minutes while Jamra is open (the system runs the same check while it is closed).
  if watchJob != nil and watchJob.ended:
    if not watchJob.failed:
      for n in watchJob.take: tell(n)
    watchJob = nil
  if not st.prefs.notifyNews or (followed.len == 0 and not session.signedIn): return
  if watchJob == nil and (watchedAt == 0 or ui.now - watchedAt > 600_000):
    watchedAt = max(1, ui.now)
    let (path, who) = (dbPath, session.user)
    watchJob = job(proc (): seq[Notice] = check(path, who))

proc showMemberList(title, which: string) =
  ## Favourites or Upvoted: asked of the site, then their items, in the search's list.
  if not session.signedIn:
    askSignIn("Sign in to see your " & title.toLowerAscii & ".")
    return
  listTitle = title
  dest = dSearch
  template L: untyped = lists[dSearch]
  L.items.setLen 0
  L.asked = true
  L.loaded = false
  L.feed.error = ""
  L.feed.loading = true
  inc version
  let s = session
  listJob = job(proc (): tuple[ids: seq[int], error: string] = memberList(s, which))

proc takeMemberList() =
  template L: untyped = lists[dSearch]
  if listJob != nil and listJob.ended:
    let r = if listJob.failed: (ids: newSeq[int](), error: listJob.error) else: listJob.take
    listJob = nil
    if r.error.len > 0:
      L.feed.loading = false
      L.feed.error = r.error
    else:
      idsOrder = r.ids
      let (path, ids) = (dbPath, r.ids)
      idsJob = job(proc (): ItemsResult = retryItems(path, ids))
  if idsJob != nil and idsJob.ended:
    L.feed.loading = false
    if not idsJob.failed:
      let r = idsJob.take
      L.items.setLen 0
      for id in idsOrder:
        if id in r.items: L.items.add r.items[id]
      L.total = L.items.len
      L.pages = 1
      L.page = 0
      L.loaded = true
      inc version
    idsJob = nil

proc openArticle(url: string) =
  ## Reader mode: the article's own words, in Jamra.
  let safe = safeLink(url)
  if safe.len == 0: return
  push(Entry(kind: dkArticle, user: safe))

# ---- what can be done to a story ------------------------------------------------------------------

proc toggleSaved(it: Item) =
  let was = st.isSaved(it.id)
  let at = st.saved.find(it.id)
  st.setSaved(it, not was)
  touchState()
  let copy = it
  say(if was: "Removed from Saved" else: "Saved for later", proc () =
    st.setSaved(copy, was, max(0, at))
    touchState())

proc toggleHidden(it: Item) =
  let was = st.isHidden(it.id)
  st.setHidden(it, not was)
  touchState()
  let copy = it
  say(if was: "Story restored" else: "Story hidden", proc () =
    st.setHidden(copy, was)
    touchState())

proc setUnreadOnly(on: bool) =
  if on != unreadOnly:
    unreadOnly = on
    keptShown.clear()
    inc version

proc toggleRead(it: Item) =
  let was = st.isRead(it.id)
  if was: st.markUnread(it.id)
  else:
    st.markRead(it, nowUnix())
    if unreadOnly: keptShown.incl it.id
  touchState()
  say(if was: "Marked unread" else: "Marked read")

proc markListRead(d: Dest) =
  ## Every story the list shows, read -- with Undo.
  template L: untyped = lists[d]
  var items: seq[Item]
  for i in L.shown: items.add L.items[i]
  let at = nowUnix()
  let ids = st.markAllRead(items, at)
  if ids.len == 0: return
  if unreadOnly:
    for id in ids: keptShown.incl id
  touchState()
  say(plural(ids.len, "story", "stories") & " marked read", proc () =
    st.unmarkRead(ids, at)
    for id in ids: keptShown.excl id
    touchState())

proc startDownload(it: Item) =
  if dlJob != nil and dlJob.running:
    say("Another discussion is being downloaded.")
    return
  st.remember(it)
  dlId = it.id
  dlStop.store(false)
  dlCount.store(0)
  let path = dbPath
  let id = it.id
  let stop = addr dlStop
  let count = addr dlCount
  let link = it.url
  dlJob = job(proc (): DownloadResult =
    result = downloadThread(path, id, stop, count)
    if link.len > 0 and not result.cancelled: discard loadArticle(path, link)    # (its article with it)
  )

proc downloadMark(r: Rect; small = false) =
  ## A download going on, drawn over its icon at `r`: an arc of the accent going round it and an
  ## arrow coming down through it, again and again -- frames only while it is in view; still,
  ## with less movement asked.
  let t = if reducedMotion(): 0.25 else: float(ui.now mod 1100) / 1100.0
  let (cx, cy) = (float(r.x) + r.w / 2, float(r.y) + r.h / 2)
  let rad = min(r.w, r.h) / 2 - float(dp(1))
  let w = float(dp(if small: 2 else: 3)) * 0.8
  ring(cx, cy, rad, w, mixColor(ui.theme.window, ui.theme.text, 0.14))
  let a = -PI / 2 + 2 * PI * t
  arc(cx, cy, rad, a, a + PI * 0.7, w, accentColor())
  if not small:
    # the arrow: falls from the top of the ring to its foot, fading out at the end
    let drop = (t * 2) - floor(t * 2)
    let y = cy - rad * 0.45 + rad * 0.5 * drop
    let ink = mixColor(ui.theme.window, flatInk(), 1.0 - max(0.0, drop - 0.6) / 0.4)
    let s = rad * 0.32
    line(int(cx), int(y - s), int(cx), int(y + s), ink)
    line(int(cx - s), int(y), int(cx), int(y + s), ink)
    line(int(cx + s), int(y), int(cx), int(y + s), ink)
  if not reducedMotion(): wakeInShown(r, 16)

proc downloadText(): lent string =
  ## "Downloading… 57 items", made again only when the count moves.
  let n = dlCount.load
  if n != dlShown.n:
    dlShown.n = n
    dlShown.text = if n <= 1: "Downloading the story and its comments…"
                   else: "Downloading for offline reading… " & $n & " items"
  dlShown.text

proc takeDownload() =
  if dlJob == nil or not dlJob.ended: return
  let id = dlId
  if dlJob.failed:
    say("The download failed: " & dlJob.error)
  else:
    let r = dlJob.take
    if r.cancelled: say("Download cancelled")
    elif r.kept == 0: say("Nothing could be downloaded" & (if r.thread.error.len > 0: ": " & r.thread.error else: "."))
    else:
      st.downloads[id] = Download(at: nowUnix(), items: r.kept)
      if id in st.heads and not st.isSaved(id): st.setSaved(itemOf(id, st.heads[id]), true)
      touchState()
      if r.complete: say("Kept for offline reading: " & plural(r.kept, "item", "items"))
      else:
        say("Kept " & plural(r.kept, "item", "items") & "; " &
            $(r.thread.failed.len + r.thread.pending.len) & " could not be got. Download again to retry.")
  dlJob = nil
  dlId = 0

proc releaseOffline(id: int) =
  st.downloads.del id
  touchState()
  let path = dbPath
  discard job(proc (): bool =
    let d = openStore(path)
    d.releaseDownload(id)
    d.close()
    true)
  say("No longer kept offline")

proc liftKeyOf(it: Item): lent string =
  ## A story's own key for its held menu, made once (kept with the row's texts).
  discard textsOf(it)
  if rowTexts[it.id].liftKey.len == 0: rowTexts[it.id].liftKey = "story" & $it.id
  rowTexts[it.id].liftKey

var actionSets: array[16, seq[string]]
var rowHeights: Table[int, int32]

proc storyActions(it: Item): lent seq[string] =
  ## A story's menu: one of sixteen, each made once (a menu's words for every row of every frame
  ## were six texts made each time).
  let k = ord(st.isSaved(it.id)) or (ord(st.isHidden(it.id)) shl 1) or (ord(st.isRead(it.id)) shl 2) or
          (ord(it.id in st.downloads) shl 3)
  if actionSets[k].len == 0:
    actionSets[k] = @[if (k and 1) != 0: "Unsave" else: "Save",
                      if (k and 2) != 0: "Restore" else: "Hide",
                      if (k and 4) != 0: "Mark unread" else: "Mark read",
                      if (k and 8) != 0: "Stop keeping offline" else: "Download for offline reading",
                      "Copy Hacker News link", "Share"]
  actionSets[k]

proc doStoryAction(it: Item; a: int) =
  case a
  of 0: toggleSaved(it)
  of 1: toggleHidden(it)
  of 2: toggleRead(it)
  of 3:
    if it.id in st.downloads: releaseOffline(it.id) else: startDownload(it)
  of 4: copyText(hnItemLink(it.id), "Link")
  of 5: shareLink(it.title, (if it.url.len > 0: it.url else: hnItemLink(it.id)))
  else: discard

proc rowSwipe(id: int; r: Rect; saved, hidden: bool): int =
  ## A story swiped sideways, as Ember has it: to the left Save (or Unsave), to the right Hide (or
  ## Restore) -- the action named in a band that follows the finger, a check once it is far
  ## enough; let go there it is done (0 save, 1 hide), dragged back it is not. -1 meanwhile.
  result = -1
  if ui.pressed and mouseIn(r) and ui.popup == 0:
    swipe = (id, ui.mx, ui.my, 0, 0, 0)
  if swipe.id != id: return
  let far = dp(84)
  if ui.mouseDown:
    let dx = ui.mx - swipe.x
    let dy = ui.my - swipe.y
    if swipe.mode == 0 and max(abs(dx), abs(dy)) > dp(10):
      swipe.mode = if abs(dx) > 2 * abs(dy): 1 else: 2
    if swipe.mode == 1:
      ui.dragsActive = true             # (the list does not scroll under it)
      swipe.dx = dx
      let w = min(abs(dx), r.w)
      let done = abs(dx) >= far
      let what = if dx < 0: (if saved: "Unsave" else: "Save") else: (if hidden: "Restore" else: "Hide")
      let c = if dx < 0: accentColor() else: mixColor(ui.theme.window, ui.theme.text, 0.55)
      let band = if dx < 0: rect(r.x + r.w - w, r.y, w, r.h) else: rect(r.x, r.y, w, r.h)
      pushClip(band)
      fill(band, if done: c else: mixColor(ui.theme.window, c, 0.55))
      let tw = textWidth(what, style(bold = true))
      let tx = if dx < 0: r.x + r.w - tw - dp(16) else: r.x + dp(16) + (if done: dp(22) else: 0)
      text(tx, r.y + (r.h - FontH) div 2, what, color(255, 255, 255), style(bold = true))
      popClip()
      ui.redraw = true
  else:
    if swipe.mode == 1:
      swipe.frame = ui.frameNo          # (this release is no tap on the row)
      if abs(swipe.dx) >= far:
        result = if swipe.dx < 0: 0 else: 1
        haptic(hSuccess)
    swipe.id = 0
    swipe.mode = 0

proc storyRow(it: Item; chosen: bool) =
  ## A story in a list: where it is from, its headline, who and when, points and replies. One not
  ## read yet has a dot of the accent before its headline, in bold; a read one is plain and gray,
  ## with the comments it got since ("+3").
  let t {.cursor.} = textsOf(it)
  let (x0, _) = layoutOrigin()
  let y0 = layoutY()
  let read = st.isRead(it.id)
  let fresh = st.newComments(it)
  let ink = if read: secondaryText() else: ui.theme.text
  let compact = prefs().compactRows
  var titleY = y0
  if chosen and it.id in rowHeights:
    # the story being read: its row on a tint of the accent
    cardFace(rect(x0 - dp(4), y0 - dp(4), layoutWidth() + dp(8), int(rowHeights[it.id]) - dp(2)),
             tint = mixColor(ui.theme.window, accentColor(), (if luminance(ui.theme.window) < 0.42: 0.20 else: 0.13)))
  template counts: untyped =
    if t.points.len > 0:
      let up = if it.id in st.voted: flatInk() else: secondaryText()
      iconLabel(nfArrowUp, t.points, up, up)
      iconLabel(nfComment, t.replies, secondaryText(), secondaryText())
      if fresh > 0:
        if t.fresh != fresh:
          rowTexts[it.id].fresh = fresh
          rowTexts[it.id].freshText = "+" & $fresh
        label(t.freshText, 0.85, bold = true, color = flatInk())
      else: space(0)
    else:
      space(0)
      space(0)
      space(0)
  row([14, -1]):
    space(0)
    col:
      if compact:
        titleY = layoutY()
        label(it.title, bold = not read, color = ink)
        row([-1, 0, 0, 0]):
          label(t.line, 0.85, color = secondaryText())
          counts()
      else:
        row([-1, 0, 0]):
          label(t.source, 0.85, color = secondaryText())
          if it.id == dlId: downloadMark(place(dp(16), dp(16)), small = true)
          elif it.id in st.downloads: discard icon(nfCloudDownload, secondaryText(), 0.85)
          else: space(0)
          if st.isSaved(it.id): discard icon(nfBookmark, flatInk(), 0.85) else: space(0)
        titleY = layoutY()
        if it.title.len > 0: label(it.title, 1.12, bold = not read, color = ink)
        else: label("(no title)", 1.12, bold = not read, color = ink)
        if t.preview.len > 0: label(t.preview, 0.9, color = secondaryText())
        row([-1, 0, 0, 0]):
          label(t.left, 0.85, color = secondaryText())
          counts()
      space(dp(6))
      if chosen: space(1) else: separator()
      space(dp(4))
  if not read:
    let lh = lineHeight(style(bold = true, size = (if compact: 1.0 else: 1.12)))
    disc(float(x0 + dp(5)), float(titleY) + lh / 2, float(dp(4)), accentColor())
  # (the row's height, for the tint under it when it is chosen: known from the frame before)
  let tall = int32(layoutY() - y0)
  if rowHeights.getOrDefault(it.id) != tall:
    if rowHeights.len > 4000: rowHeights.clear()
    rowHeights[it.id] = tall
    if chosen: ui.redraw = true

proc openFromList(d: Dest; it: Item) =
  if it.kind == ikJob and it.text.len == 0 and it.url.len > 0:
    st.markRead(it, nowUnix())
    if unreadOnly: keptShown.incl it.id
    touchState()
    openLink(it.url)
  else: openItem(it.id)

proc nextStory(step: int) =
  ## J and K: the next or the previous story of the list.
  template L: untyped = lists[dest]
  if dest == dMore or L.shown.len == 0: return
  var at = -1
  for k, i in L.shown:
    if L.items[i].id == reader.id: at = k
  let to = clamp(at + step, 0, L.shown.len - 1)
  if to == at: return
  L.feed.scrollTo(max(0, to - 1))
  openFromList(dest, L.items[L.shown[to]])

proc listHeader(d: Dest; showTools: bool) =
  template L: untyped = lists[d]
  template tools(ink, dim: Color) =
    row([-1, 0, 0, 0]):
      col:
        heading((if d == dSearch and listTitle.len > 0: listTitle else: DestNames[d]), 2, ink)
        if L.subtitle.len > 0: label(L.subtitle, 0.85, color = dim)
      if showTools and isPublic(d):
        if toolButton(nfRefresh, "Refresh (R)", size = 1.2): startFeed(d, 0, poRefresh)
      else: space(0)
      if showTools:
        if toolButton(nfCog, "Settings", size = 1.2): push(Entry(kind: dkSettings))
      else: space(0)
      if showTools: accountButton() else: space(0)
  if showTools:
    onBar(3, true): tools(barInk, mixColor(titleColors(true).bg, barInk, 0.7))
  else: tools(ui.theme.text, secondaryText())
  if isPublic(d) or d == dSearch:
    # all of them, or only what is not read yet -- and all of it read at once
    row([0, -1, 0]):
      listSel = ord(unreadOnly)
      if segmented(["All", L.unreadLabel], listSel): setUnreadOnly(listSel == 1)
      space(0)
      if toolButton(nfCheck, "Mark all as read", enabled = L.unread > 0, size = 1.1): markListRead(d)
  if d == dSaved:
    row([0, 0, -1, 0]):
      if onTool("All saved", "", not onlyDownloads) and onlyDownloads:
        onlyDownloads = false
        inc version
      if onTool("Downloaded", "The discussions kept on this device", onlyDownloads) and not onlyDownloads:
        onlyDownloads = true
        inc version
      space(0)
      if onTool(nfSearch, "Find in this collection (Ctrl+F)", findOpen, 1.1):
        findOpen = not findOpen
        if findOpen: focusOn = 2
        inc version
  elif isLibrary(d):
    row([-1, 0]):
      space(0)
      if onTool(nfSearch, "Find in this collection (Ctrl+F)", findOpen, 1.1):
        findOpen = not findOpen
        if findOpen: focusOn = 2
        inc version
  if isLibrary(d) and findOpen:
    if focusOn == 2:
      focusOn = 0
      focusFirstText()
    if searchBox(findBox, "Find in " & DestNames[d]): inc version
  busyBar(L.feed.refreshing, name = "Refreshing")
  space(dp(6))

var feedKeys: array[Dest, array[3, string]]

proc storyList(d: Dest; showTools: bool; wide = false) =
  ## A list of stories: a public feed, a library collection, the search's results.
  template L: untyped = lists[d]
  if isPublic(d):
    if not L.asked: startFeed(d, 0, poCacheFirst)
    takeFeed(d)
  elif d == dSearch:
    takeSearch()
    takeMemberList()
  spot("before list")
  refreshShown(d)
  spot("refreshShown")
  listHeader(d, showTools)
  spot("listHeader")
  L.feed.empty =
    if d == dSaved and onlyDownloads: "No discussion is kept offline yet. Download one from its menu."
    elif d == dSaved: "Nothing saved yet. Swipe a story left, or save it from its menu."
    elif d == dHistory: "Stories you open are listed here."
    elif d == dHidden: "Stories you hide are listed here."
    elif d == dSearch: "No results."
    elif unreadOnly and L.items.len > 0: "You are all caught up. Pull down for new stories, or see All."
    else: "No stories."
  let extra = if L.failed.len > 0 or (unreadOnly and hasMore(d)): 1 else: 0
  let n = L.shown.len
  let cols = if wide and layoutWidth() >= dp(760): 2 else: 1
  let rowsN = (n + cols - 1) div cols
  var tappedItem = -1
  template cell(k: int) =
    let it {.cursor.} = L.items[L.shown[k]]
    let (x0, _) = layoutOrigin()
    let y0 = layoutY()
    withId(it.id):
      spot("feed")
      storyRow(it, it.id == reader.id and current().kind == dkThread)
      spot("storyRow")
      # (the row itself, without the room under it. Its menu has the row's own key: with one key
      # for all, every row in view drew the menu's dimming again and the page went black)
      let whole = rect(x0 - dp(4), y0 - dp(2), layoutWidth() + dp(8), max(dp(40), layoutY() - y0 - dp(8)))
      # (the page dimmed plainly: where blurring is costly the kit paints its dimming solid black)
      let solid = glassSolid
      glassSolid = true
      let a = liftMenu(whole, liftKeyOf(it), storyActions(it))
      glassSolid = solid
      if a >= 0: doStoryAction(it, a)
      spot("liftMenu")
      let sw = rowSwipe(it.id, whole, st.isSaved(it.id), st.isHidden(it.id))
      if sw >= 0: doStoryAction(it, sw)
      if ui.released and mouseIn(whole): tappedItem = k
      spot("swipe")
  if feedKeys[d][cols].len == 0: feedKeys[d][cols] = "list" & $ord(d) & $cols
  for i in feed(rowsN + extra, L.feed, key = feedKeys[d][cols], rowH = 92):
    if cols == 2 and i < rowsN:
      row([-1, 24, -1]):
        col: cell(i * 2)
        space(0)
        col:
          if i * 2 + 1 < n: cell(i * 2 + 1)
      continue
    if i >= n:
      # the list's foot: what could not be got, more unread
      row:
        if L.failed.len > 0:
          if button("Retry " & plural(L.failed.len, "unavailable story", "unavailable stories")):
            let path = dbPath
            let ids = L.failed
            L.rjob = job(proc (): ItemsResult = retryItems(path, ids))
        if unreadOnly and hasMore(d) and button("Find more unread"): startFeed(d, L.page + 1, poCacheFirst)
      continue
    cell(i)
  if L.feed.tapped >= 0 and L.feed.tapped < rowsN and swipe.mode != 1 and ui.frameNo - swipe.frame > 1:
    let k = if cols == 1: L.feed.tapped else: tappedItem
    if k >= 0 and k < n: openFromList(d, L.items[L.shown[k]])
  spot("feed end")
  if L.feed.refresh and isPublic(d): startFeed(d, 0, poRefresh)
  if L.feed.retry:
    if isPublic(d): startFeed(d, 0, poRefresh) elif d == dSearch: startSearch(0, poRefresh)
  if L.feed.more and hasMore(d):
    if isPublic(d): startFeed(d, L.page + 1, poCacheFirst) elif d == dSearch: startSearch(L.page + 1)
  # stories asked for again have come
  if L.rjob != nil and L.rjob.ended:
    if not L.rjob.failed:
      let r = L.rjob.take
      var still: seq[int]
      for id in L.failed:
        if id in r.items:
          # back at its rank
          let rank = L.ids.find(id)
          var at = L.items.len
          for k in 0 ..< L.items.len:
            if L.ids.find(L.items[k].id) > rank:
              at = k
              break
          L.items.insert(r.items[id], at)
        elif id notin r.gone: still.add id
      L.failed = still
      inc version
    L.rjob = nil

# ---- the search page ------------------------------------------------------------------------------

proc searchPage(showTools: bool; wide = false) =
  template L: untyped = lists[dSearch]
  if L.asked and (L.loaded or L.feed.loading or L.feed.error.len > 0):
    row:
      if button("Edit search", nfArrowLeft):
        L.asked = false
        focusOn = 1
    storyList(dSearch, showTools, wide)
    return
  beginPanel(-1, "searchform", plain = true)
  heading("Search", 2)
  label("Stories and comments, by Algolia's Hacker News search. A pasted Hacker News link opens here.",
        0.85, color = secondaryText())
  if focusOn == 1:
    focusOn = 0
    focusFirstText()
  discard searchBox(sText, "Search or paste an HN link")
  row:
    combo(["Stories", "Comments", "Ask HN", "Show HN", "Polls"], sKind, w = 130)
    combo(["By relevance", "By date"], sSort, w = 130)
    combo(SinceNames, sSince, w = 140)
  discard unfoldButton("More &filters", sMore)
  if sMore:
    form(110):
      field("&Author:"): edit(sAuthor, hint = "A name, or @name")
      field("&Discussion:"): edit(sStory, hint = "An item's number or link")
      field("&Points from:"): edit(sPoints, w = 90)
      field("&Comments from:"): edit(sComments, w = 90)
      field("Dates &from:"): edit(sFrom, w = 130, hint = "2026-01-31")
      field("Dates &to:"): edit(sTo, w = 130, hint = "2026-12-31")
  if sError.len > 0: noticeCard(nfBan, "Not searched", sError, bkWarning)
  row:
    if button("&Search", isDefault = true, accent = true): submitSearch(sText)
    if L.items.len > 0 and button("Back to results"): L.asked = true
  if st.recent.len > 0:
    space()
    label("Recent searches", bold = true)
    var gone = -1
    for i, q in st.recent:
      withId(i):
        row([-1, 0, 0]):
          if link(q):
            sText = q
            submitSearch(q)
          if toolButton(nfChevronUp, "Edit this search"): sText = q
          if toolButton(nfTimes, "Remove"): gone = i
    if gone >= 0:
      st.recent.delete(gone)
      touchState()
  endPanel()

# ---- More -----------------------------------------------------------------------------------------

proc morePage() =
  scrollPage("more"):
    heading("More", 2)
    tableGroup("Feeds"):
      for d in [dBest, dAsk, dShow, dJobs]:
        if tableRow(DestNames[d], glyph = DestGlyphs[d], accessory = taChevron).clicked: dest = d
    tableGroup("Library"):
      if tableRow("Saved for later", glyph = nfBookmark, accessory = taChevron, count = $st.saved.len).clicked: dest = dSaved
      if tableRow("History", glyph = nfHistory, accessory = taChevron, count = $st.readAt.len).clicked: dest = dHistory
      if tableRow("Hidden stories", glyph = nfEyeSlash, accessory = taChevron, count = $st.hidden.len).clicked: dest = dHidden
      discard tableRow("Following", glyph = nfEye, count = $followed.len,
                       subtitle = "Follow a story from its More menu to be told of new comments")
      if tableRow("Downloaded", glyph = nfCloudDownload, accessory = taChevron, count = $st.downloads.len).clicked:
        onlyDownloads = true
        inc version
        dest = dSaved
    tableGroup("Hacker News"):
      if session.signedIn:
        if tableRow(session.user, glyph = nfUser, subtitle = "Signed in", accessory = taChevron).clicked: openUser(session.user)
        if tableRow("My stories", glyph = nfNewspaper, accessory = taChevron).clicked:
          (sAuthor, sKind, sText) = (session.user, 0, "")
          submitSearch("")
        if tableRow("My comments", glyph = nfComments, accessory = taChevron).clicked:
          (sAuthor, sKind, sText) = (session.user, 1, "")
          submitSearch("")
        if tableRow("Favourites", glyph = nfStar, accessory = taChevron).clicked: showMemberList("Favourites", "favorites")
        if tableRow("Upvoted", glyph = nfArrowUp, accessory = taChevron).clicked: showMemberList("Upvoted", "upvoted")
        if tableRow("Submit a story", glyph = nfPlus, accessory = taChevron).clicked:
          subNote = ""
          submitOpen = true
          focusFirstText(inDialog = true)
        if tableButton("Sign out", destructive = true): signOut()
      elif tableRow("Sign in", glyph = nfUser, subtitle = "To reply, vote and submit", accessory = taChevron).clicked:
        askSignIn()
    tableGroup("Reader"):
      if tableRow("Settings", glyph = nfCog, accessory = taChevron).clicked: push(Entry(kind: dkSettings))
      if tableRow("Keyboard shortcuts", glyph = nfKeyboard, accessory = taChevron).clicked: push(Entry(kind: dkKeys))
      if tableRow("Hacker News in the browser", glyph = nfExternalLink).clicked: discard openUrl(HnBase)

# ---- a discussion ---------------------------------------------------------------------------------

proc docOf(id: int): lent Doc =
  if id notin reader.docs:
    let src = if id == reader.id: reader.thread.root.text
              elif id in reader.thread.items: reader.thread.items[id].text
              else: ""
    reader.docs[id] = parseHtml(src)
  reader.docs[id]

proc loadedUnder(id: int): int =
  ## The replies loaded under reply `id`.
  var stack = @[id]
  while stack.len > 0:
    let k = stack.pop()
    if k notin reader.thread.items: continue
    for c in reader.thread.items[k].kids:
      if c in reader.thread.items:
        inc result
        stack.add c

proc rebuildRows() =
  ## The discussion as rows: in the order chosen, folded branches as one row, and -- with Find or
  ## New replies on -- only what matches, with the replies above each for context.
  template r: untyped = reader
  r.rowsAt = version
  r.rows.setLen 0
  r.matches.setLen 0
  if not r.has: return
  let filtering = r.needle.len > 0 or r.newOnly or r.onlyBy.len > 0
  var keep, hit: HashSet[int]
  r.newCount = 0
  for id, it in r.thread.items:
    if it.kind != ikComment: continue
    let isNew = r.newSince > 0 and id > r.newSince
    if isNew: inc r.newCount
    if not filtering: continue
    var m = true
    if r.newOnly and not isNew: m = false
    if r.onlyBy.len > 0 and it.by != r.onlyBy: m = false
    if m and r.needle.len > 0:
      m = r.needle in it.by.toLowerAscii or docOf(id).matches(r.needle)
    if m:
      hit.incl id
      var up = id
      var hops = 0
      while up in r.thread.items and hops < 512:
        keep.incl up
        up = r.thread.items[up].parent
        inc hops
  # depth first, without recursion
  var stack: seq[(int, int)]
  let top = r.thread.sortedKids(r.thread.root.kids, r.order)
  for i in countdown(top.high, 0): stack.add (top[i], 0)
  while stack.len > 0:
    let (id, depth) = stack.pop()
    let it {.cursor.} = r.thread.items[id]
    if filtering and id notin keep: continue
    let kids = r.thread.sortedKids(it.kids, r.order)
    if (it.deleted or it.dead) and kids.len == 0: continue
    var cr = CRow(id: id, depth: depth)
    if filtering:
      cr.context = id notin hit
      if not cr.context: r.matches.add r.rows.len
    elif id in st.folded:
      cr.folded = true
      cr.hiddenReplies = loadedUnder(id)
    r.rows.add cr
    if not cr.folded:
      for i in countdown(kids.high, 0): stack.add (kids[i], depth + 1)
  # which of a row's levels go on below it: the lines that tie replies to what they answer
  var below: array[32, bool]
  for i in countdown(r.rows.high, 0):
    let d = min(r.rows[i].depth, 31)
    var bits = 0'u32
    for L in 1 .. d:
      if below[L]: bits = bits or (1'u32 shl L)
    r.rows[i].more = bits
    below[d] = true
    for L in d + 1 .. 31: below[L] = false
  r.matchSel = clamp(r.matchSel, 0, max(0, r.matches.len - 1))
  # the words round the rows
  let n = r.thread.root.descendants
  r.counts = if r.thread.root.kind == ikJob: ""
             elif r.needle.len > 0: plural(r.matches.len, "match", "matches")
             elif r.newOnly: plural(r.newCount, "new reply", "new replies")
             elif r.onlyBy.len > 0: plural(r.matches.len, "reply", "replies") & " by " & r.onlyBy
             else: plural(max(n, r.thread.items.len - r.thread.root.parts.len), "comment", "comments")
  r.footer = plural(r.thread.items.len - r.thread.root.parts.len, "comment", "comments") & " loaded"
  if r.thread.pending.len > 0: r.footer.add " · " & $r.thread.pending.len & " more to load"
  if r.thread.failed.len > 0: r.footer.add " · " & $r.thread.failed.len & " unavailable"
  if r.thread.source == srcStale or r.thread.stale > 0: r.footer.add " · Offline copy"

proc takeReader() =
  template r: untyped = reader
  if r.job == nil or not r.job.ended: return
  r.loading = false
  r.feed.loading = false
  r.feed.refreshing = false
  if r.job.failed:
    r.feed.error = r.job.error
    r.job = nil
    return
  let t = r.job.take
  r.job = nil
  if not t.found:
    if not r.has: r.feed.error = (if t.error.len > 0: t.error else: "The discussion could not be loaded.")
    else: say("Could not refresh: " & t.error)
    return
  let first = not r.has
  r.thread = t
  r.has = true
  r.docs.clear()
  r.htmls.clear()
  r.links.clear()
  let story = if t.root.kind == ikComment: t.story else: t.root
  r.title = if story.title.len > 0: story.title else: "Comment by " & t.root.by
  r.cutTitle = ""
  r.headKey = 0
  if first:
    # what is new since the last visit, then this visit is the last
    r.newSince = st.seenMax.getOrDefault(r.id, 0)
    var newest = 0
    for id in t.items.keys: newest = max(newest, id)
    if newest > 0: st.seenMax[r.id] = max(newest, r.newSince)
    if t.root.kind != ikComment:
      st.markRead(t.root, nowUnix())
      if unreadOnly: keptShown.incl t.root.id
      if t.root.id in followed:
        let (path, id, n) = (dbPath, t.root.id, t.root.descendants)
        discard job(proc (): bool =
          seen(path, id, n)
          true)
    touchState()
  if t.error.len > 0 and t.source == srcStale: say("Showing the copy kept on this device.")
  inc version

proc toggleFold(id: int) =
  if id in st.folded: st.folded.excl id else: st.folded.incl id
  touchState()

proc rowOf(id: int): int =
  for i in 0 ..< reader.rows.len:
    if reader.rows[i].id == id: return i
  -1

proc jumpTo(id: int) =
  let i = rowOf(id)
  if i >= 0: reader.feed.scrollTo(i + 1)

proc showMatch(step: int) =
  template r: untyped = reader
  if r.matches.len == 0: return
  r.matchSel = (r.matchSel + step + r.matches.len) mod r.matches.len
  r.feed.scrollTo(r.matches[r.matchSel] + 1)

proc readInContext(id: int) =
  ## Leaves Find (or New replies) for the whole thread at reply `id`, its branch unfolded.
  template r: untyped = reader
  r.findOpen = false
  r.find = ""
  r.needle = ""
  r.newOnly = false
  r.onlyBy = ""
  var up = id
  var hops = 0
  while up in r.thread.items and hops < 512:
    st.folded.excl up
    up = r.thread.items[up].parent
    inc hops
  touchState()
  rebuildRows()
  jumpTo(id)

proc htmlFor(id, part: int; blocks: openArray[Block]): lent string =
  ## The HTML of a run of a reply's blocks, made once (again when colors, type or Find change).
  template r: untyped = reader
  if r.htmlsAt != themeAt:
    r.htmlsAt = themeAt
    r.htmls.clear()
  let key = id * 64 + part
  if key notin r.htmls:
    r.htmls[key] = toHtml(blocks, htmlColors(), readPx(), prefs().lineSpacing, r.needle)
  r.htmls[key]

proc insetFace(): Color =
  ## The face of a card inside a bubble: a shade of the text over the card's color.
  mixColor(flatCard(), ui.theme.text, 0.055)

proc takePreviews() =
  ## The previews asked for that have come.
  var i = 0
  while i < pvComing.len:
    let u = pvComing[i]
    if u in previews and previews[u].job != nil and previews[u].job.ended:
      if previews[u].job.failed: previews[u].state = 3
      else:
        previews[u].pv = previews[u].job.take
        previews[u].state = if previews[u].pv.ok: 2 else: 3
      previews[u].job = nil
      pvComing.delete(i)
      ui.redraw = true
    else: inc i

proc linkCard(url: string) =
  ## A link's card, as a post shows one: its picture, its title, a line about it, its site --
  ## a shimmering shape of it while it comes, nothing when the page says nothing of itself.
  if url notin previews:
    if previews.len > 400 and pvComing.len == 0: previews.clear()
    previews[url] = PvState()
  if previews[url].state == 0 and pvComing.len < 4:
    let path = dbPath
    let u = url
    previews[url].state = 1
    previews[url].job = job(proc (): Preview = fetchPreview(path, u))
    pvComing.add url
  case previews[url].state
  of 0, 1:
    beginSurfaceCard(tint = insetFace(), key = url)
    skeletonRows(1, lines = 2, picture = true)
    endSurfaceCard()
  of 2:
    let pv {.cursor.} = previews[url].pv
    beginSurfaceCard(onTap = true, tint = insetFace(), key = url)
    template words: untyped =
      if pv.title.len > 0: label(pv.title, bold = true)
      if pv.text.len > 0: label(pv.text, 0.9, color = secondaryText())
      row:
        discard icon((case pv.kind
                      of pvVideo: nfPlay
                      of pvImage: nfImage
                      of pvItem: nfComments
                      else: nfLink), secondaryText(), 0.85)
        label(pv.site, 0.8, color = secondaryText())
    if pv.kind == pvImage:
      picture(pv.image, 0, 0, ratio = 1.6, fit = pfContain)
      words()
    elif pv.image.len > 0 and layoutWidth() >= dp(460):
      row([160, -1]):
        picture(pv.image, 160, 100)
        col: words()
    elif pv.image.len > 0:
      picture(pv.image, 0, 0, ratio = 1.91)
      words()
    else: words()
    let (cx0, _) = layoutOrigin()
    let top = layoutY()
    if endSurfaceCard().clicked: openLink(url)
    # held (or a right click): what else can be done with the link
    case liftMenu(rect(cx0, top - dp(60), layoutWidth(), dp(60)), "link" & url,
                  ["Open the page", "Open in the browser", "Copy link", "Share"])
    of 0: openLink(url)
    of 1: discard openUrl(url)
    of 2: copyText(url, "Link")
    of 3: shareLink(pv.title, url)
    else: discard
  else: discard

var codeLines: Table[int, seq[string]]

proc body(id: int) =
  ## A text of Hacker News laid out: its paragraphs by the kit's HTML view, each code sample in
  ## a card with its lines counted, Wrap and Copy.
  let d {.cursor.} = docOf(id)
  var i = 0
  var part = 0
  while i < d.blocks.len:
    if d.blocks[i].kind == bkCode:
      let key = id * 64 + part
      if key notin codeLines:
        if codeLines.len > 256: codeLines.clear()
        var ls = d.blocks[i].code.split('\n')
        if ls.len > 1 and ls[^1].len == 0: ls.setLen(ls.len - 1)
        codeLines[key] = ls
      let n = codeLines[key].len
      withId(key):
        beginSurfaceCard(tint = insetFace(), key = "code")
        row([-1, 0, 0]):
          label(plural(n, "line", "lines"), 0.85, color = secondaryText())
          if onTool("Wrap", "Fit the lines to the width", key notin reader.wrapOff):
            if key in reader.wrapOff: reader.wrapOff.excl key else: reader.wrapOff.incl key
          copyButton(d.blocks[i].code, "Copy code")
        if key notin reader.wrapOff:
          readBlock(htmlFor(id, part, d.blocks.toOpenArray(i, i)))
        else:
          var sel = reader.codeSel.getOrDefault(key, 0)
          let k = key
          let lineOf = proc (li: int; s: var string) = s.add codeLines[k][li]
          lineView(n, lineOf, sel, height = min(dp(420), (n + 2) * (FontH + dp(3))), mono = true)
          reader.codeSel[key] = sel
        endSurfaceCard()
      inc i
    else:
      var j = i
      while j < d.blocks.len and d.blocks[j].kind != bkCode: inc j
      let ev = readBlock(htmlFor(id, part, d.blocks.toOpenArray(i, j - 1)))
      if ev.link.len > 0: openLink(ev.link)
      i = j
    inc part
  if d.truncated: label("This text was too long and is cut here.", 0.85, color = secondaryText())
  if prefs().linkPreviews and not InBrowser:
    if id notin reader.links: reader.links[id] = linksOf(d)
    for u in reader.links[id]: linkCard(u)

proc storyHead() =
  ## The top of a discussion: the story (or the reply opened by itself), its text, its poll.
  template r: untyped = reader
  let it {.cursor.} = r.thread.root
  if it.kind == ikComment:
    if r.thread.story.id > 0:
      row:
        label("A reply in", 0.85, color = secondaryText())
        if link(r.thread.story.title): openItem(r.thread.story.id)
    row:
      if link(it.by): openUser(it.by)
      label(ageKept(it.id, it.time), 0.85, color = secondaryText())
      spring()
      if button("Reply", nfComment): startReply(it.id, true, "To " & it.by)
      if it.parent > 0 and button("Parent", nfLevelUp): openItem(it.parent)
    body(it.id)
  else:
    space(dp(8))
    let hk = int(nowUnix() div 60) * 31 + it.score + it.id
    if r.headKey != hk:
      r.headKey = hk
      r.headSource = sourceText(it)
      r.headLine = ageText(it.time, nowUnix()) & (if it.kind != ikJob: " · " & plural(it.score, "point", "points") else: "")
    label(r.headSource, 0.9, bold = true, color = flatInk())
    if it.title.len > 0: label(it.title, 1.5, bold = true)
    else: label("(no title)", 1.5, bold = true)
    row:
      if it.by.len > 0 and link(it.by): openUser(it.by)
      label(r.headLine, 0.85, color = secondaryText())
    row:
      if it.url.len > 0 and button("Read article", nfExternalLink): openLink(it.url)
      if it.url.len > 0 and not InBrowser and button("Reader", nfFont): openArticle(it.url)
      if toolButton(nfCopy, "Copy the discussion's link", size = 1.2): copyText(hnItemLink(it.id), "Link")
      if it.kind != ikJob and button("Reply", nfComment): startReply(it.id, false, it.title)
      if it.kind != ikJob and not InBrowser:
        if actJob != nil and actKind == 2 and voteId == it.id: spinner(dp(16))
        elif it.id in st.voted:
          if onTool(nfArrowUp, "Voted up: tap to take it back", true, 1.2): startVote(it.id)
        elif toolButton(nfArrowUp, "Vote up", size = 1.2): startVote(it.id)
      let a = menuButton("More", [(if it.text.len > 0: "Select text" else: "Copy the title"), "Open on Hacker News",
                                  "Search this discussion", "Share",
                                  (if st.isHidden(it.id): "Restore" else: "Hide"),
                                  (if st.isRead(it.id): "Mark unread" else: "Mark read"),
                                  (if it.id in followed: "Unfollow" else: "Follow")])
      case a
      of 0:
        if it.text.len > 0: selectFrom(it.title, docOf(it.id).plainText)
        else: copyText(it.title, "Title")
      of 1: discard openUrl(hnItemLink(it.id))
      of 2:
        sStory = $it.id
        sKind = 1
        sMore = true
        dest = dSearch
        lists[dSearch].asked = false
        if onePane(): backLater()
      of 3: shareLink(it.title, (if it.url.len > 0: it.url else: hnItemLink(it.id)))
      of 4: toggleHidden(it)
      of 5: toggleRead(it)
      of 6: toggleFollow(it)
      else: discard
    if it.text.len > 0: body(it.id)
    if it.parts.len > 0:
      var total = 0
      var all = true
      for p in it.parts:
        if p in r.thread.items: total += r.thread.items[p].score else: all = false
      surfaceCard:
        for p in it.parts:
          if p notin r.thread.items: continue
          let o {.cursor.} = r.thread.items[p]
          withId(p):
            label(parseHtml(o.text).plainText)
            if all and total > 0:
              row([-1, 0]):
                meterBar(o.score / total)
                label($o.score & " · " & $(o.score * 100 div total) & "%", 0.85, color = secondaryText())
  space(dp(6))
  separator()
  space(dp(6))
  if it.kind != ikJob:
    row:
      label(r.counts, 1.1, bold = true)
      if r.onlyBy.len > 0:
        if toolButton("Everyone", "Show every reply again"):
          r.onlyBy = ""
          inc version
      elif r.needle.len == 0 and not r.newOnly:
        if combo(["Ranked", "Newest", "Oldest"], r.order, w = 110): rebuildRows()
      if r.newCount > 0 or r.newOnly:
        if onTool(plural(r.newCount, "new reply", "new replies"), "Only the replies new since your last visit",
                  r.newOnly):
          r.newOnly = not r.newOnly
          rebuildRows()
      spring()
      if not r.newOnly and r.needle.len == 0 and r.rows.len > 0:
        if toolButton(nfChevronUp, "Fold every top-level reply", size = 1.1):
          for cr in r.rows:
            if cr.depth == 0: st.folded.incl cr.id
          touchState()
        if toolButton(nfChevronDown, "Unfold all", size = 1.1):
          for id in r.thread.items.keys: st.folded.excl id
          touchState()

proc replyRow(cr: CRow; at: int) =
  ## A reply as a bubble: a comment on the story in the card's color, an answer to someone in a
  ## tint of the accent (the story's author's a stronger one), each tied by a line to what it
  ## answers -- down the side of the replies between, round the corner into its bubble.
  template r: untyped = reader
  let it {.cursor.} = r.thread.items[cr.id]
  const step = 20                                  # (design pixels a level is set in by)
  let deep = if isCompact(): 4 else: 9
  let d = min(cr.depth, deep)
  let (x0, _) = layoutOrigin()
  let y0 = layoutY()
  let own = it.by.len > 0 and it.by == r.thread.root.by
  let face = if cr.context: mixColor(ui.theme.window, ui.theme.text, 0.035)
             elif r.mark.len > 0 and it.by == r.mark: mixColor(flatCard(), goodColor(), 0.22)
             elif own: mixColor(flatCard(), accentColor(), 0.16)
             elif cr.depth == 0: flatCard()
             else: mixColor(flatCard(), accentColor(), 0.06)
  template inner: untyped =
    row:
      if it.deleted or it.by.len == 0: label("[deleted]", color = secondaryText())
      else:
        if avatar(it.by, 22): openUser(it.by)
        if link(it.by): openUser(it.by)
      if own: pill("OP", accentColor())
      if r.newSince > 0 and it.id > r.newSince: pill("New", goodColor())
      if link(ageKept(it.id, it.time)): openItem(it.id)
      if cr.folded and cr.hiddenReplies > 0:
        label("· " & plural(cr.hiddenReplies, "reply", "replies"), 0.85, color = secondaryText())
      spring()
      if not it.deleted and it.by.len > 0 and not InBrowser:
        # (the member's vote, where it is seen: an arrow in the accent once given)
        if actJob != nil and actKind == 2 and voteId == it.id: spinner(dp(16))
        elif it.id in st.voted:
          if onTool(nfArrowUp, "Voted up: tap to take it back", true): startVote(it.id)
        elif toolButton(nfArrowUp, "Vote up"): startVote(it.id)
      if cr.context or r.needle.len > 0 or r.newOnly or r.onlyBy.len > 0:
        if toolButton("In context", "Read this reply in the whole thread (Ctrl+Enter)"): readInContext(it.id)
      else:
        if toolButton((if cr.folded: nfChevronDown else: nfChevronUp),
                      (if cr.folded: "Unfold" else: "Fold")): toggleFold(it.id)
      if toolButton(nfEllipsisH, "More"):
        menuRow = it.id
        openPopupMenu("reply", ui.lastRect.x, ui.lastRect.y + ui.lastRect.h)
    if not cr.folded: body(it.id)
  template bubble: untyped =
    beginSurfaceCard(pad = 10, corner = 16.0, tint = face, key = "reply")
    inner()
    endSurfaceCard()
  withId(cr.id):
    if d > 0:
      row([d * step, -1]):
        space(0)
        col: bubble()
    else: bubble()
    space(dp(10))
  # the lines: those that pass by to a reply further down, and this reply's own, into its bubble
  let y1 = layoutY()
  # a reply held (a finger kept on it, a right click): its menu, where the pointer is
  if ui.rpressed and canInput() and not it.deleted and
     mouseIn(rect(x0 + d * dp(step), y0, layoutWidth() - d * dp(step), y1 - y0 - dp(10))):
    ui.rpressed = false
    menuRow = it.id
    openPopupMenu("reply", ui.mx, ui.my)
  let ink = mixColor(ui.theme.window, ui.theme.text, 0.2)
  let w = max(1, dp(2))
  for L in 1 .. d:
    let x = x0 + dp((L - 1) * step + step div 2)
    let goesOn = (cr.more and (1'u32 shl L)) != 0
    if L < d or cr.depth > d:
      if goesOn: fill(rect(x, y0, w, y1 - y0), ink)
    else:
      let my = y0 + dp(24)
      fill(rect(x, y0, w, (if goesOn: y1 - y0 else: my - y0)), ink)
      fill(rect(x, my, x0 + dp(d * step) - x, w), ink)
      disc(float(x0 + dp(d * step)), float(my) + w / 2, float(dp(3)), ink)
  if r.matches.len > 0 and r.needle.len > 0 and r.matches[r.matchSel] == at:
    fill(rect(x0 + dp(d * step) - dp(5), y0 + dp(8), dp(3), y1 - y0 - dp(20)), accentColor())

proc replyMenu() =
  ## The menu of the reply whose "More" was pressed.
  template r: untyped = reader
  popupMenu("reply"):
    if menuRow in r.thread.items:
      let it {.cursor.} = r.thread.items[menuRow]
      if menuItem("Reply"): startReply(it.id, true, "To " & it.by & ": " & docOf(it.id).preview(120))
      if menuItem(if it.id in st.voted: "Take my vote back" else: "Vote up"): startVote(it.id)
      if menuItem("Select text"): selectFrom("A comment by " & it.by, docOf(it.id).plainText)
      if menuItem("Copy text"): copyText(docOf(it.id).plainText, "Text")
      let links = docOf(it.id).linksOf(12)
      if menuItem("Links in this comment", enabled = links.len > 0):
        linkChoices = links
        linksOpen = true
      if session.signedIn and it.by == session.user:
        if menuItem("Edit"):
          replyEdit = true
          replyTo = it.id
          replyIsComment = true
          replyUnder = "Hacker News lets a comment be changed for a while after it is posted."
          replyNote = ""
          replyText = docOf(it.id).plainText
          replyOpen = true
          focusFirstText(inDialog = true)
        if menuItem("Delete"):
          askDelete = it.id
          askDeleteOpen = true
      if menuItem((if r.mark == it.by: "Stop highlighting" else: "Highlight this author"), enabled = it.by.len > 0):
        r.mark = if r.mark == it.by: "" else: it.by
      if menuItem("Only this author", enabled = it.by.len > 0):
        r.onlyBy = it.by
        inc version
      if menuItem("Open comment thread"): openItem(it.id)
      if menuItem("Go to parent", enabled = it.parent != r.id and rowOf(it.parent) >= 0): jumpTo(it.parent)
      # the replies beside it
      let sibs = if it.parent == r.id: r.thread.sortedKids(r.thread.root.kids, r.order)
                 elif it.parent in r.thread.items: r.thread.sortedKids(r.thread.items[it.parent].kids, r.order)
                 else: @[]
      let me = sibs.find(it.id)
      if menuItem("Previous reply beside it", enabled = me > 0): jumpTo(sibs[me - 1])
      if menuItem("Next reply beside it", enabled = me >= 0 and me < sibs.high): jumpTo(sibs[me + 1])
      if menuItem("Back to the story"): r.feed.scrollTo(0)
      if menuItem("Copy Hacker News link"): copyText(hnItemLink(it.id), "Link")
      if menuItem("Share"): shareLink("A comment by " & it.by, hnItemLink(it.id))
      if menuItem("Open on Hacker News"): discard openUrl(hnItemLink(it.id))

proc readerBar(compact: bool) =
  template r: untyped = reader
  let story {.cursor.} = r.thread.root     # (itself: a copy of a story is its texts and its replies' list)
  onBar(1, true):
    row([0, -1, 0, 0, 0, 0, 0]):
      if toolButton(nfArrowLeft, "Back (Esc)", size = 1.2): backLater()
      col:
        if r.has:
          label(r.counts, 0.8, color = mixColor(titleColors(true).bg, barInk, 0.7))
          let room = max(dp(60), available() - dp(8))
          if r.cutRoom != room or r.cutTitle.len == 0:
            r.cutRoom = room
            r.cutTitle = ellipsize(r.title, room, style(bold = true))
          label(r.cutTitle, bold = true, literal = true, color = barInk)
      if onTool(nfSearch, "Find in this discussion (Ctrl+F)", r.findOpen, 1.2):
        r.findOpen = not r.findOpen
        if r.findOpen: focusOn = 3
        else:
          r.find = ""
          r.needle = ""
          r.htmls.clear()
          rebuildRows()
      let isStory = r.has and story.kind != ikComment
      if not isStory: space(0)
      elif dlId == r.id:
        # (the button is there for the press and the screen reader; the mark is drawn over its face)
        if toolButton(" ", "Downloading: tap to cancel", size = 1.2): dlStop.store(true)
        downloadMark(inset(ui.lastRect, dp(3)))
      elif r.id in st.downloads:
        if toolButton(nfCheckCircle, "Kept offline: stop keeping it", size = 1.2): releaseOffline(r.id)
      elif toolButton(nfDownload, "Download for offline reading", size = 1.2): startDownload(story)
      if isStory:
        let saved = st.isSaved(r.id)
        if saved:
          if onTool(nfBookmark, "Saved: tap to remove (S)", true, 1.2): toggleSaved(story)
        elif onTool(nfBookmark, "Save for later (S)", false, 1.2): toggleSaved(story)
      else: space(0)
      if compact: space(0)
      elif toolButton(nfRefresh, "Refresh (R)", size = 1.2): loadReader(poRefresh)
      if compact:
        if toolButton(nfExternalLink, "Open on Hacker News", size = 1.2): discard openUrl(hnItemLink(r.id))
      elif not onePane():
        if focusRead:
          if onTool(nfCompress, "Focus reading (F)", true, 1.2): focusRead = false
        elif onTool(nfExpand, "Focus reading (F)", false, 1.2): focusRead = true
      else: space(0)
  if r.findOpen:
    row([-1, 0, 0, 0]):
      if focusOn == 3:
        focusOn = 0
        focusFirstText()
      if searchBox(r.find, "Find in this discussion"): r.findTyped = ui.now
      label((if r.matches.len > 0 and r.needle.len > 0: $(r.matchSel + 1) & " of " & $r.matches.len
             elif r.needle.len > 0: "None" else: ""), 0.85, color = secondaryText())
      if toolButton(nfArrowUp, "Previous match (Shift+Enter)", enabled = r.matches.len > 0): showMatch(-1)
      if toolButton(nfArrowDown, "Next match (Enter)", enabled = r.matches.len > 0): showMatch(1)
    # (typing rests 180 ms before the thread is searched)
    if r.find.strip.toLowerAscii != r.needle:
      if ui.now - r.findTyped >= 180:
        r.needle = r.find.strip.toLowerAscii
        r.matchSel = 0
        r.htmls.clear()
        rebuildRows()
        if r.matches.len > 0: r.feed.scrollTo(r.matches[0] + 1)
      else: wakeIn(60)
  if dlId == r.id and dlId != 0:
    row([-1, 0]):
      label(downloadText(), 0.85, color = secondaryText())
      if toolButton("Cancel", "Stop the download"): dlStop.store(true)
    wakeIn(250)                        # (the count, as it moves)
  busyBar((r.loading and r.has) or (dlId == r.id and dlId != 0), name = "Loading")

proc readerPage(compact: bool) =
  template r: untyped = reader
  takeReader()
  if r.has and r.rowsAt != version: rebuildRows()
  readerBar(compact)
  let barY = layoutY()
  template rows: untyped =
    let n = r.rows.len
    let count = if r.has: n + 2 else: 0
    r.feed.empty = ""
    for i in feed(count, r.feed, key = "thread", rowH = 120):
      if i == 0: storyHead()
      elif i <= n:
        if i - 1 < r.rows.len: replyRow(r.rows[i - 1], i - 1)   # (the rows may have been made again above)
      else:
        label(r.footer, 0.85, color = secondaryText())
        row:
          if r.thread.pending.len > 0 and r.budget < MaxBudget:
            if button("Load more replies", enabled = not r.loading):
              r.budget = min(MaxBudget, r.budget + MoreBudget)
              loadReader()
          if r.thread.failed.len > 0 and button("Retry unavailable replies", enabled = not r.loading):
            loadReader(poRefresh)
          if dest != dMore and lists[dest].shown.len > 1 and button("Next story", nfArrowDown): nextStory(1)
        space(dp(24))
    if r.feed.refresh or r.feed.retry: loadReader(poRefresh)
    # a reply tapped twice folds or unfolds
    if r.feed.tapped >= 1 and r.feed.tapped <= min(n, r.rows.len) and r.needle.len == 0 and not r.newOnly and
       r.onlyBy.len == 0:
      if r.tapRow == r.feed.tapped and ui.now - r.tapAt < 420:
        toggleFold(r.rows[r.feed.tapped - 1].id)
        haptic(hTap)
        r.tapRow = 0
      else:
        r.tapRow = r.feed.tapped
        r.tapAt = ui.now
  if focusRead or ui.w > dp(1500):
    column(maxW = 760): rows()
  else: rows()
  replyMenu()
  if r.has and r.rows.len > 2:
    # how far the reading has come, along the window's top edge of the page
    let frac = clamp(float(max(0, r.feed.last)) / float(r.rows.len), 0.0, 1.0)
    let (px, _) = layoutOrigin()
    if frac > 0.02: fill(rect(px, barY, int(float(layoutWidth()) * frac), max(2, dp(2))), accentColor())
    # the next comment on the story, from wherever the reading is
    let fab = rect(px + layoutWidth() - dp(60), ui.h - dp(if onePane(): 132 else: 76), dp(46), dp(46))
    let h = control(idOf("nextTop"), fab, arButton, "Next comment")
    cardFace(fab, 23.0, tint = (if h.down: mixColor(flatCard(), accentColor(), 0.3) else: flatCard()), elevation = 2)
    let (cx, cy) = (fab.x + fab.w div 2, fab.y + fab.h div 2)
    for o in 0 .. 1:
      line(cx - dp(7), cy - dp(3) + o, cx, cy + dp(4) + o, flatInk())
      line(cx + dp(7), cy - dp(3) + o, cx, cy + dp(4) + o, flatInk())
    if h.clicked:
      for i in max(0, r.feed.first) ..< r.rows.len:
        if r.rows[i].depth == 0 and i + 1 > r.feed.first:
          r.feed.scrollTo(i + 1)
          break
  # back where it was left
  if r.has and not r.placed and r.rows.len > 0:
    r.placed = true
    if r.id in st.place: jumpTo(st.place[r.id])

# ---- a profile ------------------------------------------------------------------------------------

proc profilePage() =
  template p: untyped = profile
  if p.job != nil and p.job.ended:
    if p.job.failed: p.page = UserPage(error: p.job.error)
    else: p.page = p.job.take
    p.has = true
    p.job = nil
  pageBar(p.name)
  scrollPage("profile"):
    if not p.has:
      skeletonRows(4, lines = 2, picture = false)
    elif not p.page.found:
      emptyState(nfUser, "No profile for " & p.name, h = 200, detail = p.page.error)
      row:
        if button("Edit username"):
          sText = "@" & p.name
          dest = dSearch
          lists[dSearch].asked = false
          backLater()
          focusOn = 1
    else:
      let u {.cursor.} = p.page.user
      heading(u.id, 1)
      descriptionList([("Karma", $u.karma), ("Joined", ageText(u.created, nowUnix())),
                       ("Submissions", $u.submitted.len)], columns = 3)
      if u.about.len > 0:
        if p.aboutAt != themeAt:
          p.aboutAt = themeAt
          p.about = toHtml(parseHtml(u.about).blocks, htmlColors(), readPx(), prefs().lineSpacing)
        let ev = readBlock(p.about, pick = true)
        if ev.link.len > 0: openLink(ev.link)
      row:
        if button("All stories"):
          sAuthor = u.id
          sKind = 0
          sText = ""
          submitSearch("")
        if button("All comments"):
          sAuthor = u.id
          sKind = 1
          sText = ""
          submitSearch("")
        if toolButton(nfCopy, "Copy profile link", size = 1.2): copyText(hnUserLink(u.id), "Profile link")
      var mutedNow = false
      for a in st.muteAuthors:
        if cmpIgnoreCase(a, u.id) == 0: mutedNow = true
      var m = mutedNow
      tableGroup(""):
        if tableSwitch("Mute in feeds", m, subtitle = "Hides this author's stories from feeds and search results"):
          if m: st.muteAuthors.add u.id
          else:
            var k = 0
            while k < st.muteAuthors.len:
              if cmpIgnoreCase(st.muteAuthors[k], u.id) == 0: st.muteAuthors.delete(k) else: inc k
          rulesLoaded = false
          touchState()
      if p.page.recent.len > 0:
        tableGroup("Recent"):
          for it in p.page.recent:
            let title = if it.kind == ikComment: parseHtml(it.text).preview(90) else: it.title
            if tableRow(title, subtitle = (if it.kind == ikComment: "Comment" else: sourceText(it)) & " · " &
                        ageText(it.time, nowUnix()), accessory = taChevron, key = $it.id).clicked:
              openItem(it.id)

# ---- settings -------------------------------------------------------------------------------------

proc loadRules() =
  if rulesLoaded: return
  rulesLoaded = true
  ruleDraft = [st.muteDomains, st.muteAuthors, st.muteWords]

proc rulesChanged(): bool =
  ruleDraft[0] != st.muteDomains or ruleDraft[1] != st.muteAuthors or ruleDraft[2] != st.muteWords

proc runStore(what: int) =
  ## The store's upkeep, on a worker; then how much it holds.
  let path = dbPath
  let saved = st.saved
  storageText = "Measuring…"
  storage = job(proc (): StorageUse =
    let d = openStore(path)
    defer: d.close()
    case what
    of 1: d.cleanTemporary(saved)
    of 2: d.clearContent()
    else: discard
    d.storageUse)

proc settingsPage() =
  pageBar("Settings")
  loadRules()
  if storage != nil and storage.ended:
    if storage.failed: storageText = "The store could not be read: " & storage.error
    else:
      let u = storage.take
      storageText = store.sizeText(u.bytes) & " · " & plural(u.items, "cached item", "cached items") & " · " &
                    plural(u.downloads, "download", "downloads")
    storage = nil
  scrollPage("settings"):
    if stateError.len > 0:
      noticeCard(nfShield, "Reading data was not read", stateError &
                 " Nothing is written over it until a backup is imported.", bkWarning)
    var p = prefs()[]
    tableGroup("Appearance"):
      settingChoice("Colors", ["System", "Light", "Dark", "Custom"], p.appearance)
      var acc = AccentNames.find(p.accent)
      var pick = if acc < 0: AccentNames.len else: acc
      if settingCombo("Accent", ["Amber", "Rust", "Moss", "Teal", "Indigo", "Plum", "Custom"], pick):
        if pick < AccentNames.len: p.accent = AccentNames[pick]
        elif acc >= 0: p.accent = AccentHex[acc]
      settingToggle("True black", p.trueBlack, "A dark appearance on black")
      settingChoice("Language", ["System", "English", "العربية"], p.language)
      settingToggle("Compact story rows", p.compactRows, "The source, author and age on one line")
      settingToggle("Link previews", p.linkPreviews,
                    "A card for the links in a reply. Each linked site is asked for its title and picture")
      settingToggle("Dark web pages", p.darkPages, "A page opened in Jamra is shown dark while Jamra is dark")
      settingChoice("Look", ["Harmony", "Glass", "Gloss", "Web"], p.look,
                    "How buttons, cards and bars are drawn. Harmony is Jamra's own flat look")
      settingChoice("Open links", ["In Jamra", "In the browser"], p.openLinks,
                    (if webHere(): "" else: "This system has no web view: links open in the browser"))
      when not (defined(android) or defined(ios) or defined(wasm)):
        settingChoice("Screen", ["Automatic", "Touch", "Mouse"], p.pointing,
                      "Touch: a finger's drag scrolls. Automatic follows what you use on Windows")
    if p.appearance == 3 or p.accent notin AccentNames:
      # colors of the reader's own: typed, then previewed
      form(120):
        if p.accent notin AccentNames:
          field("Accent:"):
            row([110, 0]):
              edit(accentBox, hint = p.accent, maxLen = 7, invalid = accentBox.len > 0 and not validHex(accentBox))
              (let sw = place(dp(44), dp(22)); roundRect(sw, 6.0, hexColor(p.accentHex)); box(sw, mixColor(ui.theme.window, ui.theme.text, 0.3)))
        if p.appearance == 3:
          field("Background:"):
            row([110, 0]):
              edit(backBox, hint = p.background, maxLen = 7, invalid = backBox.len > 0 and not validHex(backBox))
              (let sw = place(dp(44), dp(22)); roundRect(sw, 6.0, hexColor(p.background)); box(sw, mixColor(ui.theme.window, ui.theme.text, 0.3)))
        field(""):
          if button("Preview colors"):
            hexNote = ""
            if accentBox.len > 0:
              if validHex(accentBox): p.accent = accentBox.toUpperAscii
              else: hexNote = "A color is written #RRGGBB, as #C4501B."
            if backBox.len > 0:
              if validHex(backBox): p.background = backBox.toUpperAscii
              else: hexNote = "A color is written #RRGGBB, as #F4F2EE."
      if hexNote.len > 0: label(hexNote, 0.9, color = badColor())
    # the reading text: four presets to tap, each showing its own size, then the two fine controls,
    # and a few lines set as they will be read
    beginTableGroup("Reading text")
    endTableGroup()
    const presets = [("Compact", 90, 135), ("Comfortable", 100, 150), ("Large", 118, 160), ("Extra large", 135, 170)]
    template presetCard(i: int) =
      let (name, size, spacing) = presets[i]
      let on = p.textSize == size and p.lineSpacing == spacing
      withId(i):
        beginSurfaceCard(onTap = true, pad = 12, key = "preset",
                         tint = (if on: mixColor(flatCard(), accentColor(), 0.16) else: flatCard()))
        row([-1, 0]):
          label("Aa", 1.0 + float(i) * 0.28, bold = true, color = (if on: flatInk() else: ui.theme.text))
          if on: discard icon(nfCheckCircle, flatInk(), 1.1) else: space(0)
        label(name, bold = on)
        label($size & "% · " & $spacing & "% spacing", 0.8, color = secondaryText())
        if endSurfaceCard().clicked: (p.textSize, p.lineSpacing) = (size, spacing)
    if layoutWidth() >= dp(520):
      row([-1, -1, -1, -1]):
        for i in 0 .. 3:
          col: presetCard(i)
    else:
      for pair in [[0, 1], [2, 3]]:
        row([-1, -1]):
          for i in pair:
            col: presetCard(i)
    if sampleAt != themeAt:
      sampleAt = themeAt
      sampleHtml = toHtml(parseHtml("The best tools disappear into the work. You stop noticing the program " &
        "and only notice what you are making.<p>&gt; Boring is a feature you have to defend.<p>A reply, with " &
        "<i>emphasis</i>, <code>code</code> and a <a href=\"https://news.ycombinator.com/\">link</a>.").blocks,
        htmlColors(), readPx(), prefs().lineSpacing)
    beginSurfaceCard(pad = 14, key = "sample")
    label("Preview", 0.8, bold = true, color = secondaryText())
    readBlock(sampleHtml)
    endSurfaceCard()
    tableGroup("", "Applies to stories, replies and biographies, not to the lists."):
      settingChoice("Typeface", ["Sans", "Serif", "Mono"], p.readFont)
      settingSlider("Type size", p.textSize, 80, 160, suffix = "%")
      settingSlider("Line spacing", p.lineSpacing, 110, 190, suffix = "%")
      if tableButton("Reset theme and type"):
        let d = defaultPrefs()
        (p.appearance, p.accent, p.background, p.textSize, p.lineSpacing) =
          (d.appearance, d.accent, d.background, d.textSize, d.lineSpacing)
        accentBox = ""
        backBox = ""
    if p != prefs()[]:
      p.normalize()
      draft = p
      draftOn = draft != st.prefs
    if draftOn:
      noticeCard(nfPaintBrush, "A preview", "These preferences are shown, not kept, until you apply them.", bkInfo)
    row:
      if button("Apply preferences", enabled = draftOn, accent = draftOn):
        st.prefs = draft
        draftOn = false
        touchState()
        say("Preferences applied")
      if button("Discard preference edits", enabled = draftOn):
        draftOn = false
        accentBox = ""
        backBox = ""
    tableGroup("Dark at night", "With Colors on System: dark between these hours, whatever the system says. " &
               "The same hour twice: off."):
      settingSlider("From", p.nightFrom, 0, 23, suffix = ":00")
      settingSlider("To", p.nightTo, 0, 23, suffix = ":00")
    tableGroup("Notifications", "Checked every half hour or so while Jamra is closed, every ten minutes while it is open."):
      settingToggle("Replies and followed stories", p.notifyNews,
                    "Replies to your comments (signed in), and new comments on the stories you follow")
    tableGroup("Muted in feeds", "A domain mutes its subdomains too; paste an article's link to mute its site."):
      segmented(["Domains", "Authors", "Title keywords"], ruleKind)
    var before = ruleDraft[ruleKind]
    if tagInput(ruleDraft[ruleKind], ruleText, placeholder = ["example.com", "@name", "a word"][ruleKind]):
      # (what was typed, as a rule is kept; what is none is left out)
      var clean: seq[string]
      for t in ruleDraft[ruleKind]:
        let c = cleanRule(ruleKind, t)
        if c.len > 0 and c notin clean: clean.add c
      if clean.len < ruleDraft[ruleKind].len and ruleDraft[ruleKind].len > before.len:
        say(["That is not a domain.", "That is not a Hacker News name.", ""][ruleKind])
      ruleDraft[ruleKind] = clean
    row:
      if button("Save filters", enabled = rulesChanged(), accent = rulesChanged()):
        st.muteDomains = ruleDraft[0]
        st.muteAuthors = ruleDraft[1]
        st.muteWords = ruleDraft[2]
        touchState()
        say("Filters saved")
      if button("Discard filter edits", enabled = rulesChanged()): rulesLoaded = false
    tableGroup("Offline storage", storageText):
      settingSlider("Items kept in the cache", p.cacheTarget, 100, 20000)
      if tableButton("Check storage use"): runStore(0)
      if tableButton("Clean temporary cache"): (askClear, askOpen) = (1, true)
      if tableButton("Clear cached content", destructive = true): (askClear, askOpen) = (2, true)
      if tableButton("Clear reading history", destructive = true): (askClear, askOpen) = (3, true)
    if p.cacheTarget != prefs().cacheTarget:
      draft = prefs()[]
      draft.cacheTarget = p.cacheTarget
      draftOn = draft != st.prefs
    tableGroup("Hacker News account", "The password is never kept: only the session Hacker News answers with, " &
               "in the system's keyring. It is not in a backup."):
      if session.signedIn:
        discard tableRow(session.user, glyph = nfUser, subtitle = "Signed in")
        if tableButton("Sign out", destructive = true): signOut()
      elif tableButton(if signBusy: "Signing in…" else: "Sign in", enabled = not signBusy): askSignIn()
    tableGroup("Reading data", "Saved, read and hidden stories, filters and preferences as JSON. " &
               "Downloads stay with the device: a backup does not carry them."):
      if tableButton("Copy backup"):
        backupText = pretty(st.toJson)
        putClipboardText(backupText)
        say("Backup copied")
    if backupText.len > 0:
      editArea(backupText, lines = 5, readOnly = true)
    label("Paste a backup to restore it:", 0.9, color = secondaryText())
    if editArea(importText, lines = 4):
      importReady = false
      importNote = ""
    row:
      if button("Import this backup", enabled = importText.strip.len > 0):
        var tmp = initState()
        let err = stateFromJson(importText, tmp, downloads = false)
        if err.len > 0:
          importNote = err
          importReady = false
        else:
          importState = tmp
          importReady = true
          importNote = "This backup has " & plural(tmp.saved.len, "saved story", "saved stories") & " and " &
                       plural(tmp.readAt.len, "story", "stories") & " of history."
      if importReady and button("Replace reading data", accent = true):
        importState.downloads = st.downloads
        st = importState
        stateError = ""
        importReady = false
        importText = ""
        importNote = "Reading data replaced."
        rulesLoaded = false
        themeKey = -1
        touchState()
    if importNote.len > 0: label(importNote, 0.9, color = (if importReady: goodColor() else: secondaryText()))
    tableGroup("Diagnostics", "Jamra writes the steps it takes (pages opened, the web view's steps) to a file on " &
               "this device, so that what led to a crash can be read after it. Nothing is sent unless you send it."):
      if tableButton("Show the report"):
        reportText = diagnostics()
        reportOpen = true
      if tableButton("Copy the report"):
        putClipboardText(diagnostics())
        say("Report copied")
      if tableButton("Share the report"):
        if not share(text = diagnostics(), title = "Jamra report"):
          putClipboardText(diagnostics())
          say("Report copied")
    if reportOpen:
      editArea(reportText, lines = 14, readOnly = true)
      row:
        if button("Hide"): reportOpen = false
    tableGroup("About"):
      discard tableRow(AppName & " " & AppVersion, subtitle = "A Hacker News reader made with Retro Nim UI " &
                       RetroVersion)
      discard tableRow("Developed by Sultan Al Isaiee", subtitle = "@foxoman · www.foxoman.net")
      if tableRow("After Ember, for FerroUI", subtitle = "github.com/FerroUI/Ember · MIT",
                  accessory = taChevron).clicked: discard openUrl("https://github.com/FerroUI/Ember")
      discard tableRow("Not affiliated with Hacker News or Y Combinator",
                       subtitle = "Stories by the official API, search by Algolia")
  let what = ["", "Clean temporary cache?", "Clear cached content?", "Clear reading history?"][askClear]
  let detail = ["", "Unpinned stories and replies, cached searches and profiles are removed. " &
                    "Saved stories, downloads and the feed lists stay.",
                "Everything cached is removed, downloads too. Bookmarks stay in Saved and can be downloaded again.",
                "Read markers, reading positions, the replies seen and recent searches are removed."][askClear]
  case alertBox(askOpen, what, detail, ["Cancel", (if askClear == 1: "Clean" else: "Clear")], cancel = 0)
  of 1:
    case askClear
    of 1: runStore(1)
    of 2:
      st.downloads.clear()
      touchState()
      runStore(2)
    else:
      st.clearHistory()
      touchState()
      say("Reading history cleared")
  else: discard

proc keysPage() =
  pageBar("Keyboard shortcuts")
  scrollPage("keys"):
    tableGroup("Anywhere"):
      for (k, what) in [("Ctrl+K", "Search"), ("J / K", "The next or the previous story"),
                        ("R", "Refresh the feed or the discussion"), ("U", "Only unread stories"), ("M", "Mark every story of the list read"),
                        ("S", "Save or unsave the open story"), ("O", "Open the article"),
                        ("Ctrl+Z", "Undo the last change to a story"), ("Esc", "Close Find, leave focus reading, go back")]:
        row([-1, 0]):
          label(what)
          keyCaps(k)
    tableGroup("In a discussion"):
      for (k, what) in [("Ctrl+F", "Find in the discussion (in a library list: in the list)"),
                        ("Enter", "The next match"), ("Shift+Enter", "The previous match"),
                        ("Ctrl+Enter", "Read the match in the whole thread"), ("F", "Focus reading")]:
        row([-1, 0]):
          label(what)
          keyCaps(k)

# ---- an article, in Jamra ---------------------------------------------------------------------------

proc drawWebCard(area: Rect; t: float) =
  ## A web page as a card that comes up from the foot of the page it was opened from, which
  ## stays behind it, dimmed: its bar -- a grip, the page's title and site, reader mode, the
  ## browser, close -- dragged down puts it away (the page itself takes its own scrolling), as
  ## Back and a tap on what shows above it do.
  let url {.cursor.} = webCard.url
  let gap = dp(if onePane(): 40 else: 28)          # (what shows of the page behind, above the card)
  let tall = max(dp(160), area.h - gap)
  # let go before it was far enough: back up, eased
  var drag = webCard.drag
  if webCard.relAt > 0:
    let k = clamp(float(ui.now - webCard.relAt) / 180.0, 0.0, 1.0)
    drag = int(float(webCard.relFrom) * (1 - k) * (1 - k))
    if k >= 1: webCard.relAt = 0
    ui.redraw = true
  let e = 1 - (1 - t) * (1 - t) * (1 - t)
  let y = area.y + gap + int(float(tall) * (1 - e)) + drag
  let card = rect(area.x, y, area.w, tall + dp(24))
  fill(area, withAlpha(color(0, 0, 0), int(110.0 * e * (1 - clamp(drag / max(1, tall), 0.0, 1.0)))))
  if webCard.open and interact(idOf("webabove"), rect(area.x, area.y, area.w, max(0, y - area.y)), focusable = false).clicked:
    backLater()
  pushClip(area)                                   # (its foot stays in the page's room: square there)
  let solidSheet = glassSolid
  glassSolid = true                                # (a web page under it: no glass to see through)
  sheetFace(card)                                  # (the kit's sheet, as the look draws it)
  glassSolid = solidSheet
  # the bar: held and drawn down
  let barH = dp(62)
  let grab = interact(idOf("webgrip"), rect(card.x, card.y, max(dp(80), card.w - dp(150)), barH), focusable = false,
                      drags = true)
  accessNode(arButton, "Drag down to close the page")
  if grab.dragging:
    webCard.drag = max(0, grab.y - grab.startY)
    webCard.relAt = 0
    ui.redraw = true
  elif webCard.drag > 0:
    if webCard.drag > min(dp(160), tall div 4):
      haptic(hTap)
      backLaterWeb = true
    else:
      webCard.relFrom = webCard.drag
      webCard.relAt = max(1, ui.now)
    webCard.drag = 0
  let live = grab.hover or grab.dragging
  roundRect(rect(card.x + card.w div 2 - dp(20), card.y + dp(7), dp(40), dp(4)), float(dp(2)),
            (if live: accentColor() else: mixColor(ui.theme.window, ui.theme.text, 0.28)))
  popClip()
  pushFrame(rect(card.x + dp(12), card.y + dp(16), card.w - dp(24), dp(52)))
  row([-1, 0, 0, 0]):
    col:
      if webTitle.len > 0: label(webTitle, bold = true, literal = true)
      else: label(webCard.site, bold = true, literal = true)
      label(webCard.site, 0.8, color = secondaryText())
    if toolButton(nfFont, "Reader mode", size = 1.2):
      let u = url
      closeWeb()
      openArticle(u)
    if toolButton(nfExternalLink, "Open in the browser", size = 1.2): discard openUrl(url)
    if toolButton(nfTimes, "Close the page (Esc)", size = 1.2): backLaterWeb = true
  discard popFrame()
  # the page: from side to side of the card, under its bar
  let pageY = card.y + dp(70)
  pushFrame(rect(card.x + 1, pageY, card.w - 2, max(dp(40), area.y + area.h - pageY)))
  busyBar(webBusy and webCard.open, name = "Loading")
  if webCard.open and t > 0.985:
    # (the page itself once the card is up: a system's view moved every frame of the way would
    # trail the card)
    if webLogged != url:
      # (each step of a page's opening, written before it is taken: the last line says how far it came)
      webLogged = url
      webFrames = 0
      crumb("web: asking the view for " & url & " in " & $remainingH() & " px, dark " & $(luminance(ui.theme.window) < 0.42))
    # a page shown dark while Jamra is dark (the reader's choice): asked again when either changes
    let wantDark = prefs().darkPages and luminance(ui.theme.window) < 0.42
    if webDark != ord(wantDark) or webFrames == 0:
      webDark = ord(wantDark)
      webForceDark("article", wantDark)
      crumb("web: pages dark " & $wantDark)
    let ev {.cursor.} = webView(url, key = "article", engine = weSystem)
    inc webFrames
    if webFrames in [1, 2, 10, 60]: crumb("web: frame " & $webFrames & " drawn, loading " & $ev.loading &
                                           ", progress " & $ev.progress & (if javaError().len > 0: ", java " & javaError() else: ""))
    if ev.title != webTitle:
      webTitle = ev.title
      crumb("web: title \"" & webTitle & "\"")
    if ev.loading != webBusy:
      webBusy = ev.loading
      crumb("web: loading " & $webBusy)
      ui.redraw = true
    if ev.back: backLater()
  elif webCard.open:
    skeletonRows(5, lines = 3, picture = false)
  discard popFrame()
  if backLaterWeb:
    backLaterWeb = false
    closeWeb()

template underCard(body: untyped) =
  ## A page of the window with the web page's card over it while one is open: the page then
  ## drawn as it is, taking no input.
  let (ucX, _) = layoutOrigin()
  let ucArea = rect(ucX, layoutY(), layoutWidth(), remainingH())
  let ucT = animated((if webCard.open: 1.0 else: 0.0), 260, "webcard")
  if ucT > 0.001:
    inert: body
    drawWebCard(ucArea, ucT)
  else: body

proc articlePage() =
  ## Reader mode: the article's text in the reading type, nothing of its page run.
  let url = current().user
  if art.url != url:
    art = (url, nil, false, Article(), "", -1)
    let (path, u) = (dbPath, url)
    art.job = job(proc (): Article = loadArticle(path, u))
  if art.job != nil and art.job.ended:
    art.a = if art.job.failed: Article(error: art.job.error) else: art.job.take
    art.has = true
    art.job = nil
  onBar(2, true):
    row([0, -1, 0]):
      if toolButton(nfArrowLeft, "Back (Esc)", size = 1.2): backLater()
      col:
        label(ellipsize((if art.a.title.len > 0: art.a.title else: domainOf(url)), max(dp(60), available() - dp(8)),
                        style(bold = true)), bold = true, color = barInk)
        label(domainOf(url), 0.8, color = mixColor(titleColors(true).bg, barInk, 0.7))
      if toolButton(nfExternalLink, "Open the page", size = 1.2): openLink(url)
  scrollPage("article", 720, -1, 40):
    if not art.has: skeletonRows(6, lines = 3, picture = false)
    elif not art.a.ok:
      space(dp(40))
      centered:
        discard icon(nfNewspaper, secondaryText(), 2.4)
        label("No article to read here", 1.1, bold = true)
        label(art.a.error, 0.9, color = secondaryText())
        if button("Open the page", accent = true): openLink(url)
    else:
      if art.at != themeAt:
        art.at = themeAt
        var blocks = art.a.articleDoc.blocks
        if blocks.len > 0 and blocks[0].kind == bkHeading: blocks.delete(0)   # (the title is said above)
        art.html = toHtml(blocks, htmlColors(), readPx() + 1, prefs().lineSpacing)
      label(art.a.title, 1.6, bold = true)
      label(art.a.site, 0.85, color = flatInk())
      separator()
      let ev = readBlock(art.html, pick = true)
      if ev.link.len > 0: openLink(ev.link)

# ---- the window -----------------------------------------------------------------------------------

proc detailPage(compact: bool) =
  case current().kind
  of dkThread: readerPage(compact)
  of dkProfile: profilePage()
  of dkSettings: settingsPage()
  of dkKeys: keysPage()
  of dkWeb: discard                  # (a web page is a card over the page now: `drawWebCard`)
  of dkArticle: articlePage()
  of dkNone:
    # the reading desk: an unread story of the list, to start from
    template L: untyped = lists[dest]
    var pick = -1
    if dest != dMore:
      for i in L.shown:
        if not st.isRead(L.items[i].id):
          pick = i
          break
    space(dp(140))
    centered:
      discard icon(nfNewspaper, secondaryText(), 3.0)
      label("Pick a story to read", 1.15, bold = true)
      if pick >= 0:
        label("Or start with an unread one:", 0.9, color = secondaryText())
        if button(ellipsize(L.items[pick].title, dp(320), style(bold = true))): openFromList(dest, L.items[pick])

proc listPage(showTools: bool; wide = false) =
  case dest
  of dSearch: searchPage(showTools, wide)
  of dMore: morePage()
  else: storyList(dest, showTools, wide)

proc goTo(d: Dest) =
  if d == dest and lists[d].feed.first > 0:
    lists[d].feed.scrollTo(0)          # (the place chosen again: its top)
  if d != dest:
    keptShown.clear()
    findOpen = false
    findBox = ""
    inc version
  dest = d
  if d == dSearch and lists[dSearch].asked and not lists[dSearch].loaded: lists[dSearch].asked = false

proc keys() =
  ## The shortcuts: after the controls, so a text box keeps its letters.
  if hotkeyPressed("Ctrl+K"):
    if shape() == shWide and not focusRead: focusFirstText()     # (the box in the top bar)
    else:
      if onePane(): (while goBack(): discard)
      goTo(dSearch)
      lists[dSearch].asked = false
      focusOn = 1
  if hotkeyPressed("Ctrl+F"):
    if current().kind == dkThread and (not isLibrary(dest) or onePane() or reader.findOpen):
      reader.findOpen = true
      focusOn = 3
    elif isLibrary(dest):
      findOpen = true
      inc version
      focusOn = 2
  if reader.findOpen and current().kind == dkThread:
    if hotkeyPressed("Ctrl+Enter"):
      if reader.matches.len > 0: readInContext(reader.rows[reader.matches[reader.matchSel]].id)
    elif hotkeyPressed("Shift+Enter"): showMatch(-1)
    elif hotkeyPressed("Enter"): showMatch(1)
  if keyHit(KeyEsc) or backPressed():
    if current().kind == dkThread and reader.findOpen:
      reader.findOpen = false
      reader.find = ""
      reader.needle = ""
      reader.htmls.clear()
      rebuildRows()
    elif findOpen:
      findOpen = false
      findBox = ""
      inc version
    elif focusRead: focusRead = false
    elif not goBack():
      if dest notin {dFront} and onePane(): goTo(dFront)
  if webCard.open or typing() or ui.mods * {CtrlPressed, AltPressed, GuiPressed} != {}: return
  if keyHit(KeyJ): nextStory(1)
  elif keyHit(KeyK): nextStory(-1)
  elif keyHit(KeyU): setUnreadOnly(not unreadOnly)
  elif keyHit(KeyM):
    if isPublic(dest) or dest == dSearch: markListRead(dest)
  elif keyHit(KeyR):
    if current().kind == dkThread: loadReader(poRefresh)
    elif isPublic(dest): startFeed(dest, 0, poRefresh)
  elif keyHit(KeyS):
    if current().kind == dkThread and reader.has and reader.thread.root.kind != ikComment:
      toggleSaved(reader.thread.root)
  elif keyHit(KeyO):
    if current().kind == dkThread and reader.has:
      let it = reader.thread.root
      openLink(if it.url.len > 0: it.url else: hnItemLink(it.id))
  elif keyHit(KeyF):
    if current().kind == dkThread and not onePane(): focusRead = not focusRead

proc saveNow(wait: bool) =
  ## Writes the reader's state (and lets the cache's oldest go), off the frame.
  if stateError.len > 0: return
  st.trim()
  let path = dbPath
  let text = $st.toJson
  let target = st.prefs.cacheTarget
  let saved = st.saved
  dirty = false
  if wait:
    try: saveAndPrune(path, text, target, saved, true)
    except CatchableError: discard
  else:
    saveJob = job(proc (): bool =
      saveAndPrune(path, text, target, saved, false)
      true)

proc panes(tools: bool) =
  ## The list and the page beside it. What parts them is the window's own color with a small
  ## grip in its middle: dragged, it shares the room (the grip lights up under the pointer).
  if listW == 0: listW = min(st.prefs.listWidth, (if shape() == shRail: 300 else: 350))
  let room = layoutWidth() * 100 div max(1, dp(100))
  listW = clamp(listW, 240, max(260, room - 400))
  row([listW, 18, -1]):
    col: listPage(tools)
    col:
      let r = place(dp(18), max(dp(40), remainingH()))
      let h = interact(idOf("splitter"), r, focusable = false, drags = true)
      accessNode(arSlider, "The list's width", $listW)
      if h.dragging:
        let moved = (h.x - h.startX) * 100 div max(1, dp(100))
        listW = clamp(listGrab + (if ui.rtl: -moved else: moved), 240, max(260, room - 400))
        ui.redraw = true
      else: listGrab = listW
      if h.hover or h.dragging: ui.cursor = curSizeWE
      # the grip: a short rounded bar, three dots in it when it is held
      let live = h.hover or h.dragging
      let (cx, cy) = (r.x + r.w div 2, r.y + r.h div 2)
      let gw = dp(if live: 6 else: 4)
      let gh = dp(if h.dragging: 56 else: 40)
      roundRect(rect(cx - gw div 2, cy - gh div 2, gw, gh), float(gw) / 2,
                (if live: accentColor() else: mixColor(ui.theme.window, ui.theme.text, 0.20)))
    col: underCard(detailPage(false))
  if not ui.mouseDown and abs(listW - st.prefs.listWidth) > 2 and not draftOn:
    st.prefs.listWidth = listW
    touchState()

proc edgeBack() =
  ## A finger that comes in from the screen's starting edge and goes on across: Back.
  if not onePane() or current().kind == dkNone: return
  if ui.pressed and ui.mx < dp(22): edge = (true, ui.mx, ui.my)
  if edge.on:
    if ui.mouseDown:
      let dx = ui.mx - edge.x
      if dx > dp(12) and abs(ui.my - edge.y) < dx:
        ui.dragsActive = true
        let t = clamp(dx / dp(110), 0.0, 1.0)
        disc(float(dp(18)) * t - float(dp(6)), float(ui.my), float(dp(20)), withAlpha(accentColor(), int(200 * t)))
        ui.redraw = true
    else:
      if ui.mx - edge.x > dp(90) and abs(ui.my - edge.y) < dp(120):
        haptic(hTap)
        backLater()
      edge.on = false

proc widgetNow() =
  ## The home screen's widget: the front page's first story.
  template L: untyped = lists[dFront]
  if L.items.len > 0 and L.items[0].title != widgetLine:
    widgetLine = L.items[0].title
    homeWidget("Hacker News", widgetLine & "\n" & plural(L.items[0].score, "point", "points") & " · " &
               plural(L.items[0].descendants, "comment", "comments"), ["Open"])

const PhoneTabs = [dFront, dLatest, dSearch, dSaved, dMore]

proc takeOutside() =
  ## A Hacker News link the app was opened with, or a text another app shared with it.
  let l = takeLink()
  if l.len > 0: openLink(l)
  let sh = sharedIn()
  if sh.text.len > 0:
    var found = false
    for w in sh.text.splitWhitespace:
      let h = parseHnLink(w)
      if h.kind != lkNone and not found:
        found = true
        if h.kind == lkItem: openItem(h.id) else: openUser(h.user)
    if not found:
      # (an article's address, or words: is it on Hacker News?)
      sText = sh.text.strip
      if sText.len > MaxSearchText: sText.setLen(MaxSearchText)
      sKind = 0
      submitSearch(sText)

var
  wasPaused = false

proc heartbeat(): float =
  ## For the report: Jamra going to the background and coming back, so a freeze can be told from
  ## an app that was only put away (an app at rest draws no frames: a wait between two says nothing).
  result = epochTime()
  if ui.paused != wasPaused:
    wasPaused = ui.paused
    if ui.paused:
      # put away: what was only kept to draw sooner is given back (made again when it is back)
      ages.clear()
      rowTexts.clear()
      rowHeights.clear()
    crumb(if ui.paused: "to the background" else: "back to the front")
    if not ui.paused: darkAt = 0     # (back: the system's look is asked again; the kit wakes a frame for it)

proc paintWindow() =
  ## The window's own color under everything, opaque: on Android a system view (a web page) lies
  ## under the app's picture, which is see-through from the first one on -- what Jamra does not
  ## paint there shows what is behind the app. The page's own place is cut clear by the kit as
  ## the frame ends.
  fill(rect(0, 0, ui.w, ui.h), withAlpha(ui.theme.window, 255))

proc sideWidth(): int =
  ## The side column's width, in design pixels: room for its longest name in the look's and the
  ## language's own letters (Gloss's are bolder, Glass's rows inset: 172 cut "Saved for later").
  if sideW == 0:
    var widest = 0
    let st0 = style(bold = true)
    for d in Dest: widest = max(widest, textWidth(tr(DestNames[d]), st0))
    for name in ["Saved for later", "Hidden stories", "History", "Search", "More"]:
      widest = max(widest, textWidth(tr(name), st0))
    let px = widest + dp(96)                      # (the glyph, the count at the end, the row's own insets)
    sideW = clamp(px * 100 div max(1, dp(100)), 172, 280)
  sideW

proc frame() =
  spot("outside")
  let began = heartbeat()
  followPointing()
  paintWindow()
  defer:
    let took = epochTime() - began
    if took > 1.0: crumb("a frame took " & $int(took * 1000) & " ms (page " & $current().kind & ", list " & $dest & ")")
  applyNavigation()
  applyTheme()
  spot("theme")
  takeOutside()
  takeDownload()
  takeAccount()
  takePreviews()
  watchNow()
  widgetNow()
  for (tag, action) in notificationActions():
    # a notification pressed: its story (or the reply it tells of)
    if tag.startsWith("story") or tag.startsWith("reply"):
      try: openItem(parseInt(tag[5 .. ^1]))
      except ValueError: discard
    elif tag == "widget" and lists[dFront].items.len > 0: openItem(lists[dFront].items[0].id)
  spot("takes")
  let sh = shape()
  var tab = max(0, PhoneTabs.find(dest))
  if dest notin PhoneTabs: tab = 4
  case sh
  of shPhone, shStrip:
    let showsDetail = current().kind != dkNone
    template pane: untyped =
      underCard:
        if showsDetail: detailPage(true) else: listPage(true)
    var items: array[5, (string, string)]
    for i, d in PhoneTabs: items[i] = (DestGlyphs[d], ["Home", "Latest", "Search", "Saved", "More"][i])
    let was = tab
    if sh == shPhone:
      bottomNav(items, tab)
      if tab != was:
        (while goBack(): discard)
        goTo(PhoneTabs[tab])
      pane()
    else:
      row([64, -1]):
        col:
          var labels, glyphs: array[5, string]
          for i in 0 ..< 5: (glyphs[i], labels[i]) = items[i]
          if navRail(labels, tab, glyphs, w = 64):
            (while goBack(): discard)
            goTo(PhoneTabs[tab])
        col: pane()
  of shRail, shWide:
    if sh == shWide and not focusRead:
      onBar(0, true):
        row([-1, 320, 0, 0, 0]):
          row:
            discard icon(nfFire, (if flatLook(): accentColor() else: barInk), 1.4)
            label(AppName, 1.25, bold = true, color = barInk)
            label("Hacker News reader", 0.85, color = mixColor(titleColors(true).bg, barInk, 0.7))
          discard searchBox(topSearch, "Search or paste an HN link")
          if toolButton(nfRefresh, "Refresh (R)", size = 1.2):
            if isPublic(dest): startFeed(dest, 0, poRefresh)
          if toolButton(nfCog, "Settings", size = 1.2): push(Entry(kind: dkSettings))
          accountButton()
      if topSearch.len > 0 and keyHit(KeyEnter):
        sText = topSearch
        topSearch = ""
        submitSearch(sText)
    if focusRead and current().kind == dkThread:
      underCard(detailPage(false))
    elif sh == shWide:
      row([sideWidth(), -1]):
        col:
          block:
            # (the column's face: Gloss's side menu is drawn for its charcoal; the window's elsewhere)
            let (sx, _) = layoutOrigin()
            sideMenuBack(rect(sx - dp(8), layoutY() - dp(4), layoutWidth() + dp(12), remainingH() + dp(8)))
          sideMenuHeader("FEEDS")
          for d in PublicFeeds:
            if sideMenuItem(DestNames[d], DestGlyphs[d], selected = dest == d): goTo(d)
          sideMenuHeader("LIBRARY")
          if sideMenuItem("Saved for later", nfBookmark, detail = (if st.saved.len > 0: $st.saved.len else: ""),
                          selected = dest == dSaved): goTo(dSaved)
          if sideMenuItem("History", nfHistory, selected = dest == dHistory): goTo(dHistory)
          if sideMenuItem("Hidden stories", nfEyeSlash, selected = dest == dHidden): goTo(dHidden)
          if sideMenuItem("Search", nfSearch, selected = dest == dSearch): goTo(dSearch)
          if sideMenuItem("More", nfEllipsisH, selected = dest == dMore): goTo(dMore)
        col:
          if current().kind == dkNone and dest != dMore: underCard(listPage(false, wide = true))
          else: panes(false)
    else:
      row([64, -1]):
        col:
          const railDests = [dFront, dLatest, dBest, dAsk, dShow, dJobs, dSaved, dSearch, dMore]
          const railNames = ["Front", "Latest", "Best", "Ask", "Show", "Jobs", "Saved", "Search", "More"]
          var glyphs: array[railDests.len, string]
          for i, d in railDests: glyphs[i] = DestGlyphs[d]
          var at = railDests.find(dest)
          if at < 0: at = railDests.high
          let before = at
          if navRail(railNames, at, glyphs, w = 64) and at != before: goTo(railDests[at])
        col:
          if current().kind == dkNone and dest != dMore: underCard(listPage(true, wide = true))
          else: panes(true)
  spot("pages")
  edgeBack()
  accountSheets()
  textSheets()
  accountMenu()
  accountMoment()
  if snackbar() and undoWork != nil:
    undoWork()
    undoWork = nil
  keys()
  # the state, written a moment after its last change
  if dirty and ui.now - dirtyAt >= 800 and (saveJob == nil or saveJob.ended): saveNow(false)
  spot("tail")

# ---- start ----------------------------------------------------------------------------------------

proc backgroundCheck() {.nimcall, gcsafe.} =
  ## What the system runs while Jamra is closed: no window here, only the store, the network and
  ## a notification.
  {.cast(gcsafe).}:
    try:
      let path = getEnv("JAMRA_DATABASE", dataDir(AppName) / "reader.sqlite3")
      var s = initState()
      block:
        let d = openStore(path)
        discard d.loadState(s)
        d.close()
      if not s.prefs.notifyNews: return
      for n in check(path, loadSecret(AppName, "hn-user")):
        discard notify(n.title, n.body, app = AppName, tag = n.tag)
    except CatchableError: discard

proc start() =
  pictureBudget = min(pictureBudget, 32 shl 20)   # (previews' pictures: 32 MB of them at most, not the kit's 96)
  startLog()
  let fx = getEnv("JAMRA_FIXTURES")
  if fx.len > 0:
    useFixtures(fx)
    if getEnv("JAMRA_FAKE_RELAY") == "1":
      # (a test's: the web view asked for as on Android, through the system's relay, answered by nothing)
      useSystemWebView = true
      systemRelays.call = proc (name, arg: string): string {.gcsafe, nimcall.} =
        if name == "web.info": "A page\t40\t1\t1\t0\thttps://a.example/" else: ""
  try:
    let d = openStore(dbPath)
    stateError = d.loadState(st)
    for id in d.loadWatch.followed.keys: followed.incl id
    d.close()
  except CatchableError as e:
    stateError = "The store could not be opened: " & e.msg
  st.prefs.normalize()
  session = Session(user: loadSecret(AppName, "hn-user"), cookie: loadSecret(AppName, "hn-session"))
  if fx.len > 0:
    # (on recorded data there is no site to sign in to: a member for the pictures, and a moment)
    let who = getEnv("JAMRA_FIXTURE_MEMBER")
    for v in getEnv("JAMRA_FIXTURE_VOTED").split(','):      # (a test's: items shown as voted up)
      if v.len > 0: st.voted.incl parseInt(v)
    if who.len > 0: session = Session(user: who, cookie: "recorded")
    let m = getEnv("JAMRA_FIXTURE_MOMENT")
    if m.len > 0: moment = (parseInt(m), -1, (if who.len > 0: who else: "wren"))
  # an item or a profile to open, given as the first argument
  let args = appArguments()
  if args.len > 0:
    let h = parseHnLink(args[0])
    if h.kind == lkItem: openItem(h.id)
    elif h.kind == lkUser: openUser(h.user)
    else:
      try: openItem(parseInt(args[0]))
      except ValueError: discard

onBackgroundCheck(backgroundCheck)        # (a process started for a check runs only this far)
setLook(lookHarmony)
systemColors = false                       # (light, dark and the accent are Jamra's settings, not the kit's)
autoFocus = false
start()
scheduleBackgroundCheck(if st.prefs.notifyNews: 30 else: 0)
# (the app's own frame loop, with no `captionBar`: a flat app has no title bar of the kit's on a
# phone or a tablet -- the page starts under the system's status bar; a desktop keeps its own)
openApp(AppName, 1440, 940, version = AppVersion, id = "net.foxoman.jamra")
when defined(wasm):
  # (a web page runs the frames itself: one of them at a time, none in a loop of the program's)
  webFrames(proc () =
    if beginFrame():
      if not stoppedScreen(): frame()
      endFrame()
      appFrameDone()
    if not appRunning(): closeApp())
else:
  while beginFrame():
    if not stoppedScreen(): frame()
    endFrame()
    appFrameDone()
  closeApp()
  when defined(jamraCount): spotReport()
  if dirty: saveNow(true)
