## A link's preview card: what the page at the other end says of itself -- its title, a line about
## it, a picture, its site's name (Open Graph's and Twitter's `<meta>` tags, else its `<title>`) --
## read from the first part of the page, kept a week in the store.
##
## A preview means asking the linked site: the reader can turn previews off (Settings). Only http
## and https addresses that passed `safeLink`, never a host on this machine or its own network;
## 384 KiB of a page at most; nothing of the page is run or shown but those few words and the
## address of its picture.
##
## `fetchPreview` waits for the network: call it from a worker (`job`).

import std/[strutils, uri, json, tables]
from std/unicode import runeLen, runeSubStr, validateUtf8
import retroui/http
from retroui/htmldom import decodeEntities
import model, hnhtml, store, repo

type
  PreviewKind* = enum pvPage, pvImage, pvVideo, pvItem
  Preview* = object
    ok*: bool
    kind*: PreviewKind
    url*, title*, text*, image*, site*: string

const
  MaxPage = 384 * 1024
  ImageEnds = [".png", ".jpg", ".jpeg", ".gif", ".webp"]

proc privateHost*(host: string): bool =
  ## A host of this machine or of a private network: never asked for a preview.
  let h = host.toLowerAscii.strip(chars = {'[', ']'})
  if h.len == 0 or h == "localhost" or h.endsWith(".localhost") or h.endsWith(".local") or
     h.endsWith(".internal") or '.' notin h and ':' notin h: return true
  if ':' in h: return h == "::1" or h.startsWith("fe80") or h.startsWith("fc") or h.startsWith("fd")
  let parts = h.split('.')
  if parts.len == 4:
    var n: array[4, int]
    for i, p in parts:
      try: n[i] = parseInt(p)
      except ValueError: return false          # (a name, not an address)
    return n[0] in [0, 10, 127] or (n[0] == 169 and n[1] == 254) or (n[0] == 192 and n[1] == 168) or
           (n[0] == 172 and n[1] in 16 .. 31) or (n[0] == 100 and n[1] in 64 .. 127) or n[0] >= 224
  false

proc tidy(s: string; most: int): string =
  ## Words on one line, entities decoded, cut at `most` characters.
  var t = (if '&' in s: decodeEntities(s) else: s).splitWhitespace.join(" ")
  if validateUtf8(t) >= 0:
    var clean = newStringOfCap(t.len)
    for c in t: clean.add(if c < '\x80': c else: '?')
    t = clean
  if t.runeLen > most: t = t.runeSubStr(0, most - 1).strip & "…"
  t

proc isImageLink*(url: string): bool =
  let path = (try: parseUri(url).path.toLowerAscii except CatchableError: "")
  for e in ImageEnds:
    if path.endsWith(e): return true
  false

proc videoThumb(url: string): string =
  ## A YouTube film's picture, from its address.
  try:
    let u = parseUri(url)
    let host = u.hostname.toLowerAscii
    var id = ""
    if host == "youtu.be": id = u.path.strip(chars = {'/'})
    elif host.endsWith("youtube.com"):
      for (k, v) in decodeQuery(u.query):
        if k == "v": id = v
    if id.len in 6 .. 20 and id.allCharsInSet({'a'..'z', 'A'..'Z', '0'..'9', '-', '_'}):
      return "https://i.ytimg.com/vi/" & id & "/hqdefault.jpg"
  except CatchableError: discard
  ""

proc parsePreview*(html, url: string): Preview =
  ## The preview a page's head gives for itself.
  result.url = url
  result.site = domainOf(url)
  let low = html.toLowerAscii
  var meta: Table[string, string]
  var i = 0
  let stop = (let b = low.find("<body"); if b < 0: html.len else: b)
  while true:
    i = low.find("<meta", i)
    if i < 0 or i > stop: break
    let e = html.find('>', i)
    if e < 0: break
    let tag = html[i .. e]
    var k = tagAttr(tag, "property")
    if k.len == 0: k = tagAttr(tag, "name")
    k = k.toLowerAscii
    let v = tagAttr(tag, "content")
    if k.len > 0 and v.len > 0 and k notin meta: meta[k] = v
    i = e
  proc first(keys: openArray[string]): string =
    for k in keys:
      if k in meta: return meta[k]
  result.title = tidy(first(["og:title", "twitter:title"]), 140)
  if result.title.len == 0:
    let a = low.find("<title")
    if a >= 0:
      let b = html.find('>', a)
      let c = low.find("</title", a)
      if b >= 0 and c > b: result.title = tidy(html[b + 1 ..< c], 140)
  result.text = tidy(first(["og:description", "twitter:description", "description"]), 220)
  let name = tidy(first(["og:site_name", "application-name"]), 40)
  if name.len > 0 and result.site.len > 0 and name.toLowerAscii != result.site: result.site = name & " · " & result.site
  elif name.len > 0: result.site = name
  var img = first(["og:image:secure_url", "og:image", "twitter:image", "twitter:image:src"]).strip
  if img.len > 0:
    # (an address in the page's own terms: against the page's)
    if img.startsWith("//"): img = "https:" & img
    elif not ("://" in img):
      try: img = $combine(parseUri(url), parseUri(img))
      except CatchableError: img = ""
    img = safeLink(img)
    if img.len > 0 and privateHost(parseUri(img).hostname): img = ""
  result.image = img
  let kind = first(["og:type"]).toLowerAscii
  if kind.startsWith("video") or "og:video" in meta or "og:video:url" in meta or
     first(["twitter:card"]).toLowerAscii == "player":
    result.kind = pvVideo
  if result.image.len == 0: result.image = videoThumb(url)
  if result.kind == pvPage and videoThumb(url).len > 0: result.kind = pvVideo
  result.ok = result.title.len > 0

