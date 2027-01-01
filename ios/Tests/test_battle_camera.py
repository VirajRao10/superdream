"""Probe the Enhanced battle lens on macOS with synthetic camera targets."""
from pathlib import Path
import subprocess
import tempfile
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class BattleCamera(unittest.TestCase):
    def test_motion(self):
        lens = (SOURCE / "MoveCamera.swift").read_text().split("extension Encounter {", 1)[0]
        probe = lens + r"""
func target(_ tick: Int, _ x: Float, aspect: Float = 1) -> BattleLens {
  BattleLens(tick: tick, aspect: aspect, center: SIMD3(x, 1, 0), values: SIMD4(x, 0, 0, 2))
}
let start = target(0, 0)
var current = start
for tick in 1...90 {
  var next = target(tick, 1)
  next.follow(current)
  let dx = next.center.x - current.center.x
  let turn = next.values.x - current.values.x
  precondition(dx >= 0 && dx <= 0.15001 && next.center.x <= 1)
  precondition(turn >= 0 && turn <= 0.03201 && next.values.x <= 1)
  if tick == 1 { precondition(dx < 0.07 && turn < 0.014) }
  current = next
}
precondition(current.center.x > 0.999 && current.values.x > 0.999)
// A repeated refresh must not advance the filter. Reset on a cut or rotation.
var duplicate = target(90, -1)
duplicate.follow(current)
precondition(duplicate.center == current.center && duplicate.values == current.values)
var cut = target(105, -2)
cut.follow(current)
precondition(cut.center.x == -2)
var portrait = target(91, 4, aspect: 0.55)
portrait.follow(current)
precondition(portrait.center.x == 4)
// Advancing three ticks together must match three single steps at a fixed goal.
var skipped = target(3, 1)
skipped.follow(start)
var stepped = start
for i in 1...3 {
  var next = target(i, 1)
  next.follow(stepped)
  stepped = next
}
precondition(skipped.center == stepped.center && skipped.values == stepped.values)
let half = target(1, 1).between(start, fraction: 0.5)!
precondition(half.center.x == 0.5 && half.values.x == 0.5)
precondition(target(2, 2).between(start, fraction: 0.5)?.center.x == 1.5)
precondition(target(4, 4).between(start, fraction: 0.5) == nil)
precondition(portrait.between(current, fraction: 0.5) == nil)
var wrap = target(1, -3.13)
wrap.follow(target(0, 3.13))
precondition(wrap.values.x > 3.13 && wrap.values.x < 3.16)
"""
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            swift = folder / "main.swift"
            swift.write_text(probe)
            subprocess.run(["swiftc", swift, "-o", folder/"probe"], check=True)
            subprocess.run([folder/"probe"], check=True, cwd=folder)
