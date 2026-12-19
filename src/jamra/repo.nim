## Where Jamra's content comes from: the store first, then the network, by a policy -- and what
## was got is always said to be fresh, from the store, stale or missing, never pretended.
##
## Every proc here waits (the network, the disk): call them from a worker (`job`), never from a
## frame. Each opens its own connection to the store. At most eight requests run at once.

import std/[os, strutils, times, tables, sets, atomics, algorithm]
import retroui/[db, http]
import model, store

type
  Policy* = enum
    poCacheFirst,   ## a fresh record at once; else the network; a stale one when that fails
    poRefresh,      ## the network even when a fresh record is there; a stale one when it fails
    poOffline       ## the store only
  Source* = enum srcNetwork, srcCache, srcStale, srcMissing
  Fetched* = object
    body*: string
    source*: Source
    at*: int64
    error*: string
  Reply* = object
    status*: int
    body*, error*: string
  Transport* = proc (url: string): Reply {.nimcall, gcsafe.}

const
  MaxPayload* = 8 * 1024 * 1024
  Workers* = 8
  PageSize* = 30
  FirstBudget* = 120
  MoreBudget* = 200
  MaxBudget* = 10_000

proc netTransport(url: string): Reply {.nimcall, gcsafe.} =
  let r = httpRequest("GET", url, [("Accept", "application/json")], timeoutSec = 20)
  Reply(status: r.status, body: r.body, error: r.error)

proc fixtureName*(url: string): string =
  ## The file a request's answer is read from when Jamra runs on recorded data.
  var u = url
  for p in [ApiBase, SearchBase]:
    if u.startsWith(p): u = u[p.len .. ^1]
  result = newStringOfCap(u.len)
  for c in u:
    result.add(if c in {'a'..'z', 'A'..'Z', '0'..'9', '.', '-'}: c else: '_')
  if not result.endsWith(".json"): result.add ".json"

var fixtureDir {.global.}: string

proc fixtureTransport(url: string): Reply {.nimcall, gcsafe.} =
  {.cast(gcsafe).}:
    let dir = fixtureDir
  if dir == "offline": return Reply(error: "No connection (recorded data: offline).")
  let slow = getEnv("JAMRA_FIXTURE_DELAY")        # (milliseconds an answer takes: a slow network, tried)
  if slow.len > 0:
    try: sleep(parseInt(slow))
    except ValueError: discard
  let f = dir / fixtureName(url)
  if fileExists(f): Reply(status: 200, body: readFile(f))
  elif "/item/" in url or "/user/" in url: Reply(status: 200, body: "null")
  else: Reply(status: 404, error: "HTTP 404")

proc fixturePage*(url: string): tuple[has: bool, body: string] {.gcsafe.} =
  ## On recorded data: the page kept for `url` ("page_" and its address as a file's name), so
  ## nothing is asked of the network there; `has` false when Jamra runs on the network.
  var dir = ""
  {.cast(gcsafe).}: dir = fixtureDir
  if dir.len == 0: return
  result.has = true
  var name = "page_"
  for c in url: name.add(if c in {'a'..'z', 'A'..'Z', '0'..'9', '.', '-'}: c else: '_')
  let slow = getEnv("JAMRA_FIXTURE_DELAY")
  if slow.len > 0:
    try: sleep(parseInt(slow))
    except ValueError: discard
  if dir != "offline" and fileExists(dir / name & ".html"): result.body = readFile(dir / name & ".html")

var transport: Transport = netTransport

proc useFixtures*(dir: string) =
  ## Answers every request from the files of `dir` ("offline": every request fails) -- the
  ## tests' and the pictures' recorded data. Call it before any request.
  fixtureDir = dir
  transport = fixtureTransport

proc useNetwork*() = transport = netTransport

proc allowed(url: string): bool =
  url.startsWith(ApiBase) or url.startsWith(SearchBase)

proc request(url: string): Reply {.gcsafe.} =
  if not allowed(url): return Reply(error: "Jamra asks only the Hacker News and Algolia APIs.")
  var t: Transport
  {.cast(gcsafe).}: t = transport
  result = t(url)
  if result.error.len == 0 and result.status != 200:
    result.error = "HTTP " & $result.status
  if result.body.len > MaxPayload:
    result = Reply(error: "The answer is larger than 8 MiB.")

