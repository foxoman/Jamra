## What Jamra keeps on the device, in one SQLite file:
##
## - the reader's own state (`ReaderState`: preferences, saved, read and hidden stories, folded
##   replies, reading places, mute rules, recent searches, the list of downloads) as versioned
##   JSON, which is also the backup the reader can copy out and paste back;
## - what the two APIs answered (`cache`), by kind and key with the time it came;
## - which cached items a downloaded discussion holds (`pins`), so cleaning never takes them.
##
## A `Db` is one connection for one thread: every proc here takes the connection of the thread
## that calls it (`openStore`).

import std/[json, tables, sets, strutils, algorithm, os]
import retroui/db
import model
export db.Db, db.close, db.DbError

const
  StateVersion* = 1
  FreshFeed* = 60
  FreshItem* = 120
  FreshUser* = 900
  FreshSearch* = 300
  FreshPreview* = 7 * 86400
  MetaLimit* = 256           ## searches and profiles kept (the newest)
  MaxRecent* = 20
  AccentNames* = ["Amber", "Rust", "Moss", "Teal", "Indigo", "Plum"]
  AccentHex* = ["#C4501B", "#A8402D", "#4F7A3A", "#1F7A78", "#3F51B5", "#8E4585"]

type
  Head* = object
    ## A story's headline as it was last seen: what the library's lists show with no network.
    title*, by*, url*: string
    time*: int64
    score*, comments*: int
    kind*: ItemKind
  Download* = object
    at*: int64
    items*: int
  Prefs* = object
    appearance*: int         ## 0 the system's, 1 light, 2 dark, 3 custom (`background`)
    accent*: string          ## one of `AccentNames`, or "#rrggbb"
    background*: string      ## "#rrggbb": the window's color when the appearance is custom
    textSize*: int           ## the reading text, percent (80 .. 160)
    lineSpacing*: int        ## percent (110 .. 190)
    compactRows*: bool
    readFont*: int           ## the reading text's face: 0 sans, 1 serif, 2 monospaced
    trueBlack*: bool         ## a dark appearance on black (an OLED screen)
    nightFrom*, nightTo*: int  ## dark between these hours (0 .. 23) when the appearance is the system's; equal: off
    language*: int           ## 0 the system's, 1 English, 2 Arabic
    notifyNews*: bool        ## a notification for replies to you and for the stories you follow
    listWidth*: int          ## the story list's width beside a discussion (design pixels)
    darkPages*: bool         ## web pages shown dark while Jamra is dark
    linkPreviews*: bool      ## a card for the links in a reply: each site is asked for its title and picture
    openLinks*: int          ## 0 in Jamra (a page of the system's web view), 1 in the browser
    look*: int               ## how the controls are drawn: 0 Harmony (flat), 1 Glass, 2 Gloss, 3 Web, 4 Windows 11's
    pointing*: int           ## a desktop's screen: 0 as the system says, 1 fingers (drags scroll), 2 a mouse
    cacheTarget*: int        ## item records kept (100 .. 100000)
  ReaderState* = object
    prefs*: Prefs
    saved*: seq[int]                       ## newest first
    readAt*: OrderedTable[int, int64]      ## story -> when it was last opened (History)
    unread*: HashSet[int]                  ## opened, then marked unread: in History, not read
    voted*: HashSet[int]                   ## voted up from Jamra
    readComments*: Table[int, int]         ## story -> how many comments it had when it was last read
    hidden*: seq[int]                      ## newest first
    folded*: HashSet[int]                  ## replies folded
    seenMax*: Table[int, int]              ## story -> the newest reply's id at the last visit
    place*: Table[int, int]                ## story -> the reply at the top when it was left
    muteDomains*, muteAuthors*, muteWords*: seq[string]
    recent*: seq[string]
    downloads*: OrderedTable[int, Download]
    heads*: Table[int, Head]

proc defaultPrefs*(): Prefs =
  Prefs(appearance: 0, accent: "Amber", background: "#F4F2EE", textSize: 100, lineSpacing: 150, compactRows: false, linkPreviews: true, darkPages: true,
        notifyNews: true, listWidth: 350,
        openLinks: (when defined(android) or defined(ios): 0 else: 1),
        cacheTarget: 5000)

proc validHex*(h: string): bool =
  ## "#rrggbb".
  if h.len != 7 or h[0] != '#': return false
  for c in h[1 .. ^1]:
    if c notin HexDigits: return false
  true

