## Jamra's core, with no window: the models, the safe document, the state, the store and the
## repository on recorded data.  nim c -r tests/tcore.nim
import std/[os, strutils, tables, sets, json, atomics]
import retroui/db
import jamra/[model, hnhtml, store, repo, preview, article, watch]

let fx = currentSourcePath().parentDir / "fixtures"
let dbPath = getTempDir() / "jamra-test-" & $getCurrentProcessId() & ".db"
removeFile(dbPath)

block links:
  doAssert safeLink("https://example.com/a?b=1") == "https://example.com/a?b=1"
  doAssert safeLink("item?id=5") == "https://news.ycombinator.com/item?id=5"
  doAssert safeLink("javascript:alert(1)") == ""
  doAssert safeLink("https://user:pw@example.com/") == ""
  doAssert safeLink("https://user@example.com/") == ""
  doAssert safeLink("https://exa\\mple.com/") == ""
  doAssert safeLink("https:///nohost") == ""
  doAssert safeLink("mailto:a@b.c") == ""
  doAssert safeLink("https://example.com/a@b") == "https://example.com/a@b"
  doAssert domainOf("https://www.Example.com/x") == "example.com"
  doAssert parseHnLink("https://news.ycombinator.com/item?id=8863").id == 8863
  doAssert parseHnLink("https://news.ycombinator.com/user?id=pg").user == "pg"
  doAssert parseHnLink("@wren").kind == lkUser
  doAssert parseHnLink("tide tables").kind == lkNone
  doAssert parseHnLink("https://example.com/item?id=3").kind == lkNone
  doAssert ageText(100, 100 + 7200) == "2h ago"
  doAssert "author_wren" in searchUrl(SearchQuery(author: "wren"))
  doAssert "numericFilters=points%3E%3D10" in searchUrl(SearchQuery(text: "x", minPoints: 10))
  doAssert parseDay("1970-01-02") == 86400 and parseDay("1970-1-1", true) == 86399
  doAssert parseDay("") == 0 and parseDay("yesterday") == -1
  doAssert "created_at_i%3C%3D86399" in searchUrl(SearchQuery(text: "x", toTime: 86399))

block html:
  let d = parseHtml("One <i>two</i> &amp; three<p>&gt; quoted<p><pre><code>a &lt; b\n  c</code></pre>" &
                    "<script>bad()</script><p>after <a href=\"javascript:x\">j</a> " &
                    "<a href=\"https:&#x2F;&#x2F;ok.example&#x2F;\">ok</a><img src=x alt=\"a cat\">")
  doAssert d.blocks.len == 4, $d.blocks.len
  doAssert d.blocks[0].kind == bkPara and d.blocks[0].plainText == "One two & three"
  doAssert d.blocks[0].spans[1].italic
  doAssert d.blocks[1].kind == bkQuote and d.blocks[1].plainText == "quoted"
  doAssert d.blocks[2].kind == bkCode and d.blocks[2].code == "a < b\n  c"
  doAssert "bad()" notin d.plainText
  var links: seq[string]
  for s in d.blocks[3].spans: links.add s.link
  doAssert "https://ok.example/" in links
  for l in links: doAssert not l.startsWith("javascript")
  doAssert "[a cat]" in d.plainText
  let h = toHtml(d.blocks[0 .. 1], HtmlColors(text: "#000000", muted: "#666666", link: "#aa0000",
                 rule: "#cccccc", mark: "#ffee00", markText: "#000000", codeBack: "#eeeeee", dir: "ltr"), 15, 150, "TWO")
  doAssert "<script" notin h and "background-color:#ffee00" in h
  doAssert parseHtml("<ul><li>a<li>b</ul><ol><li>c</ol>").blocks.len == 3
  doAssert parseHtml("<ol><li>c</ol>").blocks[0].number == 1
  doAssert parseHtml("x".repeat(MaxSource + 10)).truncated
  doAssert parseHtml("<div>".repeat(100) & "deep").truncated
  discard parseHtml("<a href='x' <<< &#xZZ; &bogus; <p <pre>unclosed")   # (never raises)
  doAssert parseHtml("<svg><svg></svg>hidden</svg>shown").plainText == "shown"