# ---- many requests at once ----------------------------------------------------------------------

type
  Batch = object
    urls: ptr seq[string]
    replies: ptr seq[Reply]
    next: Atomic[int]
    stop: ptr Atomic[bool]

proc batchWorker(b: ptr Batch) {.gcsafe.} =
  while true:
    let i = b.next.fetchAdd(1)
    if i >= b.urls[].len: break
    if b.stop != nil and b.stop[].load: break
    b.replies[][i] = request(b.urls[][i])

proc requestAll*(urls: seq[string]; stop: ptr Atomic[bool] = nil): seq[Reply] =
  ## Each URL's answer, in their order; `Workers` of them asked at a time.
  result = newSeq[Reply](urls.len)
  if urls.len == 0: return
  if urls.len == 1:
    result[0] = request(urls[0])
    return
  var b = Batch(urls: addr urls, replies: addr result, stop: stop)
  when compileOption("threads"):
    var threads = newSeq[Thread[ptr Batch]](min(Workers, urls.len))
    for t in threads.mitems: createThread(t, batchWorker, addr b)
    joinThreads(threads)
  else:
    batchWorker(addr b)      # (a web page built without threads: one after the other)

# ---- one record ---------------------------------------------------------------------------------

proc nowUnix*(): int64 = getTime().toUnix

proc getRaw*(d: Db; ns, key, url: string; maxAge: int; policy: Policy): Fetched =
  let c = d.cacheGet(ns, key)
  let now = nowUnix()
  if c.found and policy == poCacheFirst and now - c.at <= maxAge:
    return Fetched(body: c.body, source: srcCache, at: c.at)
  if policy == poOffline:
    if c.found: return Fetched(body: c.body, source: (if now - c.at <= maxAge: srcCache else: srcStale), at: c.at)
    return Fetched(source: srcMissing, error: "Not on this device.")
  let r = request(url)
  if r.error.len == 0:
    try: d.cachePut(ns, key, r.body, now)
    except DbError: discard
    return Fetched(body: r.body, source: srcNetwork, at: now)
  if c.found: return Fetched(body: c.body, source: srcStale, at: c.at, error: r.error)
  Fetched(source: srcMissing, error: r.error)

# ---- items --------------------------------------------------------------------------------------

type
  ItemsResult* = object
    items*: Table[int, Item]
    gone*: HashSet[int]       ## Hacker News says there is no such item
    failed*: seq[int]         ## could not be got (and not in the store)
    stale*: int               ## shown from an old record because the network failed
    network*: int
    error*: string

proc getItems*(d: Db; ids: openArray[int]; policy: Policy; stop: ptr Atomic[bool] = nil): ItemsResult =
  ## The items `ids`: the store read first (one pass), what it lacks asked together, what came
  ## written in one transaction.
  let now = nowUnix()
  var want: seq[int]
  var old: Table[int, string]
  for id in ids:
    if id in result.items or id in result.gone: continue
    let c = d.cacheGet("item", $id)
    if c.found:
      let fresh = now - c.at <= FreshItem
      if policy == poOffline or (policy == poCacheFirst and fresh):
        let p = parseItem(c.body, id)
        if p.ok:
          if p.gone: result.gone.incl id
          else: result.items[id] = p.item
          if not fresh: inc result.stale
          continue
      old[id] = c.body
    if policy == poOffline: result.failed.add id
    else: want.add id
  if want.len == 0: return
  var urls = newSeq[string](want.len)
  for i, id in want: urls[i] = itemUrl(id)
  let replies = requestAll(urls, stop)
  var fresh: seq[(int, string)]
  for i, id in want:
    let r = replies[i]
    var p: ParsedItem
    if r.error.len == 0 and r.body.len > 0: p = parseItem(r.body, id)
    if p.ok:
      inc result.network
      fresh.add (id, r.body)
      if p.gone: result.gone.incl id
      else: result.items[id] = p.item
    else:
      if result.error.len == 0:
        result.error = if r.error.len > 0: r.error
                       elif r.body.len == 0: "Cancelled."
                       else: "An item's answer could not be read."
      if id in old:
        let q = parseItem(old[id], id)
        if q.ok:
          if q.gone: result.gone.incl id
          else: result.items[id] = q.item
          inc result.stale
          continue
      result.failed.add id
  if fresh.len > 0:
    try:
      d.transaction:
        for (id, body) in fresh: d.cachePut("item", $id, body, now)
    except DbError as e:
      if result.error.len == 0: result.error = "The store could not be written: " & e.msg