proc normalize*(p: var Prefs) =
  p.appearance = clamp(p.appearance, 0, 3)
  p.openLinks = clamp(p.openLinks, 0, 1)
  p.pointing = clamp(p.pointing, 0, 2)
  p.look = clamp(p.look, 0, 4)
  p.readFont = clamp(p.readFont, 0, 2)
  p.nightFrom = clamp(p.nightFrom, 0, 23)
  p.nightTo = clamp(p.nightTo, 0, 23)
  p.language = clamp(p.language, 0, 2)
  p.listWidth = clamp(p.listWidth, 240, 620)
  if not validHex(p.background): p.background = "#F4F2EE"
  p.textSize = clamp(p.textSize, 80, 160)
  p.lineSpacing = clamp(p.lineSpacing, 110, 190)
  p.cacheTarget = clamp(p.cacheTarget, 100, 100_000)
  if p.accent notin AccentNames:
    if not validHex(p.accent): p.accent = "Amber"

proc initState*(): ReaderState =
  result.prefs = defaultPrefs()

proc accentHex*(p: Prefs): string =
  let i = AccentNames.find(p.accent)
  if i >= 0: AccentHex[i] else: p.accent

# ---- the state's changes ------------------------------------------------------------------------

proc headOf*(it: Item): Head =
  Head(title: it.title, by: it.by, url: it.url, time: it.time, score: it.score,
       comments: it.descendants, kind: it.kind)

proc itemOf*(id: int; h: Head): Item =
  Item(id: id, title: h.title, by: h.by, url: h.url, time: h.time, score: h.score,
       descendants: h.comments, kind: h.kind)

proc remember*(s: var ReaderState; it: Item) =
  if it.id > 0 and it.title.len > 0: s.heads[it.id] = headOf(it)

proc isSaved*(s: ReaderState; id: int): bool = id in s.saved
proc isHidden*(s: ReaderState; id: int): bool = id in s.hidden
proc isRead*(s: ReaderState; id: int): bool = id in s.readAt and id notin s.unread

proc setSaved*(s: var ReaderState; it: Item; on: bool; at = 0) =
  ## Saved or not; `at`: where in the list it goes back (Undo keeps a bookmark's place).
  let i = s.saved.find(it.id)
  if on:
    if i < 0:
      s.saved.insert(it.id, clamp(at, 0, s.saved.len))
      s.remember(it)
  elif i >= 0: s.saved.delete(i)

proc setHidden*(s: var ReaderState; it: Item; on: bool) =
  let i = s.hidden.find(it.id)
  if on:
    if i < 0:
      s.hidden.insert(it.id, 0)
      s.remember(it)
  elif i >= 0: s.hidden.delete(i)

proc markRead*(s: var ReaderState; it: Item; now: int64) =
  s.readAt.del(it.id)        # (so it comes last: the newest in History)
  s.readAt[it.id] = now
  s.unread.excl it.id
  if it.kind != ikComment: s.readComments[it.id] = it.descendants
  s.remember(it)

proc newComments*(s: ReaderState; it: Item): int =
  ## The comments a story got since it was last read (0: none, or not read).
  if it.id in s.readComments and s.isRead(it.id): max(0, it.descendants - s.readComments[it.id]) else: 0

proc markAllRead*(s: var ReaderState; items: openArray[Item]; now: int64): seq[int] =
  ## Marks each of `items` read; the ids that were not read before (for Undo).
  for it in items:
    if not s.isRead(it.id):
      result.add it.id
      let wasOpened = it.id in s.readAt
      if not wasOpened: s.readAt[it.id] = now
      s.unread.excl it.id
      if it.kind != ikComment: s.readComments[it.id] = it.descendants
      s.remember(it)

proc unmarkRead*(s: var ReaderState; ids: openArray[int]; at: int64) =
  ## Undoes `markAllRead`: those marked then (their time `at`) are as if never opened, the ones
  ## opened before are unread again.
  for id in ids:
    if id in s.readAt and s.readAt[id] == at:
      s.readAt.del id
      s.readComments.del id
    else: s.unread.incl id

proc markUnread*(s: var ReaderState; id: int) =
  ## Unread again; its visit stays in History.
  if id in s.readAt: s.unread.incl id

proc addRecent*(s: var ReaderState; q: string) =
  let t = q.strip
  if t.len == 0: return
  let i = s.recent.find(t)
  if i >= 0: s.recent.delete(i)
  s.recent.insert(t, 0)
  if s.recent.len > MaxRecent: s.recent.setLen(MaxRecent)

