## Signing in, replying, voting and submitting against a pretend Hacker News: pages shaped as the
## site's are, so what is read from a page and sent back is checked -- not the site itself.
import std/[strutils, uri]
import jamra/account

var sent: seq[string]
var votedUp = false

proc field(body, name: string): string =
  for (k, v) in decodeQuery(body):
    if k == name: return v

proc cookieOf(h: seq[(string, string)]): string =
  for (k, v) in h:
    if k == "Cookie": return v

proc site(meth, url: string; headers: seq[(string, string)]; body: string): WebReply {.nimcall, gcsafe.} =
  {.cast(gcsafe).}:
    doAssert url.startsWith("https://news.ycombinator.com/"), url
    let path = url["https://news.ycombinator.com/".len .. ^1]
    sent.add meth & " " & path & " " & body
    let inside = cookieOf(headers) == "user=wren&abc123"
    let loginPage = "<html><form action=\"login\" method=\"post\"><input type=\"text\" name=\"acct\">" &
                    "<input type=\"password\" name=\"pw\"><input type=\"submit\" value=\"login\"></form></html>"
    if path == "login":
      if field(body, "acct") == "wren" and field(body, "pw") == "tide":
        return WebReply(status: 302, headers: @[("set-cookie", "user=wren&abc123; Expires=x; Secure"),
                                                ("location", "news")])
      return WebReply(status: 200, body: "Bad login.<br><br>" & loginPage)
    if not inside:
      if meth == "POST" or path.startsWith("submit") or path.startsWith("vote"):
        return WebReply(status: 302, headers: @[("location", "login?goto=news")])
    if path == "item?id=101":
      var page = "<html><a id='up_101' href='vote?id=101&amp;how=up&amp;auth=tok9&amp;goto=item%3Fid%3D101'>" &
                 "<div class='votearrow'></div></a>"
      if votedUp: page.add "<a id='un_101' class='clicky' href='vote?id=101&amp;how=un&amp;auth=tok9&amp;goto=item%3Fid%3D101'>unvote</a>"
      if inside:
        page.add "<form action=\"comment\" method=\"post\"><input type=\"hidden\" name=\"parent\" value=\"101\">" &
                 "<input type=\"hidden\" name=\"goto\" value=\"item?id=101\"><input type=\"hidden\" name=\"hmac\" " &
                 "value=\"h&amp;1\"><textarea name=\"text\" rows=\"8\"></textarea><input type=\"submit\" " &
                 "value=\"add comment\"></form>"
      return WebReply(status: 200, body: page & "</html>")
    if path == "reply?id=201":
      return WebReply(status: 200, body: "<form method=post action=comment><input type=hidden name=parent value=201>" &
                      "<input type=hidden name=hmac value=h2><textarea name=text></textarea></form>")
    if path == "item?id=300":
      return WebReply(status: 200, body: "<html>no arrows here</html>")
    if path == "comment":
      if field(body, "text") == "fast": return WebReply(status: 200, body: "You're posting too fast. Please slow down. Thanks.")
      doAssert field(body, "hmac") in ["h&1", "h2"], body
      return WebReply(status: 302, headers: @[("location", "item?id=101")])
    if path.startsWith("vote?id=101&how=up&auth=tok9"):
      votedUp = true
      return WebReply(status: 302, headers: @[("location", "item?id=101")])
    if path.startsWith("vote?id=101&how=un&auth=tok9"):
      votedUp = false
      return WebReply(status: 302, headers: @[("location", "item?id=101")])
    if path == "edit?id=555":
      return WebReply(status: 200, body: "<form method=post action=xedit><input type=hidden name=id value=555>" &
                      "<input type=hidden name=hmac value=e1><textarea name=text>old</textarea></form>")
    if path == "xedit": return WebReply(status: 302, headers: @[("location", "item?id=555")])
    if path == "delete-confirm?id=555":
      return WebReply(status: 200, body: "<form method=post action=xdelete><input type=hidden name=id value=555>" &
                      "<input type=hidden name=hmac value=d1><input type=submit name=d value=Yes>" &
                      "<input type=submit name=d value=No></form>")
    if path == "xdelete":
      doAssert field(body, "d") == "Yes" and field(body, "hmac") == "d1"
      return WebReply(status: 302, headers: @[("location", "news")])
    if path == "favorites?id=wren":
      return WebReply(status: 200, body: "<tr class='athing submission' id='101'><td></td></tr><tr class=\"athing\" id=\"105\">")
    if path == "submit":
      return WebReply(status: 200, body: "<form method=\"post\" action=\"/r\"><input type=\"hidden\" name=\"fnid\" value=\"f77\">" &
                      "<input type=\"hidden\" name=\"fnop\" value=\"submit-page\"><input type=\"text\" name=\"title\" value=\"\">" &
                      "<input type=\"url\" name=\"url\" value=\"\"><textarea name=\"text\"></textarea></form>")
    if path == "r":
      doAssert field(body, "fnid") == "f77" and field(body, "fnop") == "submit-page"
      return WebReply(status: 302, headers: @[("location", "newest")])
    WebReply(status: 404, body: "Unknown.")

useWebCall(site)

let bad = login("wren", "wrong")
doAssert not bad.session.signedIn and "not right" in bad.error
let ok = login("wren", "tide")
doAssert ok.error == "" and ok.session.cookie == "wren&abc123"
let s = ok.session

doAssert reply(s, 101, false, "A comment & more") == ""
doAssert "text=A+comment+%26+more" in sent[^1] and "parent=101" in sent[^1] and "hmac=h%261" in sent[^1]
doAssert reply(s, 201, true, "A reply") == "" and "parent=201" in sent[^1]
doAssert "too fast" in reply(s, 101, false, "fast")
doAssert reply(s, 101, false, "  ") != ""
doAssert "no longer" in unvote(s, 101)          # (nothing voted yet: nothing to take back)
doAssert upvote(s, 101) == "" and votedUp
doAssert unvote(s, 101) == "" and not votedUp
doAssert "no longer" in unvote(s, 101)
doAssert "no vote" in upvote(s, 300)
doAssert submit(s, "A title", "https://example.com/a", "") == "" and "title=A+title" in sent[^1]
doAssert submit(s, "", "https://example.com/a", "") != ""
doAssert submit(s, "A title", "ftp://x", "") != "" and submit(s, "A title", "", "") != ""
doAssert editComment(s, 555, "new words") == "" and "text=new+words" in sent[^1] and "hmac=e1" in sent[^1]
doAssert deleteComment(s, 555) == ""
doAssert memberList(s, "favorites").ids == @[101, 105]
# a session that is over, and no session
let old = Session(user: "wren", cookie: "gone")
doAssert reply(old, 101, false, "hello").startsWith("Hacker News does not offer") or reply(old, 101, false, "hello") == SignedOut
doAssert submit(old, "A title", "https://example.com/a", "") == SignedOut
doAssert upvote(Session(), 101) == "Not signed in."
# the password went to the login form only
for line in sent:
  if "tide" in line or "wrong" in line: doAssert line.startsWith("POST login "), line
echo "account: ok"
