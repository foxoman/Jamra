## Jamra's models: Hacker News items, users and search hits read tolerantly from the two public
## APIs, the links of Hacker News itself, and the small texts a reader shows (a domain, an age).
##
## Nothing here draws or waits: every proc is plain data in, plain data out.

import std/[json, strutils, uri, times]

type
  ItemKind* = enum ikStory, ikComment, ikJob, ikPoll, ikPollOpt, ikUnknown
  Item* = object
    id*: int
    kind*: ItemKind
    by*, title*, url*, text*: string
    time*: int64
    score*, descendants*, parent*, poll*: int
    kids*, parts*: seq[int]
    deleted*, dead*: bool
    storyId*: int            ## (a search hit that is a comment: the story it is under)
  User* = object
    id*, about*: string
    created*: int64
    karma*: int
    submitted*: seq[int]
  FeedKind* = enum fkTop, fkNew, fkBest, fkAsk, fkShow, fkJobs
  LinkKind* = enum lkNone, lkItem, lkUser
  HnLink* = object
    kind*: LinkKind
    id*: int
    user*: string
  SearchKind* = enum skStories, skComments, skAsk, skShow, skPolls
  SearchQuery* = object
    text*: string
    kind*: SearchKind
    byDate*: bool
    author*: string
    story*: int              ## (only this discussion's comments; 0 any)
    minPoints*, minComments*: int
    sinceDays*: int          ## (0 any time)
    fromTime*, toTime*: int64   ## (a range of dates, UTC seconds; 0 open)

const
  HnBase* = "https://news.ycombinator.com/"
  ApiBase* = "https://hacker-news.firebaseio.com/v0/"
  SearchBase* = "https://hn.algolia.com/api/v1/"
  FeedNames*: array[FeedKind, string] = ["Front page", "Latest", "Best", "Ask HN", "Show HN", "Jobs"]
  FeedPaths: array[FeedKind, string] = ["topstories", "newstories", "beststories", "askstories",
                                        "showstories", "jobstories"]
  MaxSearchText* = 256

proc feedUrl*(k: FeedKind): string = ApiBase & FeedPaths[k] & ".json"
proc feedKey*(k: FeedKind): string = FeedPaths[k]
proc itemUrl*(id: int): string = ApiBase & "item/" & $id & ".json"
proc userUrl*(name: string): string = ApiBase & "user/" & encodeUrl(name, usePlus = false) & ".json"
proc hnItemLink*(id: int): string = HnBase & "item?id=" & $id
proc hnUserLink*(name: string): string = HnBase & "user?id=" & encodeUrl(name, usePlus = false)

proc validUser*(s: string): bool =
  ## A Hacker News name: 2 to 15 letters, digits, - and _.
  if s.len < 2 or s.len > 15: return false
  for c in s:
    if c notin {'a'..'z', 'A'..'Z', '0'..'9', '-', '_'}: return false
  true

proc getI(n: JsonNode; key: string): int64 =
  let v = n{key}
  if v == nil: return 0
  case v.kind
  of JInt: v.num
  of JFloat: int64(v.fnum)
  of JString:
    try: parseBiggestInt(v.str) except ValueError: 0
  else: 0

proc getS(n: JsonNode; key: string): string =
  let v = n{key}
  if v != nil and v.kind == JString: v.str else: ""

proc getB(n: JsonNode; key: string): bool =
  let v = n{key}
  v != nil and v.kind == JBool and v.bval

proc ints(n: JsonNode; key: string): seq[int] =
  let v = n{key}
  if v != nil and v.kind == JArray:
    for e in v:
      if e.kind == JInt and e.num > 0: result.add int(e.num)

proc kindOf(s: string): ItemKind =
  case s
  of "story": ikStory
  of "comment": ikComment
  of "job": ikJob
  of "poll": ikPoll
  of "pollopt": ikPollOpt
  else: ikUnknown

proc toItem*(n: JsonNode): Item =
  ## An item of the official API. Fields that are missing or of another type are left empty.
  if n == nil or n.kind != JObject: return
  result.id = int(n.getI("id"))
  result.kind = kindOf(n.getS("type"))
  result.by = n.getS("by")
  result.title = n.getS("title")
  result.url = n.getS("url")
  result.text = n.getS("text")
  result.time = n.getI("time")
  result.score = int(n.getI("score"))
  result.descendants = int(n.getI("descendants"))
  result.parent = int(n.getI("parent"))
  result.poll = int(n.getI("poll"))
  result.kids = n.ints("kids")
  result.parts = n.ints("parts")
  result.deleted = n.getB("deleted")
  result.dead = n.getB("dead")

type ParsedItem* = object
  ok*: bool        ## the body was JSON we could read
  gone*: bool      ## the API said `null`: there is no such item
  item*: Item

