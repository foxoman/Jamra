## What Jamra looks for while it is closed (and every so often while it is open): new comments
## on the stories the reader follows, and replies to the member's own comments -- told in a
## notification by the app. Its own note in the store ("watch"), apart from the reader's state,
## so the check and the open app never write over each other's work.

import std/[json, tables, strutils]
import model, store, repo, hnhtml

type
  Watch* = object
    followed*: OrderedTable[int, int]   ## story -> the comments it had when last looked at
    titles*: Table[int, string]
    replies*: Table[int, int]           ## the member's comment -> the replies it had
  Notice* = object
    tag*, title*, body*: string
    item*: int

proc loadWatch*(d: Db): Watch =
  try:
    let n = parseJson(d.getNote("watch"))
    for k, v in n{"followed"}: result.followed[parseInt(k)] = v.getInt
    for k, v in n{"titles"}: result.titles[parseInt(k)] = v.getStr
    for k, v in n{"replies"}: result.replies[parseInt(k)] = v.getInt
  except CatchableError: discard

proc saveWatch*(d: Db; w: Watch) =
  var f, t, r = newJObject()
  for k, v in w.followed: f[$k] = %v
  for k, v in w.titles: t[$k] = %v
  for k, v in w.replies: r[$k] = %v
  d.putNote("watch", $(%*{"followed": f, "titles": t, "replies": r}))

proc setFollowed*(path: string; it: Item; on: bool) =
  let d = openStore(path)
  defer: d.close()
  var w = d.loadWatch
  if on:
    w.followed[it.id] = it.descendants
    w.titles[it.id] = it.title
  else:
    w.followed.del it.id
    w.titles.del it.id
  d.saveWatch(w)

proc seen*(path: string; id, comments: int) =
  ## The reader has looked at story `id`: what it has now is known.
  let d = openStore(path)
  defer: d.close()
  var w = d.loadWatch
  if id in w.followed and w.followed[id] != comments:
    w.followed[id] = comments
    d.saveWatch(w)

proc check*(path, member: string): seq[Notice] {.gcsafe.} =
  ## Asks Hacker News about what is followed and about the member's latest comments; what is
  ## new, once (the note is brought up to date).
  let d = openStore(path)
  defer: d.close()
  var w = d.loadWatch
  var changed = false
  if w.followed.len > 0:
    var ids: seq[int]
    for id in w.followed.keys: ids.add id
    let r = d.getItems(ids, poRefresh)
    for id in ids:
      if id in r.items and r.items[id].descendants > w.followed[id]:
        let more = r.items[id].descendants - w.followed[id]
        result.add Notice(tag: "story" & $id, item: id, title: plural(more, "new comment", "new comments"),
                          body: r.items[id].title)
        w.followed[id] = r.items[id].descendants
        changed = true
  if validUser(member):
    let f = d.getRaw("user", member.toLowerAscii, userUrl(member), 0, poRefresh)
    let u = parseUser(f.body, member)
    if u.ok and not u.gone:
      let ids = u.user.submitted[0 ..< min(20, u.user.submitted.len)]
      let r = d.getItems(ids, poRefresh)
      for id in ids:
        if id notin r.items: continue
        let it = r.items[id]
        let n = it.kids.len
        if id in w.replies and n > w.replies[id]:
          let what = if it.kind == ikComment: parseHtml(it.text).preview(90) else: it.title
          result.add Notice(tag: "reply" & $id, item: id, body: what,
                            title: plural(n - w.replies[id], "new reply to you", "new replies to you"))
        if w.replies.getOrDefault(id, -1) != n:
          w.replies[id] = n
          changed = true
  if changed: d.saveWatch(w)