proc history*(s: ReaderState): seq[int] =
  ## The stories opened, the latest first.
  for id in s.readAt.keys: result.add id
  result.reverse()

proc cleanRule*(kind: int; typed: string): string =
  ## A mute rule as it is kept: a domain from a pasted link (0), a name without its @ (1), a
  ## title's word in lower case (2). "" when it is none.
  var t = typed.strip
  if t.len == 0: return ""
  case kind
  of 0:
    if "://" in t: t = domainOf(t)
    t = t.toLowerAscii.strip(chars = {'.', '/', ' '})
    if t.startsWith("www."): t = t[4 .. ^1]
    if '.' notin t or ' ' in t or '/' in t: return ""
    t
  of 1:
    if t[0] == '@': t = t[1 .. ^1]
    if validUser(t): t else: ""
  else: t.toLowerAscii

proc muted*(s: ReaderState; it: Item): bool =
  ## The mute rules hide `it` from feeds and search results.
  if s.muteAuthors.len > 0 and it.by.len > 0:
    for a in s.muteAuthors:
      if cmpIgnoreCase(a, it.by) == 0: return true
  if s.muteDomains.len > 0:
    let d = domainOf(it.url)
    if d.len > 0:
      for m in s.muteDomains:
        if sameOrSub(d, m): return true
  if s.muteWords.len > 0 and it.title.len > 0:
    let low = it.title.toLowerAscii
    for w in s.muteWords:
      if w.len > 0 and w in low: return true
  false

proc shownIn*(s: ReaderState; it: Item): bool =
  ## A public feed shows `it`: not hidden, not muted.
  not s.isHidden(it.id) and not s.muted(it)

proc clearHistory*(s: var ReaderState) =
  ## Read marks, reading places, the replies seen and the recent searches.
  s.readAt.clear()
  s.readComments.clear()
  s.unread.clear()
  s.seenMax.clear()
  s.place.clear()
  s.recent.setLen(0)

proc trim*(s: var ReaderState) =
  ## Keeps the state small: the oldest of what only grows is let go.
  const most = 5000
  if s.readAt.len > most:
    var drop = s.readAt.len - most
    var gone: seq[int]
    for id in s.readAt.keys:
      if drop == 0: break
      gone.add id
      dec drop
    for id in gone:
      s.readAt.del id
      s.readComments.del id
      s.unread.excl id
      s.seenMax.del id
      s.place.del id
  if s.hidden.len > most: s.hidden.setLen(most)
  if s.folded.len > 4 * most: s.folded.clear()
  # a headline is kept while a list can show it
  if s.heads.len > s.saved.len + s.hidden.len + s.readAt.len + s.downloads.len + 64:
    var keep = initHashSet[int]()
    for id in s.saved: keep.incl id
    for id in s.hidden: keep.incl id
    for id in s.readAt.keys: keep.incl id
    for id in s.downloads.keys: keep.incl id
    var gone: seq[int]
    for id in s.heads.keys:
      if id notin keep: gone.add id
    for id in gone: s.heads.del id

# ---- the state as JSON --------------------------------------------------------------------------

proc toJson*(s: ReaderState): JsonNode =
  result = newJObject()
  result["app"] = %"jamra"
  result["version"] = %StateVersion
  result["prefs"] = %*{"appearance": s.prefs.appearance, "accent": s.prefs.accent,
                       "background": s.prefs.background,
                       "textSize": s.prefs.textSize, "lineSpacing": s.prefs.lineSpacing,
                       "compactRows": s.prefs.compactRows, "linkPreviews": s.prefs.linkPreviews, "darkPages": s.prefs.darkPages,
                       "readFont": s.prefs.readFont, "trueBlack": s.prefs.trueBlack, "nightFrom": s.prefs.nightFrom,
                       "nightTo": s.prefs.nightTo, "language": s.prefs.language, "notifyNews": s.prefs.notifyNews,
                       "listWidth": s.prefs.listWidth, "openLinks": s.prefs.openLinks, "pointing": s.prefs.pointing, "look": s.prefs.look, "cacheTarget": s.prefs.cacheTarget}
  result["saved"] = %s.saved
  var r = newJArray()
  for id, at in s.readAt: r.add %[%id, %at]
  result["read"] = r
  var u = newJArray()
  for id in s.unread: u.add %id
  result["unread"] = u
  var rc = newJObject()
  for k, v in s.readComments: rc[$k] = %v
  result["readComments"] = rc
  var vt = newJArray()
  for id in s.voted: vt.add %id
  result["voted"] = vt
  result["hidden"] = %s.hidden
  var f = newJArray()
  for id in s.folded: f.add %id
  result["folded"] = f
  var sm = newJObject()
  for k, v in s.seenMax: sm[$k] = %v
  result["seen"] = sm
  var pl = newJObject()
  for k, v in s.place: pl[$k] = %v
  result["place"] = pl
  result["muteDomains"] = %s.muteDomains
  result["muteAuthors"] = %s.muteAuthors
  result["muteWords"] = %s.muteWords
  result["recent"] = %s.recent
  var d = newJObject()
  for k, v in s.downloads: d[$k] = %*{"at": v.at, "items": v.items}
  result["downloads"] = d
  var h = newJObject()
  for k, v in s.heads:
    h[$k] = %*{"t": v.title, "b": v.by, "u": v.url, "at": v.time, "s": v.score, "c": v.comments,
               "k": ord(v.kind)}
  result["heads"] = h