proc parseItem*(body: string; wanted: int): ParsedItem =
  ## An item's body. One whose id is not the one asked for is refused.
  let t = body.strip
  if t == "null":
    return ParsedItem(ok: true, gone: true)
  try:
    let n = parseJson(t)
    if n.kind != JObject: return
    let it = toItem(n)
    if it.id != wanted: return
    result = ParsedItem(ok: true, item: it)
  except CatchableError:
    discard

proc parseIds*(body: string): tuple[ok: bool, ids: seq[int]] =
  try:
    let n = parseJson(body)
    if n.kind != JArray: return
    result.ok = true
    for e in n:
      if e.kind == JInt and e.num > 0: result.ids.add int(e.num)
  except CatchableError:
    discard

proc parseUser*(body, wanted: string): tuple[ok, gone: bool, user: User] =
  let t = body.strip
  if t == "null": return (true, true, User())
  try:
    let n = parseJson(t)
    if n.kind != JObject: return
    var u = User(id: n.getS("id"), about: n.getS("about"), created: n.getI("created"),
                 karma: int(n.getI("karma")), submitted: n.ints("submitted"))
    if cmpIgnoreCase(u.id, wanted) != 0: return
    result = (true, false, u)
  except CatchableError:
    discard

# ---- search (Algolia) ---------------------------------------------------------------------------

