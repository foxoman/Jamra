## Hacker News's HTML -- a story's text, a comment, a biography -- read into a document that can do
## nothing: paragraphs, quotations, lists, headings and code, their words plain, bold, italic,
## struck, monospaced or a link that passed `safeLink`. Scripts, styles, frames, embedded objects,
## forms, SVG and MathML are left out with all that is in them; a picture is its alternative text;
## a table is its rows as lines.
##
## The document is then written back as the small, fixed HTML the kit's own `htmlBlock` lays out
## (`toHtml`) -- nothing of the source's markup reaches it -- or as plain text (`plainText`).

import std/[strutils, unicode]
import retroui/htmldom
import model

type
  Span* = object
    text*: string
    bold*, italic*, mono*, strike*: bool
    link*: string
  BlockKind* = enum bkPara, bkQuote, bkCode, bkItem, bkHeading
  Block* = object
    kind*: BlockKind
    spans*: seq[Span]
    code*: string            ## (bkCode: its source, as written)
    depth*: int              ## (bkItem: how deep its list is, from 1)
    number*: int             ## (bkItem: its number in an ordered list; 0 a bullet)
  Doc* = object
    blocks*: seq[Block]
    truncated*: bool         ## the source was past a limit: what came before it is here

const
  MaxSource* = 256 * 1024
  MaxNodes* = 4096
  MaxDepth* = 32
  Skipped = ["script", "style", "iframe", "frame", "frameset", "object", "embed", "applet", "form",
             "svg", "math", "template", "noscript", "head", "title", "audio", "video", "canvas",
             "select", "textarea", "button"]

proc decodeText*(s: string): string =
  ## `s` with its entities as the characters they stand for.
  if '&' in s: decodeEntities(s) else: s

proc tagAttr*(tag, name: string): string =
  ## The value of attribute `name` in the text of a tag.
  let low = tag.toLowerAscii
  var i = 0
  while true:
    i = low.find(name, i)
    if i < 0: return ""
    let before = if i == 0: ' ' else: low[i - 1]
    var j = i + name.len
    if before in {' ', '\t', '\n', '"', '\''} and j < low.len and low[j] == '=':
      inc j
      if j < tag.len and tag[j] in {'"', '\''}:
        let q = tag[j]
        let e = tag.find(q, j + 1)
        if e < 0: return ""
        return decodeEntities(tag[j + 1 ..< e], inAttr = true)
      var e = j
      while e < tag.len and tag[e] notin {' ', '>', '\t', '\n'}: inc e
      return decodeEntities(tag[j ..< e], inAttr = true)
    i = j

type
  Tag = object
    name: string
    closing, selfClosing: bool
    href, alt: string

proc readTag(s: string; i: var int): Tag =
  ## The tag at `s[i]` ('<'); `i` is left after its '>'.
  var j = i + 1
  if j < s.len and s[j] == '/':
    result.closing = true
    inc j
  let a = j
  while j < s.len and s[j] in {'a'..'z', 'A'..'Z', '0'..'9'}: inc j
  result.name = s[a ..< j].toLowerAscii
  # attributes
  while j < s.len and s[j] != '>':
    while j < s.len and s[j] in {' ', '\t', '\n', '\r', '/'}:
      if s[j] == '/' and j + 1 < s.len and s[j + 1] == '>': result.selfClosing = true
      inc j
    if j >= s.len or s[j] == '>': break
    let n0 = j
    while j < s.len and s[j] notin {'=', '>', ' ', '\t', '\n', '\r', '/'}: inc j
    let an = s[n0 ..< j].toLowerAscii
    var av = ""
    while j < s.len and s[j] in {' ', '\t', '\n', '\r'}: inc j
    if j < s.len and s[j] == '=':
      inc j
      while j < s.len and s[j] in {' ', '\t', '\n', '\r'}: inc j
      if j < s.len and s[j] in {'"', '\''}:
        let q = s[j]
        inc j
        let v0 = j
        while j < s.len and s[j] != q: inc j
        av = s[v0 ..< j]
        if j < s.len: inc j
      else:
        let v0 = j
        while j < s.len and s[j] notin {' ', '\t', '\n', '\r', '>'}: inc j
        av = s[v0 ..< j]
    elif j == n0: inc j          # (a stray character: step over it)
    case an
    of "href": result.href = (if '&' in av: decodeEntities(av, inAttr = true) else: av)
    of "alt": result.alt = decodeText(av)
    else: discard
  if j < s.len: inc j
  i = j