proc toText(p: Preview): string =
  $(%*{"ok": p.ok, "k": ord(p.kind), "t": p.title, "d": p.text, "i": p.image, "s": p.site})

proc fromText(text, url: string): Preview =
  try:
    let n = parseJson(text)
    let k = n{"k"}.getInt
    result = Preview(ok: n{"ok"}.getBool, title: n{"t"}.getStr, text: n{"d"}.getStr, image: n{"i"}.getStr,
                     site: n{"s"}.getStr, url: url,
                     kind: (if k in 0 .. ord(high(PreviewKind)): PreviewKind(k) else: pvPage))
  except CatchableError:
    result = Preview(url: url)

proc fetchPreview*(path, link: string; policy = poCacheFirst): Preview {.gcsafe.} =
  ## The preview of `link`: from the store when it is there, else from the site (not when
  ## `policy` is `poOffline`). One that could not be had is `ok` false -- and is kept too, so a
  ## page with nothing to say is not asked again each time its reply is read.
  let url = safeLink(link)
  result = Preview(url: url)
  if url.len == 0: return
  # one of Hacker News's own items: from its API, as everything else of it
  let h = parseHnLink(url)
  if h.kind == lkItem:
    let d = openStore(path)
    defer: d.close()
    let r = d.getItems([h.id], policy)
    if h.id in r.items:
      let it = r.items[h.id]
      result.kind = pvItem
      result.ok = true
      result.site = "Hacker News"
      if it.kind == ikComment:
        result.title = "A comment by " & it.by
        result.text = parseHtml(it.text).preview(200)
      else:
        result.title = it.title
        result.text = plural(it.score, "point", "points") & " · " & plural(it.descendants, "comment", "comments") &
                      " · by " & it.by
    return
  if h.kind == lkUser: return
  var host = ""
  try: host = parseUri(url).hostname
  except CatchableError: return
  if privateHost(host): return
  if isImageLink(url):
    return Preview(ok: true, kind: pvImage, url: url, image: url, site: domainOf(url), title: url.rsplit('/', 1)[^1])
  let d = openStore(path)
  defer: d.close()
  let c = d.cacheGet("preview", url)
  if c.found and (policy == poOffline or nowUnix() - c.at <= FreshPreview):
    return fromText(c.body, url)
  if policy == poOffline: return
  let kept = fixturePage(url)
  if kept.has:
    return (if kept.body.len > 0: parsePreview(kept.body, url) else: Preview(url: url))
  var page = newStringOfCap(64 * 1024)
  let r = httpRequest("GET", url, [("Accept", "text/html,application/xhtml+xml;q=0.9,image/*;q=0.5")],
                      timeoutSec = 12, onChunk = proc (data: string; total: int64): bool =
    page.add data
    page.len < MaxPage)
  if page.len > MaxPage: page.setLen(MaxPage)
  if page.len == 0 and r.body.len > 0: page = r.body[0 ..< min(r.body.len, MaxPage)]
  if r.status == 200 or (r.status == 0 and page.len > 0):
    if r.header("content-type").toLowerAscii.startsWith("image/"):
      result = Preview(ok: true, kind: pvImage, url: url, image: url, site: domainOf(url))
    else:
      result = parsePreview(page, url)
  elif c.found:
    return fromText(c.body, url)
  # (kept, found or not -- but not when no answer came at all: that is tried again)
  if r.status != 0 or page.len > 0:
    try: d.cachePut("preview", url, toText(result), nowUnix())
    except DbError: discard

proc linksOf*(d: Doc; most = 2): seq[string] =
  ## The links of a text to show cards for: the first `most`, each once.
  for blk in d.blocks:
    for s in blk.spans:
      if s.link.len > 0 and s.link notin result:
        result.add s.link
        if result.len >= most: return