proc jint(n: JsonNode; d = 0): int =
  if n != nil and n.kind == JInt: int(n.num) else: d

proc jstr(n: JsonNode): string =
  if n != nil and n.kind == JString: n.str else: ""

proc jints(n: JsonNode): seq[int] =
  if n != nil and n.kind == JArray:
    for e in n:
      if e.kind == JInt and e.num > 0: result.add int(e.num)

proc jstrs(n: JsonNode): seq[string] =
  if n != nil and n.kind == JArray:
    for e in n:
      if e.kind == JString and e.str.len > 0 and e.str.len <= 256: result.add e.str

proc dedup(a: seq[int]): seq[int] =
  var seen = initHashSet[int]()
  for x in a:
    if not seen.containsOrIncl(x): result.add x

proc stateFromJson*(text: string; s: var ReaderState; downloads = true): string =
  ## Reads a state (or a backup) into `s`: "" when it was read, else why not. `s` is untouched
  ## when it fails. `downloads = false`: a backup's claims of downloads are not taken.
  var n: JsonNode
  try: n = parseJson(text)
  except CatchableError: return "This is not JSON."
  if n.kind != JObject: return "This is not a backup of reading data."
  if n{"app"}.jstr != "jamra": return "This is not a backup of Jamra's reading data."
  let v = n{"version"}.jint(-1)
  if v < 1: return "This backup has no version."
  if v > StateVersion: return "This backup is from a newer version of Jamra (" & $v & ")."
  var r = initState()
  let p = n{"prefs"}
  if p != nil and p.kind == JObject:
    r.prefs.appearance = p{"appearance"}.jint(0)
    r.prefs.accent = p{"accent"}.jstr
    r.prefs.background = p{"background"}.jstr
    r.prefs.textSize = p{"textSize"}.jint(100)
    r.prefs.lineSpacing = p{"lineSpacing"}.jint(150)
    r.prefs.compactRows = p{"compactRows"} != nil and p["compactRows"].kind == JBool and
                          p["compactRows"].bval
    r.prefs.cacheTarget = p{"cacheTarget"}.jint(5000)
    r.prefs.linkPreviews = p{"linkPreviews"} == nil or p["linkPreviews"].kind != JBool or p["linkPreviews"].bval
    r.prefs.openLinks = p{"openLinks"}.jint(defaultPrefs().openLinks)
    r.prefs.pointing = p{"pointing"}.jint(0)
    r.prefs.look = p{"look"}.jint(0)
    r.prefs.readFont = p{"readFont"}.jint(0)
    r.prefs.darkPages = p{"darkPages"} == nil or p["darkPages"].kind != JBool or p["darkPages"].bval
    r.prefs.trueBlack = p{"trueBlack"} != nil and p["trueBlack"].kind == JBool and p["trueBlack"].bval
    r.prefs.nightFrom = p{"nightFrom"}.jint(0)
    r.prefs.nightTo = p{"nightTo"}.jint(0)
    r.prefs.language = p{"language"}.jint(0)
    r.prefs.notifyNews = p{"notifyNews"} == nil or p["notifyNews"].kind != JBool or p["notifyNews"].bval
    r.prefs.listWidth = p{"listWidth"}.jint(350)
  r.prefs.normalize()
  r.saved = dedup(n{"saved"}.jints)
  let rd = n{"read"}
  if rd != nil and rd.kind == JArray:
    for e in rd:
      if e.kind == JArray and e.len == 2 and e[0].kind == JInt and e[1].kind == JInt and e[0].num > 0:
        r.readAt[int(e[0].num)] = e[1].num
  for id in n{"unread"}.jints:
    if id in r.readAt: r.unread.incl id
  let rc = n{"readComments"}
  if rc != nil and rc.kind == JObject:
    for k, val in rc:
      try:
        if parseInt(k) in r.readAt: r.readComments[parseInt(k)] = val.jint
      except ValueError: discard
  for id in n{"voted"}.jints: r.voted.incl id
  r.hidden = dedup(n{"hidden"}.jints)
  for id in n{"folded"}.jints: r.folded.incl id
  let sm = n{"seen"}
  if sm != nil and sm.kind == JObject:
    for k, val in sm:
      try: r.seenMax[parseInt(k)] = val.jint
      except ValueError: discard
  let pl = n{"place"}
  if pl != nil and pl.kind == JObject:
    for k, val in pl:
      try: r.place[parseInt(k)] = val.jint
      except ValueError: discard
  for d in n{"muteDomains"}.jstrs:
    let c = cleanRule(0, d)
    if c.len > 0 and c notin r.muteDomains: r.muteDomains.add c
  for d in n{"muteAuthors"}.jstrs:
    let c = cleanRule(1, d)
    if c.len > 0 and c notin r.muteAuthors: r.muteAuthors.add c
  for d in n{"muteWords"}.jstrs:
    let c = cleanRule(2, d)
    if c.len > 0 and c notin r.muteWords: r.muteWords.add c
  r.recent = n{"recent"}.jstrs
  if r.recent.len > MaxRecent: r.recent.setLen(MaxRecent)
  if downloads:
    let d = n{"downloads"}
    if d != nil and d.kind == JObject:
      for k, val in d:
        try: r.downloads[parseInt(k)] = Download(at: val{"at"}.jint, items: val{"items"}.jint)
        except ValueError: discard
  let h = n{"heads"}
  if h != nil and h.kind == JObject:
    for k, val in h:
      if val.kind != JObject: continue
      try:
        let kd = val{"k"}.jint
        r.heads[parseInt(k)] = Head(title: val{"t"}.jstr, by: val{"b"}.jstr, url: val{"u"}.jstr,
                                    time: val{"at"}.jint, score: val{"s"}.jint, comments: val{"c"}.jint,
                                    kind: (if kd in 0 .. ord(high(ItemKind)): ItemKind(kd) else: ikStory))
      except ValueError: discard
  s = r
  ""