# ---- a feed's page ------------------------------------------------------------------------------

type
  FeedPage* = object
    ids*: seq[int]            ## the whole feed, in Hacker News's order
    page*: int
    items*: seq[Item]         ## this page's, in that order
    failed*: seq[int]         ## this page's that could not be got
    source*: Source
    at*: int64
    error*: string

proc loadFeed*(path: string; kind: FeedKind; page: int; policy: Policy; known: seq[int] = @[]): FeedPage =
  ## Page `page` (30 stories) of a public feed. `known`: the feed's ids as the first page got
  ## them -- later pages go on from that list, so no story comes twice as the feed moves.
  let d = openStore(path)
  defer: d.close()
  result.page = page
  if known.len > 0 and page > 0:
    result.ids = known
    result.source = srcCache
  else:
    let f = d.getRaw("feed", feedKey(kind), feedUrl(kind), FreshFeed, policy)
    result.source = f.source
    result.at = f.at
    result.error = f.error
    if f.source == srcMissing: return
    let p = parseIds(f.body)
    if not p.ok:
      result.source = srcMissing
      result.error = "The feed's answer could not be read."
      return
    result.ids = p.ids
  let a = page * PageSize
  if a >= result.ids.len: return
  let slice = result.ids[a ..< min(result.ids.len, a + PageSize)]
  let r = d.getItems(slice, policy)
  for id in slice:
    if id in r.items:
      let it = r.items[id]
      if not it.deleted and not it.dead: result.items.add it
  result.failed = r.failed
  if result.error.len == 0: result.error = r.error
  if r.stale > 0 and result.source == srcNetwork: result.source = srcStale

proc retryItems*(path: string; ids: seq[int]): ItemsResult =
  ## Asks again for stories that could not be got.
  let d = openStore(path)
  defer: d.close()
  d.getItems(ids, poRefresh)

proc loadLocal*(path: string; ids: seq[int]): seq[Item] =
  ## The items `ids` as the store has them, in order; no request is made.
  let d = openStore(path)
  defer: d.close()
  let r = d.getItems(ids, poOffline)
  for id in ids:
    if id in r.items: result.add r.items[id]

# ---- a discussion -------------------------------------------------------------------------------

type
  Discussion* = object
    root*: Item
    found*: bool
    items*: Table[int, Item]  ## the replies loaded (and a poll's options), by id
    pending*: seq[int]        ## known of, not loaded yet (the budget was reached)
    failed*: seq[int]         ## could not be got
    gone*: int                ## Hacker News has them no more
    story*: Item              ## the story a reply opened by itself belongs to (id 0: unknown)
    source*: Source
    stale*: int
    error*: string

proc loadThread*(path: string; id, budget: int; policy: Policy;
                 stop: ptr Atomic[bool] = nil; count: ptr Atomic[int] = nil): Discussion =
  ## The discussion under item `id`, level by level, up to `budget` items. Never loops on an
  ## item seen before; what it did not reach is listed (`pending`), not passed over.
  let d = openStore(path)
  defer: d.close()
  let first = d.getItems([id], policy)
  result.error = first.error
  if id notin first.items:
    result.source = srcMissing
    if id in first.gone: result.error = "Hacker News has no item " & $id & "."
    elif result.error.len == 0: result.error = "Not on this device."
    return
  result.root = first.items[id]
  result.found = true
  result.source = if first.network > 0: srcNetwork elif first.stale > 0: srcStale else: srcCache
  result.stale = first.stale
  var seen = [id].toHashSet
  var level: seq[int]
  for k in result.root.parts & result.root.kids:
    if not seen.containsOrIncl(k): level.add k
  var loaded = 1
  while level.len > 0:
    if stop != nil and stop[].load:
      result.pending.add level
      result.error = "Cancelled."
      break
    let room = budget - loaded
    if room <= 0:
      result.pending.add level
      break
    let take = level[0 ..< min(level.len, room)]
    if take.len < level.len: result.pending.add level[take.len .. ^1]
    let r = d.getItems(take, policy, stop)
    result.stale += r.stale
    if r.network > 0 and result.source == srcCache: result.source = srcNetwork
    if result.error.len == 0: result.error = r.error
    result.failed.add r.failed
    result.gone += r.gone.len
    var next: seq[int]
    for k in take:
      if k in r.items:
        let it = r.items[k]
        result.items[k] = it
        inc loaded
        if count != nil: count[].store(loaded)
        for c in it.kids:
          if not seen.containsOrIncl(c): next.add c
    level = next
  # a reply opened by itself: the story it is under, for its title
  if result.root.kind == ikComment:
    var up = result.root.parent
    var hops = 0
    while up > 0 and hops < 64:
      let r = d.getItems([up], (if policy == poRefresh: poCacheFirst else: policy))
      if up notin r.items: break
      let it = r.items[up]
      if it.kind != ikComment:
        result.story = it
        break
      up = it.parent
      inc hops