block previews:
  let page = """<html><head><title>Plain &amp; simple</title>
    <meta property="og:title" content="Tide tables &amp; open data">
    <meta name="description" content="How   harbours
      published the first open data.">
    <meta property="og:image" content="/img/tide.jpg"><meta property="og:site_name" content="Harbour">
    </head><body><meta property="og:title" content="not this"></body></html>"""
  let p = parsePreview(page, "https://harbour.example/tides/")
  doAssert p.ok and p.title == "Tide tables & open data" and p.text == "How harbours published the first open data."
  doAssert p.image == "https://harbour.example/img/tide.jpg" and p.site == "Harbour · harbour.example"
  doAssert parsePreview("<title>Only a title</title>", "https://a.example/").title == "Only a title"
  doAssert not parsePreview("<p>nothing", "https://a.example/").ok
  doAssert parsePreview("<meta property='og:title' content='x'><meta property='og:image' content='http://127.0.0.1/a.png'>",
                        "https://a.example/").image == ""
  doAssert parsePreview("<title>A film</title>", "https://www.youtube.com/watch?v=abc123XYZ_-").kind == pvVideo
  doAssert "i.ytimg.com/vi/abc123XYZ_-/" in parsePreview("<title>A film</title>", "https://youtu.be/abc123XYZ_-").image
  doAssert privateHost("localhost") and privateHost("192.168.1.4") and privateHost("10.0.0.1") and privateHost("printer")
  doAssert privateHost("[::1]") and not privateHost("example.com") and not privateHost("8.8.8.8")
  doAssert isImageLink("https://a.example/p/cat.JPG?x=1") and not isImageLink("https://a.example/cat.jpg.html")
  doAssert linksOf(parseHtml("<a href='https://a.example/'>a</a> <a href='https://a.example/'>a</a> " &
                             "<a href='https://b.example/'>b</a> <a href='https://c.example/'>c</a>")) ==
           @["https://a.example/", "https://b.example/"]

block state:
  var s = initState()
  let a = Item(id: 1, title: "A", by: "x", url: "https://sub.news.example/a")
  s.setSaved(a, true)
  s.markRead(a, 10)
  s.markUnread(1)
  doAssert s.isSaved(1) and not s.isRead(1) and s.history == @[1]
  # read, unread, and what came since
  let b = Item(id: 2, title: "B", descendants: 4)
  let c = Item(id: 3, title: "C", descendants: 1)
  s.markRead(b, 20)
  doAssert s.newComments(Item(id: 2, descendants: 9)) == 5 and s.newComments(c) == 0
  let marked = s.markAllRead([a, b, c], 30)
  doAssert marked == @[1, 3] and s.isRead(1) and s.isRead(3)
  s.unmarkRead(marked, 30)
  doAssert not s.isRead(1) and 1 in s.readAt and not s.isRead(3) and 3 notin s.readAt and s.isRead(2)
  s.muteDomains.add cleanRule(0, "https://www.news.example/story")
  doAssert s.muteDomains == @["news.example"] and s.muted(a)
  doAssert cleanRule(1, "@wren") == "wren" and cleanRule(1, "no spaces") == ""
  s.downloads[1] = Download(at: 5, items: 3)
  for i in 0 ..< 25: s.addRecent("q" & $i)
  doAssert s.recent.len == MaxRecent and s.recent[0] == "q24"
  let text = $s.toJson
  var t = initState()
  doAssert stateFromJson(text, t, downloads = false) == ""
  s.prefs.appearance = 3
  s.prefs.background = "#101820"
  doAssert stateFromJson($s.toJson, t) == "" and t.prefs.appearance == 3 and t.prefs.background == "#101820"
  doAssert stateFromJson(text, t, downloads = false) == ""
  doAssert t.saved == @[1] and t.heads[1].title == "A" and t.downloads.len == 0 and 1 in t.unread
  doAssert t.readComments[2] == 4
  var future = parseJson(text)
  future["version"] = %(StateVersion + 1)
  doAssert stateFromJson($future, t).len > 0 and t.saved == @[1]
  doAssert stateFromJson("{}", t).len > 0 and stateFromJson("nope", t).len > 0