# ---- the database -------------------------------------------------------------------------------

const Schema = """
CREATE TABLE IF NOT EXISTS cache(
  ns TEXT NOT NULL, key TEXT NOT NULL, body TEXT NOT NULL, at INTEGER NOT NULL,
  PRIMARY KEY(ns, key)) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS cache_at ON cache(ns, at);
CREATE TABLE IF NOT EXISTS pins(root INTEGER NOT NULL, id INTEGER NOT NULL, PRIMARY KEY(root, id)) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS pins_id ON pins(id);
CREATE TABLE IF NOT EXISTS state(k TEXT PRIMARY KEY, body TEXT NOT NULL) WITHOUT ROWID;
"""

proc openStore*(path: string): Db =
  ## This thread's connection to the store at `path` (made when it is not there).
  let dir = path.parentDir
  if dir.len > 0: createDir(dir)
  result = openDb(path)
  result.execScript "PRAGMA journal_mode=WAL; PRAGMA busy_timeout=4000;"
  if result.userVersion < 1:
    result.execScript Schema
    result.userVersion = 1

type Cached* = object
  found*: bool
  body*: string
  at*: int64

proc cacheGet*(d: Db; ns, key: string): Cached =
  for r in d.rows("SELECT body, at FROM cache WHERE ns = ? AND key = ?", ns, key):
    return Cached(found: true, body: r[0].str, at: r[1].num)

proc cachePut*(d: Db; ns, key, body: string; at: int64) =
  d.exec("INSERT OR REPLACE INTO cache(ns, key, body, at) VALUES(?, ?, ?, ?)", ns, key, body, at)

proc loadState*(d: Db; s: var ReaderState): string =
  ## The state kept in the store ("" read, or there was none yet; else why it could not be read).
  for r in d.rows("SELECT body FROM state WHERE k = 'reader'"):
    return stateFromJson(r[0].str, s)
  ""

proc getNote*(d: Db; k: string): string =
  ## A small text kept beside the state under `k` ("" none): what the background check keeps.
  for r in d.rows("SELECT body FROM state WHERE k = ?", k): return r[0].str