type
  Fmt = object
    bold, italic, mono, strike: int
    links: seq[string]
  Builder = object
    doc: Doc
    cur: Block
    open: bool
    fmt: Fmt
    quote: int               # (inside <blockquote>, how deep)
    lists: seq[int]          # (each open list's next number; 0 a bulleted one)
    inItem, inHeading: bool
    nodes: int

proc flush(b: var Builder) =
  if b.open:
    # trim the spaces at its ends
    while b.cur.spans.len > 0 and b.cur.spans[0].text.strip(trailing = false).len == 0:
      b.cur.spans.delete(0)
    while b.cur.spans.len > 0 and b.cur.spans[^1].text.strip(leading = false).len == 0:
      b.cur.spans.setLen(b.cur.spans.len - 1)
    if b.cur.spans.len > 0:
      b.cur.spans[0].text = b.cur.spans[0].text.strip(trailing = false)
      b.cur.spans[^1].text = b.cur.spans[^1].text.strip(leading = false)
      # a paragraph that starts with '>' is a quotation, as Hacker News's readers write them
      if b.cur.kind == bkPara and b.cur.spans[0].text.startsWith(">") and
         not b.cur.spans[0].text.startsWith(">>"):
        b.cur.kind = bkQuote
        b.cur.spans[0].text = b.cur.spans[0].text[1 .. ^1].strip(trailing = false)
      b.doc.blocks.add b.cur
  b.cur = Block()
  b.open = false

proc start(b: var Builder) =
  if not b.open:
    b.open = true
    b.cur = Block(kind: bkPara)
    if b.inHeading: b.cur.kind = bkHeading
    elif b.inItem and b.lists.len > 0:
      b.cur.kind = bkItem
      b.cur.depth = b.lists.len
      b.cur.number = b.lists[^1]
      if b.lists[^1] > 0: inc b.lists[^1]
      b.inItem = false
    elif b.quote > 0: b.cur.kind = bkQuote

proc addText(b: var Builder; t: string) =
  ## Words of the source (entities decoded, runs of white space one space).
  if t.len == 0: return
  var s = newStringOfCap(t.len)
  var sp = false
  for c in t:
    if c in {' ', '\t', '\n', '\r', '\f'}:
      sp = true
    else:
      if sp: s.add ' '
      sp = false
      s.add c
  if sp: s.add ' '
  if not b.open and s.strip.len == 0: return
  b.start()
  let link = if b.fmt.links.len > 0: b.fmt.links[^1] else: ""
  let sp2 = Span(text: s, bold: b.fmt.bold > 0, italic: b.fmt.italic > 0, mono: b.fmt.mono > 0,
                 strike: b.fmt.strike > 0, link: link)
  if b.cur.spans.len > 0:
    let l = b.cur.spans[^1]
    if l.bold == sp2.bold and l.italic == sp2.italic and l.mono == sp2.mono and
       l.strike == sp2.strike and l.link == sp2.link:
      # (two spaces met where a tag was: one)
      if l.text.endsWith(" ") and s.startsWith(" "): b.cur.spans[^1].text.add s[1 .. ^1]
      else: b.cur.spans[^1].text.add s
      return
  b.cur.spans.add sp2

proc findClose(s: string; name: string; at: int): int =
  ## Where the subtree of the `name` tag that ended at `at` ends: after its closing tag (the
  ## source's end when it has none). Tags of the same name inside it are counted.
  let low = s.toLowerAscii
  var depth = 1
  var i = at
  while i < s.len:
    let o = low.find('<', i)
    if o < 0: return s.len
    if low.continuesWith("</" & name, o):
      dec depth
      let e = low.find('>', o)
      if e < 0: return s.len
      i = e + 1
      if depth == 0: return i
    elif low.continuesWith("<" & name, o) and o + name.len + 1 < low.len and
         low[o + name.len + 1] in {' ', '>', '\t', '\n', '/'}:
      inc depth
      i = o + 1
    else:
      i = o + 1
  s.len