block repository:
  useFixtures(fx)
  let p = loadFeed(dbPath, fkTop, 0, poCacheFirst)
  doAssert p.source == srcNetwork and p.ids.len == 13 and p.items.len == 12, $p.items.len
  doAssert p.items[0].id == 101 and p.failed.len == 0       # (9999 is gone, not failed)
  doAssert loadFeed(dbPath, fkTop, 0, poCacheFirst).source == srcCache
  var t = loadThread(dbPath, 101, FirstBudget, poCacheFirst)
  doAssert t.found and t.items.len == 5 and t.pending.len == 0 and t.failed.len == 0
  doAssert t.sortedKids(t.root.kids, 0) == @[201, 202, 203]
  doAssert t.sortedKids(t.root.kids, 1) == @[203, 202, 201]
  t = loadThread(dbPath, 101, 3, poCacheFirst)
  doAssert t.items.len == 2 and t.pending == @[203, 211]          # (the budget: said, not passed over)
  let poll = loadThread(dbPath, 130, FirstBudget, poCacheFirst)
  doAssert poll.items.len == 4 and poll.root.parts.len == 3
  let reply = loadThread(dbPath, 211, FirstBudget, poCacheFirst)
  doAssert reply.story.id == 101 and reply.items.len == 1
  doAssert not loadThread(dbPath, 9999, 10, poCacheFirst).found
  let u = loadUser(dbPath, "wren", poCacheFirst)
  doAssert u.found and u.user.karma == 18234 and u.recent.len == 5
  doAssert not loadUser(dbPath, "nobody", poCacheFirst).found
  let sr = runSearch(dbPath, SearchQuery(text: "tide"), 0, poCacheFirst)
  doAssert sr.page.ok and sr.page.hits.len == 3
  let sc = runSearch(dbPath, SearchQuery(text: "tools", kind: skComments), 0, poCacheFirst)
  doAssert sc.page.hits[0].kind == ikComment and sc.page.hits[0].storyId == 101
  # a download is held through cleaning, and read with no network
  var stop: Atomic[bool]
  let hn = fetchPreview(dbPath, "https://news.ycombinator.com/item?id=102")
  doAssert hn.ok and hn.kind == pvItem and hn.title.startsWith("Ask HN") and "286 points" in hn.text
  doAssert fetchPreview(dbPath, "https://a.example/cat.png").kind == pvImage
  doAssert not fetchPreview(dbPath, "http://192.168.0.1/admin").ok
  doAssert not fetchPreview(dbPath, "javascript:alert(1)").ok
  # reader mode
  let page = "<html><head><title>Boring software</title></head><body><nav><a href='/'>Home</a> <a href='/b'>Blog</a></nav>" &
             "<article><h1>Boring software</h1>" & "<p>The keeper wrote small programs that stayed put for years and years.</p>".repeat(14) &
             "<aside>Subscribe!</aside><script>track()</script></article><footer>Copyright</footer></body></html>"
  let art = fromPage(page, "https://www.saltmarsh.example/boring-software")
  doAssert art.ok and art.title == "Boring software"
  let adoc = art.articleDoc
  doAssert adoc.blocks[0].kind == bkHeading and "Subscribe" notin adoc.plainText and "Home" notin adoc.plainText
  doAssert "track()" notin adoc.plainText and "Copyright" notin adoc.plainText
  doAssert not fromPage("<body><div id=app></div></body>", "https://a.example/").ok
  doAssert not loadArticle(dbPath, "http://10.0.0.2/x").ok
  # what is followed
  setFollowed(dbPath, Item(id: 101, title: "Lighthouse", descendants: 2), true)
  let news = check(dbPath, "wren")
  doAssert news.len == 1 and news[0].item == 101 and news[0].title == "3 new comments", $news
  doAssert check(dbPath, "wren").len == 0                     # (told once)
  setFollowed(dbPath, Item(id: 101), false)
  let dl = downloadThread(dbPath, 101, addr stop)
  doAssert dl.complete and dl.kept == 6
  let d = openStore(dbPath)
  doAssert d.storageUse.downloads == 1 and d.storageUse.items > 10
  d.cleanTemporary([102])
  doAssert d.verifyDownload(101) == (6, 6)
  doAssert d.cacheGet("item", "102").found and not d.cacheGet("item", "103").found
  useFixtures("offline")
  let off = loadThread(dbPath, 101, FirstBudget, poRefresh)    # (the network fails: the stale copy)
  doAssert off.found and off.items.len == 5 and off.error.len > 0
  doAssert not loadThread(dbPath, 103, 10, poCacheFirst).found
  doAssert loadFeed(dbPath, fkTop, 0, poRefresh).source == srcStale
  doAssert loadLocal(dbPath, @[101, 103]).len == 1
  d.prune(100, [102])
  d.releaseDownload(101)
  d.clearContent()
  doAssert d.storageUse.items == 0
  var s = initState()
  s.setSaved(Item(id: 7, title: "kept"), true)
  d.saveState($s.toJson)
  var back = initState()
  doAssert d.loadState(back) == "" and back.saved == @[7]
  d.close()

removeFile(dbPath)
# links to files (opened by the system, not in a page's view)
doAssert isFileLink("https://example.com/paper.pdf") and isFileLink("https://example.com/a/b/Report.DOCX?dl=1#p2")
doAssert isFileLink("https://arxiv.org/pdf/2301.01234") and isFileLink("https://x.example/get/app.apk")
doAssert not isFileLink("https://example.com/") and not isFileLink("https://example.com/post.html")
doAssert not isFileLink("https://example.com/v1.2/notes") and not isFileLink("https://news.ycombinator.com/item?id=1")
doAssert not isFileLink("https://example.com/a.b/c") and not isFileLink("https://example.com/index.php?f=x.pdf")
echo "core: ok"
