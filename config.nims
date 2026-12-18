# Jamra's build settings. retroui from a clone beside this folder when there is one
# (../retroui), else the installed package.
import std/os
let kit = thisDir() / ".." / "retroui" / "src"
if dirExists(kit): switch("path", kit)
switch("path", thisDir() / "src")
switch("define", "useMalloc")
switch("mm", "orc")
switch("threads", "on")
