## Signing in to Hacker News, replying, voting and submitting.
##
## Hacker News has no API for these: like every other client, Jamra does what the web site's own
## pages do -- it posts their forms. So nothing here is a promise of Hacker News's: when it
## changes a page, a proc here says what it could not find and nothing is sent.
##
## - Only `https://news.ycombinator.com/` is ever asked, never another host, never plain http.
## - The password goes to its login form once and is not kept: what is kept is the session it
##   answers with (`Session.cookie`), by the app, in the system's keyring (`retroui/secrets`).
## - A form's fields are read from the page that has it, not written here: its hidden fields go
##   back as they came.
##
## Every proc waits for the network: call them from a worker (`job`).

import std/[strutils, uri]
import retroui/[http, htmldom]
import hnhtml

const
  Site* = "https://news.ycombinator.com/"

type
  Session* = object
    user*, cookie*: string
  WebReply* = object
    status*: int
    headers*: seq[(string, string)]
    body*, error*: string
  WebCall* = proc (meth, url: string; headers: seq[(string, string)]; body: string): WebReply {.nimcall, gcsafe.}
  Form* = object
    found*: bool
    action*: string
    fields*: seq[(string, string)]   ## its inputs with a name, as the page had them
    areas*: seq[string]              ## its text areas' names

proc signedIn*(s: Session): bool = s.user.len > 0 and s.cookie.len > 0

proc netCall(meth, url: string; headers: seq[(string, string)]; body: string): WebReply {.nimcall, gcsafe.} =
  let r = httpRequest(meth, url, headers, body, timeoutSec = 25, followRedirects = false)
  WebReply(status: r.status, headers: r.headers, body: r.body, error: r.error)

var webCall: WebCall = netCall

proc useWebCall*(c: WebCall) =
  ## Another way to ask the site (the tests' pretend one). nil: the network.
  webCall = if c == nil: netCall else: c

proc ask(meth, path: string; cookie = ""; form: openArray[(string, string)] = []): WebReply {.gcsafe.} =
  var headers = @[("Accept", "text/html")]
  if cookie.len > 0: headers.add ("Cookie", "user=" & cookie)
  var body = ""
  if meth == "POST":
    headers.add ("Content-Type", "application/x-www-form-urlencoded")
    body = encodeQuery(form, usePlus = true)
  var c: WebCall
  {.cast(gcsafe).}: c = webCall
  result = c(meth, Site & path.strip(chars = {'/'}, trailing = false), headers, body)
  if result.error.len == 0 and result.status == 0: result.error = "No answer from Hacker News."

# ---- reading its pages ----------------------------------------------------------------------------

proc formWith*(html, field: string): Form =
  ## The form of the page that has an input or a text area named `field`.
  let low = html.toLowerAscii
  var at = 0
  while true:
    let a = low.find("<form", at)
    if a < 0: return
    var e = low.find("</form", a)
    if e < 0: e = html.len
    let headEnd = html.find('>', a)
    if headEnd < 0 or headEnd > e: return
    var f = Form(action: tagAttr(html[a .. headEnd], "action"))
    var i = headEnd
    var has = false
    while true:
      let t = low.find('<', i + 1)
      if t < 0 or t >= e: break
      let te = html.find('>', t)
      if te < 0: break
      let tag = html[t .. te]
      if low.continuesWith("<input", t):
        let n = tagAttr(tag, "name")
        if n.len > 0:
          if tagAttr(tag, "type").toLowerAscii != "submit": f.fields.add (n, tagAttr(tag, "value"))
          if n == field: has = true
      elif low.continuesWith("<textarea", t):
        let n = tagAttr(tag, "name")
        if n.len > 0:
          f.areas.add n
          if n == field: has = true
      i = te
    if has:
      f.found = true
      return f
    at = e

proc sessionOf(r: WebReply): string =
  ## The `user` cookie an answer sets.
  for (k, v) in r.headers:
    if k.toLowerAscii == "set-cookie" and v.startsWith("user="):
      var e = v.find(';')
      if e < 0: e = v.len
      return v[5 ..< e]

proc sayOf(body: string): string =
  ## What a page of the site says, shortly: its refusals are a line of plain words.
  result = hnhtml.parseHtml(body).preview(220).strip
  if result.len == 0: result = "Hacker News did not say why."

proc wantsLogin(r: WebReply): bool =
  ## The answer is the login page (or leads there): the session is over.
  if r.status in 300 .. 399:
    for (k, v) in r.headers:
      if k.toLowerAscii == "location" and "login" in v: return true
    return false
  formWith(r.body, "acct").found

const SignedOut* = "Hacker News asks you to sign in again."

# ---- what a member does ---------------------------------------------------------------------------

proc login*(user, password: string): tuple[session: Session, error: string] {.gcsafe.} =
  ## Signs in. The password is sent to the site's login form and to nothing else.
  let r = ask("POST", "login", form = [("acct", user), ("pw", password), ("goto", "news")])
  if r.error.len > 0: return (Session(), r.error)
  let c = sessionOf(r)
  if c.len > 0 and r.status in 300 .. 399:
    return (Session(user: user, cookie: c), "")
  let low = r.body.toLowerAscii
  if "bad login" in low: return (Session(), "The name or the password is not right.")
  if "captcha" in low or "validation required" in low:
    return (Session(), "Hacker News wants a check that only its own page can show. Sign in once in the " &
                       "browser from this network, then try here again.")
  (Session(), if r.status == 200: sayOf(r.body) else: "HTTP " & $r.status)

