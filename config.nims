# Jamra's build settings. retroui from a clone beside this folder when there is one
# (../retroui), else the installed package.
import std/os
# ("/" written out: built for Windows from Linux, `/` of std/os would join with "\\")
let kit = thisDir() & "/../retroui/src"
if dirExists(kit): switch("path", kit)
switch("path", thisDir() & "/src")
switch("define", "useMalloc")
switch("mm", "orc")
switch("threads", "on")
# (parts of the kit that Jamra never shows: Markdown pages and the diagrams in them)
switch("define", "retroWithout=markdown,mermaid")