proc parseHtml*(source: string; maxSource = MaxSource; maxNodes = MaxNodes;
                alsoSkipped: openArray[string] = []): Doc =
  ## The document of `source`. Never raises; what is past a limit is dropped and said
  ## (`truncated`). `alsoSkipped`: more elements left out whole (an article's menus and footers).
  var s = source
  var b: Builder
  if s.len > maxSource:
    s.setLen(maxSource)
    b.doc.truncated = true
  var i = 0
  var depth = 0
  while i < s.len:
    if b.nodes >= maxNodes:
      b.doc.truncated = true
      break
    if s[i] != '<':
      var j = s.find('<', i)
      if j < 0: j = s.len
      inc b.nodes
      b.addText(decodeText(s[i ..< j]))
      i = j
      continue
    # a comment, a doctype
    if s.continuesWith("<!--", i):
      let e = s.find("-->", i + 4)
      i = if e < 0: s.len else: e + 3
      continue
    if i + 1 < s.len and s[i + 1] in {'!', '?'}:
      let e = s.find('>', i)
      i = if e < 0: s.len else: e + 1
      continue
    if i + 1 >= s.len or s[i + 1] notin {'a'..'z', 'A'..'Z', '/'}:
      b.addText("<")
      inc i
      continue
    let t = readTag(s, i)
    inc b.nodes
    if t.name.len == 0: continue
    if not t.closing and (t.name in Skipped or t.name in alsoSkipped):
      if not t.selfClosing: i = findClose(s, t.name, i)
      continue
    if t.name == "pre" and not t.closing:
      # code: its text as written, to its closing tag
      b.flush()
      let low = s.toLowerAscii
      var e = low.find("</pre", i)
      let stop = if e < 0: s.len else: e
      var raw = s[i ..< stop]
      # (tags inside it -- <code>, a stray <a> -- are dropped, their text kept)
      var code = newStringOfCap(raw.len)
      var k = 0
      while k < raw.len:
        if raw[k] == '<' and k + 1 < raw.len and raw[k + 1] in {'a'..'z', 'A'..'Z', '/'}:
          let g = raw.find('>', k)
          k = if g < 0: raw.len else: g + 1
        else:
          code.add raw[k]
          inc k
      code = decodeText(code)
      if code.startsWith("\n"): code = code[1 .. ^1]
      b.doc.blocks.add Block(kind: bkCode, code: code)
      if e < 0: i = s.len
      else:
        let g = s.find('>', e)
        i = if g < 0: s.len else: g + 1
      continue
    if not t.closing:
      if depth >= MaxDepth and t.name notin ["br", "hr", "img", "p"]:
        b.doc.truncated = true
        continue
    case t.name
    of "p", "div", "section", "article", "tr", "table", "hr", "dd", "dt", "center":
      b.flush()
    of "br":
      if b.open: b.cur.spans.add Span(text: "\n")
    of "blockquote":
      b.flush()
      if t.closing: b.quote = max(0, b.quote - 1) else: inc b.quote
    of "ul", "ol":
      b.flush()
      if t.closing:
        if b.lists.len > 0: b.lists.setLen(b.lists.len - 1)
      elif b.lists.len < 8: b.lists.add(if t.name == "ol": 1 else: 0)
    of "li":
      b.flush()
      b.inItem = not t.closing
    of "h1", "h2", "h3", "h4", "h5", "h6":
      b.flush()
      b.inHeading = not t.closing
    of "td", "th":
      if t.closing and b.open: b.addText(" · ")
    of "b", "strong":
      if t.closing: b.fmt.bold = max(0, b.fmt.bold - 1) else: inc b.fmt.bold
    of "i", "em", "cite":
      if t.closing: b.fmt.italic = max(0, b.fmt.italic - 1) else: inc b.fmt.italic
    of "code", "tt", "kbd", "samp":
      if t.closing: b.fmt.mono = max(0, b.fmt.mono - 1) else: inc b.fmt.mono
    of "s", "strike", "del":
      if t.closing: b.fmt.strike = max(0, b.fmt.strike - 1) else: inc b.fmt.strike
    of "a":
      if t.closing:
        if b.fmt.links.len > 0: b.fmt.links.setLen(b.fmt.links.len - 1)
      elif b.fmt.links.len < 4:
        b.fmt.links.add safeLink(t.href)
    of "img":
      if t.alt.strip.len > 0: b.addText("[" & t.alt.strip & "]")
    else: discard
    if t.name notin ["br", "hr", "img"] and not t.selfClosing:
      if t.closing: depth = max(0, depth - 1) else: inc depth
  b.flush()
  b.doc

proc plainText*(blk: Block): string =
  if blk.kind == bkCode: return blk.code
  for s in blk.spans: result.add s.text

proc plainText*(d: Doc): string =
  ## The document's words, a blank line between its parts.
  for i, blk in d.blocks:
    if i > 0: result.add "\n\n"
    case blk.kind
    of bkQuote: result.add "> " & blk.plainText
    of bkItem: result.add (if blk.number > 0: $blk.number & ". " else: "- ") & blk.plainText
    else: result.add blk.plainText

