## Reader mode: an article's own words, in Jamra's type -- its text found in the page (its
## `<article>`, else its `<main>`, else its body), its menus, headers, footers and asides left
## out, then read as every other text is (`hnhtml`: nothing of the page is run, its pictures are
## their alternative text). Kept in the store, so a discussion downloaded for reading offline has
## its article with it.
##
## A page that is an app rather than a text gives little: `ok` is false and the reader opens the
## page itself.

import std/[strutils, uri]
import retroui/http
import model, hnhtml, store, repo, preview

type Article* = object
  ok*: bool
  title*, site*, source*: string   ## `source`: the part of the page that is the text, as it came
  error*: string

const
  MaxArticle = 1536 * 1024
  Around = ["nav", "header", "footer", "aside", "figure", "menu", "dialog"]

proc region(html: string): string =
  ## The part of a page that holds its text.
  let low = html.toLowerAscii
  for name in ["article", "main"]:
    var best = ""
    var at = 0
    while true:
      let a = low.find("<" & name, at)
      if a < 0: break
      var e = low.find("</" & name, a)
      if e < 0: e = html.len
      if e - a > best.len: best = html[a ..< e]
      at = a + 1
    if best.len > 600: return best
  let b = low.find("<body")
  if b >= 0: html[b .. ^1] else: html

proc articleDoc*(a: Article): Doc =
  ## The article as a document to lay out.
  result = parseHtml(a.source, maxSource = MaxArticle, maxNodes = 40_000, alsoSkipped = Around)
  # (a line that is only links -- a menu that was not in a <nav> -- is left out)
  var kept: seq[Block]
  for b in result.blocks:
    var words = 0
    var linked = 0
    for s in b.spans:
      let n = s.text.splitWhitespace.len
      words += n
      if s.link.len > 0: linked += n
    if b.kind == bkCode or words > linked * 2 or words >= 12: kept.add b
  result.blocks = kept

proc readable*(a: Article): bool =
  var n = 0
  for b in a.articleDoc.blocks: n += b.plainText.len
  n >= 500

proc fromPage*(html, url: string): Article =
  let p = parsePreview(html, url)
  result = Article(title: p.title, site: domainOf(url), source: region(html))
  result.ok = result.readable

proc loadArticle*(path, link: string; policy = poCacheFirst): Article {.gcsafe.} =
  ## The article at `link`: from the store, else from its site (not when `policy` is offline).
  let url = safeLink(link)
  if url.len == 0: return Article(error: "That link cannot be opened.")
  var host = ""
  try: host = parseUri(url).hostname
  except CatchableError: return Article(error: "That link cannot be opened.")
  if privateHost(host): return Article(error: "That address is not on the web.")
  let d = openStore(path)
  defer: d.close()
  let c = d.cacheGet("article", url)
  if c.found and policy != poRefresh:
    let cut = c.body.find('\n')
    if cut >= 0:
      result = Article(title: c.body[0 ..< cut], site: domainOf(url), source: c.body[cut + 1 .. ^1])
      result.ok = result.source.len > 0
      return
  if policy == poOffline: return Article(error: "This article is not on this device.")
  var page = ""
  let kept = fixturePage(url)
  if kept.has: page = kept.body
  else:
    let r = httpRequest("GET", url, [("Accept", "text/html,application/xhtml+xml;q=0.9")], timeoutSec = 20,
                        onChunk = proc (data: string; total: int64): bool =
      page.add data
      page.len < MaxArticle)
    if page.len == 0 and r.body.len > 0: page = r.body
    if page.len == 0: return Article(error: (if r.error.len > 0: r.error else: "HTTP " & $r.status))
  if page.len > MaxArticle: page.setLen(MaxArticle)
  result = fromPage(page, url)
  if result.ok:
    try: d.cachePut("article", url, result.title.replace('\n', ' ') & "\n" & result.source, nowUnix())
    except DbError: discard
  else: result.error = "This page has no article to read here."