proc searchUrl*(q: SearchQuery; page = 0; now = 0'i64): string =
  ## The Algolia request for `q`. `now`: the time "since" counts back from (0: this moment).
  var tags: seq[string]
  case q.kind
  of skStories: tags.add "story"
  of skComments: tags.add "comment"
  of skAsk: tags.add "ask_hn"
  of skShow: tags.add "show_hn"
  of skPolls: tags.add "poll"
  if q.author.len > 0: tags.add "author_" & q.author
  if q.story > 0: tags.add "story_" & $q.story
  var nums: seq[string]
  if q.minPoints > 0: nums.add "points>=" & $q.minPoints
  if q.minComments > 0: nums.add "num_comments>=" & $q.minComments
  if q.sinceDays > 0:
    let t = (if now > 0: now else: getTime().toUnix) - int64(q.sinceDays) * 86400
    nums.add "created_at_i>=" & $t
  if q.fromTime > 0: nums.add "created_at_i>=" & $q.fromTime
  if q.toTime > 0: nums.add "created_at_i<=" & $q.toTime
  result = SearchBase & (if q.byDate: "search_by_date" else: "search") &
           "?query=" & encodeUrl(q.text, usePlus = false) &
           "&tags=" & encodeUrl(tags.join(","), usePlus = false) &
           "&hitsPerPage=30&page=" & $page
  if nums.len > 0:
    result.add "&numericFilters=" & encodeUrl(nums.join(","), usePlus = false)

type SearchPage* = object
  ok*: bool
  hits*: seq[Item]
  pages*, total*: int

proc parseSearch*(body: string): SearchPage =
  try:
    let n = parseJson(body)
    if n.kind != JObject or n{"hits"} == nil or n["hits"].kind != JArray: return
    result.ok = true
    result.pages = int(n.getI("nbPages"))
    result.total = int(n.getI("nbHits"))
    for h in n["hits"]:
      if h.kind != JObject: continue
      var it = Item(id: int(h.getI("objectID")), by: h.getS("author"), time: h.getI("created_at_i"),
                    score: int(h.getI("points")), descendants: int(h.getI("num_comments")),
                    url: h.getS("url"))
      if it.id <= 0: continue
      var isComment = false
      let tg = h{"_tags"}
      if tg != nil and tg.kind == JArray:
        for t in tg:
          if t.kind == JString:
            case t.str
            of "comment": isComment = true
            of "poll": it.kind = ikPoll
            of "job": it.kind = ikJob
            else: discard
      if isComment:
        it.kind = ikComment
        it.title = h.getS("story_title")
        it.text = h.getS("comment_text")
        it.storyId = int(h.getI("story_id"))
        it.parent = int(h.getI("parent_id"))
      else:
        it.title = h.getS("title")
        it.text = h.getS("story_text")
      result.hits.add it
  except CatchableError:
    discard

# ---- links --------------------------------------------------------------------------------------

proc safeLink*(href: string; base = HnBase): string =
  ## `href` as a link that may be opened: http or https with a host, no user or password in it, no
  ## control characters or backslashes; a relative one is Hacker News's own. "" when it is none.
  var h = href.strip
  if h.len == 0 or h.len > 2048: return ""
  for c in h:
    if c < ' ' or c == '\x7f' or c == '\\': return ""
  let low = h.toLowerAscii
  if not (low.startsWith("http://") or low.startsWith("https://")):
    if low.startsWith("//"): h = "https:" & h
    elif ':' in h.split({'/', '?', '#'})[0]: return ""     # (another scheme: mailto, javascript)
    else: h = base & h.strip(chars = {'/'}, trailing = false)
  var u: Uri
  try: u = parseUri(h)
  except CatchableError: return ""
  if u.scheme.toLowerAscii notin ["http", "https"]: return ""
  if u.hostname.len == 0 or u.username.len > 0 or u.password.len > 0: return ""
  let a0 = h.find("://") + 3
  var a1 = a0
  while a1 < h.len and h[a1] notin {'/', '?', '#'}: inc a1
  if a1 == a0 or '@' in h[a0 ..< a1]: return ""
  h

proc domainOf*(url: string): string =
  ## The site a story is from, without "www.": "" for one with no article.
  if url.len == 0: return ""
  try:
    result = parseUri(url).hostname.toLowerAscii
    if result.startsWith("www."): result = result[4 .. ^1]
  except CatchableError:
    result = ""

proc sameOrSub*(host, domain: string): bool =
  ## `host` is `domain` or under it.
  host == domain or host.endsWith("." & domain)

proc parseHnLink*(s: string): HnLink =
  ## A Hacker News item or profile link (or `@name`, a bare item number): what it opens.
  let t = s.strip
  if t.len == 0: return
  if t[0] == '@' and validUser(t[1 .. ^1]): return HnLink(kind: lkUser, user: t[1 .. ^1])
  let low = t.toLowerAscii
  var rest = ""
  for p in ["https://news.ycombinator.com/", "http://news.ycombinator.com/", "news.ycombinator.com/"]:
    if low.startsWith(p):
      rest = t[p.len .. ^1]
      break
  if rest.len == 0: return
  let q = rest.find('?')
  if q < 0: return
  let page = rest[0 ..< q]
  var args = rest[q + 1 .. ^1]
  let hash = args.find('#')
  if hash >= 0: args = args[0 ..< hash]
  for pair in args.split('&'):
    if pair.startsWith("id="):
      let v = decodeUrl(pair[3 .. ^1])
      if page == "item":
        try:
          let id = parseInt(v)
          if id > 0: return HnLink(kind: lkItem, id: id)
        except ValueError: discard
      elif page == "user" and validUser(v):
        return HnLink(kind: lkUser, user: v)

# ---- small texts --------------------------------------------------------------------------------

proc ageText*(t, now: int64): string =
  ## "5m ago", "3h ago", "2d ago", "1w ago", "4mo ago", "2y ago".
  if t <= 0: return ""
  let d = max(0'i64, now - t)
  if d < 60: "now"
  elif d < 3600: $(d div 60) & "m ago"
  elif d < 86400: $(d div 3600) & "h ago"
  elif d < 7 * 86400: $(d div 86400) & "d ago"
  elif d < 30 * 86400: $(d div (7 * 86400)) & "w ago"
  elif d < 365 * 86400: $(d div (30 * 86400)) & "mo ago"
  else: $(d div (365 * 86400)) & "y ago"

proc plural*(n: int; one, many: string): string =
  $n & " " & (if n == 1: one else: many)

proc sourceText*(it: Item): string =
  ## What a row says above its headline: the site, "Hacker News" for a text post, "Job · site".
  let d = domainOf(it.url)
  case it.kind
  of ikJob: (if d.len > 0: "Job · " & d else: "Job")
  of ikPoll: "Poll"
  of ikComment: "Comment"
  else: (if d.len > 0: d else: "Hacker News")

proc parseDay*(typed: string; endOfDay = false): int64 =
  ## "2026-03-09" as UTC seconds (its first second, or its last); 0 when empty, -1 when it is
  ## not a date.
  let t = typed.strip
  if t.len == 0: return 0
  try:
    let d = parse(t, "yyyy-M-d", utc())
    result = d.toTime.toUnix
    if endOfDay: result += 86399
  except CatchableError:
    result = -1

proc isFileLink*(url: string): bool =
  ## A link to a file and not to a page: a PDF, an office document, an archive, a program, media.
  var path = url
  for cut in ['#', '?']:
    let c = path.find(cut)
    if c >= 0: path.setLen c
  let dot = path.rfind('.')
  if "arxiv.org/pdf/" in path: return true
  if dot < 0 or path.len - dot > 9 or path.rfind('/') > dot: return false
  path[dot + 1 .. ^1].toLowerAscii in ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "odt", "ods", "odp", "rtf",
    "epub", "mobi", "djvu", "ps", "tex", "csv", "zip", "gz", "tgz", "bz2", "xz", "7z", "rar", "tar", "dmg", "pkg",
    "exe", "msi", "apk", "deb", "rpm", "appimage", "iso", "mp3", "m4a", "ogg", "flac", "wav", "mp4", "mkv", "mov",
    "webm", "avi"]