proc esc(s: string): string =
  result = newStringOfCap(s.len + 8)
  for c in s:
    case c
    of '&': result.add "&amp;"
    of '<': result.add "&lt;"
    of '>': result.add "&gt;"
    of '"': result.add "&quot;"
    of '\n': result.add "<br>"
    else: result.add c

proc marked(s, needle, mark: string; left: var int): string =
  ## `s` escaped, each place `needle` is in it (any case) in a marked span -- `left` more at most.
  if needle.len == 0 or left <= 0: return esc(s)
  let low = s.toLowerAscii
  let nl = needle.toLowerAscii
  var i = 0
  while i < s.len:
    let j = if left > 0: low.find(nl, i) else: -1
    if j < 0:
      result.add esc(s[i .. ^1])
      break
    result.add esc(s[i ..< j])
    result.add "<span style=\"" & mark & "\">" & esc(s[j ..< j + nl.len]) & "</span>"
    dec left
    i = j + nl.len

type HtmlColors* = object
  text*, muted*, link*, rule*, mark*, markText*, codeBack*: string   ## (#rrggbb)
  dir*: string               ## ("ltr", "rtl": the side a text starts from)
  font*: string              ## ("" the interface's own; "serif", "monospace")

proc toHtml*(blocks: openArray[Block]; c: HtmlColors; sizePx, linePercent: int;
             needle = ""): string =
  ## The blocks as the HTML `htmlBlock` lays out, in the reader's colors,
  ## type size and line spacing; `needle`'s places marked (128 at most).
  var left = 128
  let mark = "background-color:" & c.mark & ";color:" & c.markText
  result = "<div dir=\"" & c.dir & "\" style=\"direction:" & c.dir & ";text-align:" &
           (if c.dir == "rtl": "right" else: "left") & ";color:" & c.text & ";font-size:" & $sizePx & "px;line-height:" &
           $linePercent & "%" & (if c.font.len > 0: ";font-family:" & c.font else: "") & "\">"
  for blk in blocks:
    var inner = ""
    for s in blk.spans:
      var t = marked(s.text, needle, mark, left)
      if s.mono: t = "<code style=\"background-color:" & c.codeBack & "\">" & t & "</code>"
      if s.bold: t = "<b>" & t & "</b>"
      if s.italic: t = "<i>" & t & "</i>"
      if s.strike: t = "<s>" & t & "</s>"
      if s.link.len > 0:
        t = "<a href=\"" & esc(s.link) & "\" style=\"color:" & c.link & "\">" & t & "</a>"
      inner.add t
    case blk.kind
    of bkPara: result.add "<p style=\"margin:0 0 10px 0\">" & inner & "</p>"
    of bkHeading: result.add "<p style=\"margin:4px 0 10px 0\"><b>" & inner & "</b></p>"
    of bkQuote:
      result.add "<div style=\"margin:0 0 10px 0;padding:2px 0 2px 12px;border-left:3px solid " &
                 c.rule & ";color:" & c.muted & "\">" & inner & "</div>"
    of bkItem:
      let bullet = if blk.number > 0: $blk.number & "." else: "•"
      result.add "<table cellpadding=\"0\" cellspacing=\"0\" style=\"margin:0 0 6px " &
                 $((blk.depth - 1) * 18) & "px\"><tr><td valign=\"top\" width=\"22\" style=\"color:" &
                 c.muted & "\">" & bullet & "</td><td>" & inner & "</td></tr></table>"
    of bkCode:
      result.add "<pre style=\"white-space:pre-wrap;margin:0;font-size:" & $(sizePx - 1) & "px\">" &
                 marked(blk.code, needle, mark, left).replace("<br>", "\n") & "</pre>"
  result.add "</div>"

proc matches*(d: Doc; needle: string): bool =
  ## `needle` (lower case) is in the document's words, in any case -- across its spans too.
  if needle.len == 0: return false
  for blk in d.blocks:
    if needle in blk.plainText.toLowerAscii: return true
  false

proc preview*(d: Doc; most = 160): string =
  ## Its first words on one line.
  for blk in d.blocks:
    if result.len > 0: result.add ' '
    result.add blk.plainText.replace('\n', ' ')
    if result.len >= most: break
  if result.runeLen > most: result = result.runeSubStr(0, most) & "…"
