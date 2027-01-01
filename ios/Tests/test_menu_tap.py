"""Run the actual tap geometry and Start cursor on macOS with synthetic input."""
from pathlib import Path
import subprocess
import unittest

SOURCE = Path(__file__).resolve().parents[1] / "Packages/Emerald/Sources"


@unittest.skipUnless(SOURCE.exists(), "Emerald is absent from this edition")
class MenuTap(unittest.TestCase):
    def test_swipe(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
func key(_ x: CGFloat, _ y: CGFloat) -> Int32? { MenuSwipe.direction(CGPoint(x: x, y: y)) }
precondition(key(0, 0) == nil && key(23, 0) == nil)
precondition(key(32, 30) == nil && key(-40, 40) == nil)
precondition(key(24, 0) == 16 && key(-70, 5) == 32)
precondition(key(-3, -27) == 64 && key(7, 45) == 128)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_buffers_and_cursor(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        area = controls[controls.index("struct MenuTapArea"):controls.index("  static func allows")]
        menu = (SOURCE / "StartMenu.swift").read_text()
        menu = menu[:menu.index("  var caption:")] + "}\n" + menu[menu.index("final class StartMenu"):]
        menu = menu[:menu.index("  func sample()")] + menu[menu.index("  func select(row:"):]
        program = "import CoreGraphics\n" + menu + area + """}
struct Pad { var keys = 0, taps = 0, digital = 0 }
extension StartMenu {
  func sample(cursor: Int, departing: Bool) {
    page = StartMenuPage(rows: [2, 4, 6], trainer: "", cursor: cursor, departing: departing, detail: 0)
  }
}
for safe in [CGRect(x: 0, y: 62, width: 402, height: 778),
             CGRect(x: 62, y: 0, width: 750, height: 381)] {
  let top = CGRect(x: safe.maxX - 56, y: safe.minY + 10, width: 50, height: 50)
  let row = CGRect(x: safe.maxX - 175, y: safe.midY, width: 160, height: 44)
  func allowed(_ x: CGFloat, _ y: CGFloat) -> Bool {
    MenuTapArea.clear(CGPoint(x: x, y: y), in: safe, controls: [top, row])
  }
  precondition(allowed(safe.minX + 45, safe.midY))
  precondition(!allowed(safe.midX, safe.minY + 45))
  precondition(!allowed(top.midX, top.maxY + 17))
  precondition(!allowed(row.midX, row.midY))
  precondition(!allowed(row.minX - 19, row.midY))
  precondition(!allowed(row.maxX + 8, row.maxY + 8))
  precondition(!allowed(row.midX, row.minY - 15))
  precondition(allowed(row.minX - 21, row.midY))
  precondition(!allowed(safe.minX - 1, safe.midY))
}
let start = StartMenu()
start.sample(cursor: 2, departing: false)
start.select(row: start.page!.cursor)
precondition(start.input(Pad()).taps == 1)
precondition(start.input(Pad()).taps == 0)
start.select(row: 2)
precondition(start.input(Pad(taps: 2)).taps == 2)
precondition(start.input(Pad()).taps == 0)
start.sample(cursor: 0, departing: true)
start.select(row: 0)
precondition(start.input(Pad()).taps == 0)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


if __name__ == "__main__":
    unittest.main()