proc putNote*(d: Db; k, body: string) =
  d.exec("INSERT OR REPLACE INTO state(k, body) VALUES(?, ?)", k, body)

proc saveState*(d: Db; json: string) =
  d.exec("INSERT OR REPLACE INTO state(k, body) VALUES('reader', ?)", json)

proc pinDownload*(d: Db; root: int; ids: openArray[int]): int =
  ## Marks `ids` as the downloaded discussion `root` and counts those whose content is really in
  ## the store.
  d.transaction:
    d.exec("DELETE FROM pins WHERE root = ?", root)
    for id in ids: d.exec("INSERT OR IGNORE INTO pins(root, id) VALUES(?, ?)", root, id)
  int(d.value("""SELECT count(*) FROM pins p JOIN cache c ON c.ns = 'item' AND c.key = CAST(p.id AS TEXT)
                 WHERE p.root = ? AND c.body <> 'null'""", root).num)

proc verifyDownload*(d: Db; root: int): tuple[pinned, present: int] =
  result.pinned = int(d.value("SELECT count(*) FROM pins WHERE root = ?", root).num)
  result.present = int(d.value("""SELECT count(*) FROM pins p JOIN cache c ON c.ns = 'item'
      AND c.key = CAST(p.id AS TEXT) WHERE p.root = ? AND c.body <> 'null'""", root).num)

proc releaseDownload*(d: Db; root: int) =
  d.exec("DELETE FROM pins WHERE root = ?", root)

proc prune*(d: Db; target: int; saved: openArray[int]) =
  ## Lets the oldest item records go past `target`, never a saved story's own nor one a download
  ## holds; searches and profiles past the newest `MetaLimit`.
  d.transaction:
    d.exec("CREATE TEMP TABLE IF NOT EXISTS keep(id TEXT PRIMARY KEY)")
    d.exec("DELETE FROM keep")
    for id in saved: d.exec("INSERT OR IGNORE INTO keep(id) VALUES(?)", $id)
    d.exec("INSERT OR IGNORE INTO keep(id) SELECT CAST(id AS TEXT) FROM pins")
    let n = int(d.value("SELECT count(*) FROM cache WHERE ns = 'item'").num)
    if n > target:
      d.exec("""DELETE FROM cache WHERE ns = 'item' AND key IN (
                  SELECT key FROM cache WHERE ns = 'item' AND key NOT IN (SELECT id FROM keep)
                  ORDER BY at LIMIT ?)""", n - target)
    d.exec("""DELETE FROM cache WHERE ns IN ('user', 'search', 'preview')
              AND (ns, key) NOT IN (SELECT ns, key FROM cache WHERE ns IN ('user', 'search', 'preview')
                                    ORDER BY at DESC LIMIT ?)""", MetaLimit)

type StorageUse* = object
  bytes*: int64
  items*, downloads*: int

proc storageUse*(d: Db): StorageUse =
  result.bytes = d.value("SELECT coalesce(sum(length(CAST(body AS BLOB)) + length(key)), 0) FROM cache").num
  result.items = int(d.value("SELECT count(*) FROM cache WHERE ns = 'item'").num)
  result.downloads = int(d.value("SELECT count(DISTINCT root) FROM pins").num)

proc cleanTemporary*(d: Db; saved: openArray[int]) =
  ## Unpinned stories and comments, cached searches and profiles. Saved stories' own records,
  ## downloads and the feed lists stay.
  d.transaction:
    d.exec("CREATE TEMP TABLE IF NOT EXISTS keep(id TEXT PRIMARY KEY)")
    d.exec("DELETE FROM keep")
    for id in saved: d.exec("INSERT OR IGNORE INTO keep(id) VALUES(?)", $id)
    d.exec("INSERT OR IGNORE INTO keep(id) SELECT CAST(id AS TEXT) FROM pins")
    d.exec("DELETE FROM cache WHERE ns = 'item' AND key NOT IN (SELECT id FROM keep)")
    d.exec("DELETE FROM cache WHERE ns IN ('user', 'search', 'preview')")

proc clearContent*(d: Db) =
  ## Everything cached, the downloads too.
  d.transaction:
    d.exec("DELETE FROM cache")
    d.exec("DELETE FROM pins")

proc sizeText*(bytes: int64): string =
  if bytes < 1024: $bytes & " bytes"
  elif bytes < 1024 * 1024: formatFloat(bytes.float / 1024, ffDecimal, 1) & " KiB"
  else: formatFloat(bytes.float / (1024 * 1024), ffDecimal, 1) & " MiB"
