# Package
version       = "0.8.22"
author        = "Sultan Al Isaiee (@foxoman)"
description   = "Jamra: a Hacker News reader made with Retro Nim UI (retroui) in its flat Harmony look"
license       = "MIT"
srcDir        = "src"
bin           = @["jamra"]

# Dependencies
requires "nim >= 2.4.4"
requires "retroui >= 0.99.50"

task test, "Run the core's tests (no window)":
  exec "nim c -r --hints:off tests/tcore.nim"
  exec "nim c -r --hints:off tests/taccount.nim"

task fixtures, "Write the recorded data again (tests/fixtures)":
  exec "python3 tools/makefixtures.py"