type DownloadResult* = object
  thread*: Discussion
  kept*: int                 ## items whose content is in the store, held for this download
  complete*: bool
  cancelled*: bool

proc downloadThread*(path: string; id: int; stop: ptr Atomic[bool] = nil;
                     count: ptr Atomic[int] = nil): DownloadResult =
  ## Gets the whole discussion and holds it in the store; counts what is really there.
  result.thread = loadThread(path, id, MaxBudget, poRefresh, stop, count)   # (the newest replies, a kept one where the network fails)
  if stop != nil and stop[].load:
    result.cancelled = true
    return
  if not result.thread.found: return
  let d = openStore(path)
  defer: d.close()
  var ids = @[id]
  for k in result.thread.items.keys: ids.add k
  result.kept = d.pinDownload(id, ids)
  result.complete = result.kept == ids.len and result.thread.failed.len == 0 and
                    result.thread.pending.len == 0
  if not result.complete and result.kept == 0: d.releaseDownload(id)

# ---- a profile, a search ------------------------------------------------------------------------

type UserPage* = object
  user*: User
  found*: bool
  recent*: seq[Item]
  source*: Source
  error*: string

proc loadUser*(path, name: string; policy: Policy): UserPage =
  let d = openStore(path)
  defer: d.close()
  let f = d.getRaw("user", name.toLowerAscii, userUrl(name), FreshUser, policy)
  result.source = f.source
  result.error = f.error
  if f.source == srcMissing: return
  let p = parseUser(f.body, name)
  if not p.ok:
    result.error = "The profile's answer could not be read."
    return
  if p.gone:
    result.error = "Hacker News has no user named " & name & "."
    return
  result.user = p.user
  result.found = true
  let ids = p.user.submitted[0 ..< min(5, p.user.submitted.len)]
  let r = d.getItems(ids, policy)
  for id in ids:
    if id in r.items and not r.items[id].deleted: result.recent.add r.items[id]

type SearchResult* = object
  page*: SearchPage
  source*: Source
  error*: string

proc runSearch*(path: string; q: SearchQuery; page: int; policy: Policy): SearchResult =
  let d = openStore(path)
  defer: d.close()
  # (the key has no clock in it: "the last week" asked twice in five minutes is one record)
  let key = searchUrl(q, page, now = 1)
  let f = d.getRaw("search", key, searchUrl(q, page), FreshSearch, policy)
  result.source = f.source
  result.error = f.error
  if f.source == srcMissing: return
  result.page = parseSearch(f.body)
  if not result.page.ok:
    result.source = srcMissing
    result.error = "The search's answer could not be read."

# ---- the store's upkeep -------------------------------------------------------------------------

proc saveAndPrune*(path, stateJson: string; target: int; saved: seq[int]; prune: bool) =
  let d = openStore(path)
  defer: d.close()
  d.saveState(stateJson)
  if prune: d.prune(target, saved)

proc sortedKids*(t: Discussion; kids: seq[int]; order: int): seq[int] =
  ## A reply's children that are loaded: as Hacker News ranks them (0), newest first (1) or
  ## oldest first (2).
  for k in kids:
    if k in t.items: result.add k
  case order
  of 1: result.sort(proc (a, b: int): int = cmp(t.items[b].time, t.items[a].time))
  of 2: result.sort(proc (a, b: int): int = cmp(t.items[a].time, t.items[b].time))
  else: discard