proc sendForm(s: Session; page, field: string; values: openArray[(string, string)]): string {.gcsafe.} =
  ## Gets `page`, fills the form that has `field` with `values` and posts it: "" when the site
  ## took it, else why not.
  if not s.signedIn: return "Not signed in."
  let p = ask("GET", page, s.cookie)
  if p.error.len > 0: return p.error
  if wantsLogin(p): return SignedOut
  let f = formWith(p.body, field)
  if not f.found: return "Hacker News does not offer that here: " & sayOf(p.body)
  var fields: seq[(string, string)]
  for (k, v) in f.fields:
    var mine = false
    for (vk, _) in values:
      if vk == k: mine = true
    if not mine: fields.add (k, v)
  for kv in values: fields.add kv
  let action = if f.action.len > 0: f.action else: page
  if "://" in action and not action.startsWith(Site): return "The form leads away from Hacker News: not sent."
  let r = ask("POST", action.replace(Site, ""), s.cookie, fields)
  if r.error.len > 0: return r.error
  if wantsLogin(r): return SignedOut
  if r.status in 300 .. 399: return ""
  if r.status == 200:
    # (the page again with the form still on it, or a line of words: it was not taken)
    return sayOf(r.body)
  "HTTP " & $r.status

proc reply*(s: Session; parent: int; isComment: bool; text: string): string {.gcsafe.} =
  ## Adds a comment under story `parent`, or a reply under comment `parent`.
  if text.strip.len == 0: return "There is nothing to post."
  let first = if isComment: "reply?id=" & $parent else: "item?id=" & $parent
  result = sendForm(s, first, "text", [("text", text)])
  if result.startsWith("Hacker News does not offer that here") and not isComment:
    let again = sendForm(s, "reply?id=" & $parent, "text", [("text", text)])
    if again.len == 0: result = ""

proc vote(s: Session; id: int; how, none: string): string {.gcsafe.} =
  ## Follows the link the item's page gives this member to vote `how` ("up", "un") on `id`.
  if not s.signedIn: return "Not signed in."
  let p = ask("GET", "item?id=" & $id, s.cookie)
  if p.error.len > 0: return p.error
  if wantsLogin(p): return SignedOut
  let mark = "vote?id=" & $id & "&amp;how=" & how
  var a = p.body.find(mark)
  var raw = ""
  if a >= 0:
    var e = a
    while e < p.body.len and p.body[e] notin {'\'', '"', ' ', '>'}: inc e
    raw = decodeEntities(p.body[a ..< e], inAttr = true)
  if raw.len == 0 or "auth=" notin raw: return none
  let r = ask("GET", raw, s.cookie)
  if r.error.len > 0: return r.error
  if wantsLogin(r): return SignedOut
  if r.status in 200 .. 399: "" else: "HTTP " & $r.status

proc upvote*(s: Session; id: int): string {.gcsafe.} =
  ## Votes item `id` up, by the link its page gives this member for it.
  vote(s, id, "up", "There is no vote to give here: already voted, your own, or closed.")

proc unvote*(s: Session; id: int): string {.gcsafe.} =
  ## Takes the member's vote on item `id` back (Hacker News allows it for about an hour).
  vote(s, id, "un", "This vote can no longer be taken back: Hacker News allows it for about an hour.")

proc editComment*(s: Session; id: int; text: string): string {.gcsafe.} =
  ## Changes the member's own comment `id` (while Hacker News still lets it be changed).
  if text.strip.len == 0: return "There is nothing to post."
  sendForm(s, "edit?id=" & $id, "text", [("text", text)])

proc deleteComment*(s: Session; id: int): string {.gcsafe.} =
  ## Deletes the member's own comment `id` (while Hacker News still lets it be deleted).
  sendForm(s, "delete-confirm?id=" & $id, "hmac", [("d", "Yes")])

proc memberList*(s: Session; which: string): tuple[ids: seq[int], error: string] {.gcsafe.} =
  ## The member's "favorites" (stories; public) or "upvoted" (their own eyes only): the items'
  ## ids as the site's page lists them, the first page.
  if s.user.len == 0: return (@[], "Not signed in.")
  let p = ask("GET", which & "?id=" & encodeUrl(s.user), s.cookie)
  if p.error.len > 0: return (@[], p.error)
  if wantsLogin(p): return (@[], SignedOut)
  let low = p.body
  var i = 0
  while true:
    i = low.find("athing", i)
    if i < 0: break
    let a = low.rfind('<', 0, i)
    let e = low.find('>', i)
    if a >= 0 and e > a:
      try:
        let id = parseInt(tagAttr(low[a .. e], "id"))
        if id > 0 and id notin result.ids: result.ids.add id
      except ValueError: discard
    i += 6

proc submit*(s: Session; title, url, text: string): string {.gcsafe.} =
  ## Submits a story: a title with a link, or with a text.
  if title.strip.len == 0: return "A story needs a title."
  if title.len > 80: return "A title can be 80 characters at most."
  if url.strip.len == 0 and text.strip.len == 0: return "A story needs a link or a text."
  if url.strip.len > 0:
    let u = parseUri(url.strip)
    if u.scheme notin ["http", "https"] or u.hostname.len == 0: return "The link is not a web address."
  sendForm(s, "submit", "title", [("title", title.strip), ("url", url.strip), ("text", text)])
