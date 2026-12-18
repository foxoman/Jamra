#!/usr/bin/env python3
"""Writes Jamra's recorded data (tests/fixtures): invented Hacker News answers, the same every
time, for the tests and the pictures. Nothing here is a real story or a real person."""
import json, os, re, sys, time

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "tests", "fixtures")
os.makedirs(out, exist_ok=True)
API = "https://hacker-news.firebaseio.com/v0/"
ALG = "https://hn.algolia.com/api/v1/"
NOW = int(os.environ.get("JAMRA_FIXTURE_NOW", "0")) or int(time.time())
T0 = NOW - 3 * 3600

def name(url):
    for p in (API, ALG):
        if url.startswith(p): url = url[len(p):]
    s = re.sub(r"[^A-Za-z0-9.\-]", "_", url)
    return s if s.endswith(".json") else s + ".json"

def put(url, obj):
    with open(os.path.join(out, name(url)), "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False)

items = {}
def item(id, **kw):
    kw["id"] = id
    items[id] = kw
    return id

stories = [
    (101, "The lighthouse keeper's guide to boring software", "https://www.saltmarsh.example/boring-software", "wren", 412, 5),
    (102, "Ask HN: Which small tool do you open every single day?", "", "tamsin", 286, 2),
    (103, "A field guide to text rendering on the GPU", "https://glyphworks.example/gpu-text", "orrin", 231, 0),
    (104, "Show HN: Pocketbase of recipes – a database that fits in a URL", "https://recipes.example/show", "ilse", 174, 1),
    (105, "Why the tide tables were the first open data", "https://harbour.example/tides", "wren", 150, 0),
    (106, "Reading old source code as literature", "https://marginalia.example/source", "bram", 133, 0),
    (107, "A terminal that fits on a postage stamp", "https://tinyscreens.example/stamp", "orrin", 121, 0),
    (108, "The slow web: pages that load once and stay", "https://slowweb.example/", "ilse", 104, 0),
    (109, "How a paper map decides what to leave out", "https://cartograph.example/leave-out", "tamsin", 96, 0),
    (110, "Notes on writing a font hinter by hand", "https://glyphworks.example/hinter", "bram", 88, 0),
    (111, "Clocks, drift and the people who watch them", "https://harbour.example/clocks", "wren", 71, 0),
    (112, "The case for one binary and no installer", "https://saltmarsh.example/one-binary", "orrin", 64, 0),
]
for i, (id, title, url, by, score, n) in enumerate(stories):
    d = dict(type="story", by=by, title=title, score=score, time=T0 - i * 2400, descendants=n)
    if url: d["url"] = url
    item(id, **d)

items[101]["kids"] = [201, 202, 203]
item(201, type="comment", by="tamsin", parent=101, time=T0 + 600, kids=[211],
     text="The best tools disappear into the work. You stop noticing the program and only notice what you are making."
          "<p>&gt; Boring is a feature you have to defend.<p>That line is the whole article for me.")
item(211, type="comment", by="wren", parent=201, time=T0 + 1500, kids=[221],
     text="Exactly. A small, predictable surface can still sit on a <i>very</i> deep model.<p>"
          "<pre><code>proc keep(light: var Lamp) =\n  while light.on:\n    light.turn()\n    sleep(4_000)\n</code></pre>"
          "<p>That loop ran for eleven years.")
item(221, type="comment", by="orrin", parent=211, time=T0 + 2600,
     text="Eleven years without a restart is the kind of number that makes me distrust my own uptime dashboards.")
item(202, type="comment", by="ilse", parent=101, time=T0 + 900,
     text="Offline support is underrated. Knowing your work is <b>already there</b> matters more than another feature."
          "<p>I wrote about it <a href=\"https:&#x2F;&#x2F;slowweb.example&#x2F;offline\" rel=\"nofollow\">here</a>, "
          "and there is an older thread at <a href=\"https://news.ycombinator.com/item?id=102\">item?id=102</a>.")
item(203, type="comment", by="bram", parent=101, time=T0 + 4000,
     text="Counterpoint: boring software still needs someone who finds it interesting.<p>"
          "<script>alert('never run')</script>The keeper in the story clearly did.")
items[102]["text"] = ("Not the editor or the browser. The <i>small</i> one: a calculator, a clipboard history, a timer."
                      "<p>Mine is a 40-line script that renames screenshots.")
items[102]["kids"] = [231, 232]
item(231, type="comment", by="orrin", parent=102, time=T0 - 1200, text="A unit converter I wrote in 2011. It has no settings.")
item(232, type="comment", by="bram", parent=102, time=T0 - 600, text="<code>cal</code>. Every day, to find out what day it is.")
items[104]["kids"] = [241]
item(241, type="comment", by="tamsin", parent=104, time=T0 - 7000, text="The whole database in the URL is a lovely trick. How large can it get before browsers refuse it?")

item(120, type="job", by="harbourworks", title="Harbourworks is hiring a systems engineer (remote)", time=T0 - 9000,
     url="https://harbour.example/jobs", score=1)
item(121, type="job", by="glyphworks", title="Glyphworks (type tools) is hiring a rasterizer engineer", time=T0 - 30000, score=1,
     text="We make type tools. You would work on the rasterizer.")
item(130, type="poll", by="ilse", title="Poll: Where do you keep your notes?", score=58, time=T0 - 15000, descendants=1,
     parts=[131, 132, 133], kids=[134], text="One answer, the place you actually open.")
item(131, type="pollopt", by="ilse", poll=130, score=41, time=T0 - 15000, text="Plain text files")
item(132, type="pollopt", by="ilse", poll=130, score=23, time=T0 - 15000, text="A notes app")
item(133, type="pollopt", by="ilse", poll=130, score=18, time=T0 - 15000, text="Paper")
item(134, type="comment", by="wren", parent=130, time=T0 - 14000, text="Paper, then a photo of the paper, then never looking at the photo.")

for id, it in items.items():
    put(API + "item/%d.json" % id, it)

top = [s[0] for s in stories]
put(API + "topstories.json", top + [9999])           # (9999: an item Hacker News no longer has)
put(API + "newstories.json", list(reversed(top)))
put(API + "beststories.json", sorted(top, key=lambda i: -items[i]["score"]))
put(API + "askstories.json", [102, 130])
put(API + "showstories.json", [104])
put(API + "jobstories.json", [120, 121])

put(API + "user/wren.json", dict(id="wren", created=T0 - 86400 * 2100, karma=18234,
    about="Keeper of small programs. I write about tides, clocks and software that stays put.<p>"
          "<a href=\"https://saltmarsh.example/\" rel=\"nofollow\">saltmarsh.example</a>",
    submitted=[101, 211, 105, 111, 134]))

def hit(id, story=False, **kw):
    it = items[id]
    h = dict(objectID=str(id), author=it["by"], created_at_i=it["time"])
    if it["type"] == "comment":
        h.update(_tags=["comment", "author_" + it["by"], "story_101"], comment_text=it["text"],
                 story_id=101, story_title=items[101]["title"], parent_id=it["parent"])
    else:
        h.update(_tags=["story", "author_" + it["by"]], title=it["title"], url=it.get("url", ""),
                 points=it["score"], num_comments=it.get("descendants", 0))
    return h

put(ALG + "search?query=tide&tags=story&hitsPerPage=30&page=0",
    dict(hits=[hit(105), hit(111), hit(101)], nbHits=3, nbPages=1, page=0))
put(ALG + "search?query=tools&tags=comment&hitsPerPage=30&page=0",
    dict(hits=[hit(201), hit(211)], nbHits=2, nbPages=1, page=0))
put(ALG + "search?query=&tags=story%2Cauthor_wren&hitsPerPage=30&page=0",
    dict(hits=[hit(101), hit(105), hit(111)], nbHits=3, nbPages=1, page=0))
def page(url, html):
    with open(os.path.join(out, "page_" + re.sub(r"[^A-Za-z0-9.\-]", "_", url) + ".html"), "w", encoding="utf-8") as f:
        f.write(html)
page("https://slowweb.example/offline", """<html><head><title>Offline first</title>
<meta property="og:title" content="Offline first: pages that are already there">
<meta property="og:description" content="Why a page that loads once and stays is worth more than one that is always fresh, and how to build one.">
<meta property="og:site_name" content="The Slow Web"></head><body></body></html>""")
paras = ["The keeper of the Saltmarsh light wrote small programs, and then he left them alone. That, more than any cleverness, is why they are still running.",
  "Boring software is not software without ideas. It is software whose ideas were settled before it was written, so that nothing in it needs to be exciting afterwards.",
  "He kept a notebook of every change, and most pages are empty. An empty page meant the lamp turned, the log was written, and nobody had to think about either.",
  "When the relay failed in the ninth winter he replaced the relay, not the program. The program had never claimed to know anything about relays.",
  "There is a kind of respect in that: for the people who come after, who will have their own winters and would rather not inherit yours."]
page("https://www.saltmarsh.example/boring-software", "<html><head><title>The lighthouse keeper's guide to boring software</title></head><body><nav><a href='/'>Home</a> <a href='/essays'>Essays</a></nav><article><h1>The lighthouse keeper's guide to boring software</h1>" +
     "".join("<p>%s</p>" % x for x in paras) + "<blockquote>Boring is a feature you have to defend.</blockquote><h2>What he kept</h2><ul><li>One binary</li><li>One log</li><li>One notebook</li></ul><p>" + paras[0] + "</p><aside>Subscribe to the newsletter</aside></article><footer>Saltmarsh Light</footer></body></html>")
print("wrote", len(os.listdir(out)), "files to", out)
