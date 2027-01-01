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

    def test_distance_and_visible_neighbors(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
func grid(_ columns: Int, _ count: Int) -> [Int: CGRect] {
  var frames: [Int: CGRect] = [:]
  for i in 0..<count {
    frames[i] = CGRect(x: i % columns * 160, y: i / columns * 60, width: 156, height: 56)
  }
  return frames
}
for (y, n) in [(0, 0), (23, 0), (24, 1), (80, 1), (96, 2), (168, 3), (600, 6)] {
  precondition(MenuSwipe.steps(CGPoint(x: 0, y: -y)) == n)
  precondition(MenuSwipe.steps(CGPoint(x: y, y: 1)) == n)
}
let square = grid(2, 4)
func party(_ i: Int) -> MenuSwipe { MenuSwipe("party", i, frames: square) }
for (key, result) in [(16, [1,1,3,3]), (32, [0,0,2,2]), (64, [0,1,0,1]), (128, [2,3,2,3])] {
  for i in 0..<4 {
    precondition(party(i).destination(Int32(key), steps: 1) == result[i])
  }
}
// A downward step on the action sheet crosses two cartridge rows.
// It waits for real cursor movement and never emits A.
var trip = MenuSwipe.Travel(start: party(0), direction: 128, goal: 2)
precondition(trip.pulse(party(0)) == 128)
precondition(trip.pulse(party(0)) == 0)
precondition(trip.pulse(party(0)) == 0)
precondition(trip.pulse(party(1)) == 128)
precondition(trip.pulse(party(2)) == 0)
precondition(trip.pulse(MenuSwipe("other", 2, frames: square)) == nil)
// The Start menu fills columns top to bottom in landscape.
let split = MenuSwipe("start", 0, frames: [0:square[0]!, 1:square[2]!, 2:square[1]!, 3:square[3]!])
precondition(split.destination(16, steps: 1) == 2)
precondition(split.destination(128, steps: 3) == 1)
let stock = MenuSwipe("stock", 9, count: 40)
var list = MenuSwipe.Travel(start: stock, direction: 64, goal: 8)
list.extend(CGPoint(x: 2, y: -170))
precondition(list.goal == 6)
list.extend(CGPoint(x: 2, y: -170))
precondition(list.goal == 6)
list.extend(CGPoint(x: 2, y: 350))
precondition(list.goal == 6)
for i in [9,8,7] {
  precondition(list.pulse(MenuSwipe("stock", i, count: 40)) == 64)
  precondition(list.pulse(MenuSwipe("stock", i, count: 40)) == 0)
}
precondition(list.pulse(MenuSwipe("stock", 6, count: 40)) == 0)
precondition(stock.destination(16, steps: 1) == nil)
precondition(MenuSwipe("sell", 1, count: 4).destination(64, steps: 6) == 0)
let wide = grid(4,4)
let battle = MenuSwipe("battle", 1, frames: wide, route: .grid)
precondition(battle.destination(16, steps: 1) == 2)
let hole = MenuSwipe("moves", 1, frames: grid(2,3), route: .grid)
precondition(hole.key(to: 2) == 32)
let bag = MenuSwipe("bag", 0, frames: [0:square[0]!, 2:square[1]!, 3:square[2]!], route: .grid)
precondition(bag.key(to: 3) == 128)
let answers = MenuSwipe("answer", 1, frames: grid(2,2))
precondition(answers.destination(32, steps: 2) == 0 && answers.key(to: 0) == 64)
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)


    def test_party_sheet_layouts(self):
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        party = (SOURCE / "PartyHUD.swift").read_text()
        sheet = party[party.index("private struct PartySheet"):party.index("final class PartyHUD")]
        program = "import CoreGraphics\n" + swipe + sheet + """
for (width, height) in [(402, 778), (748, 304), (264, 540)] {
  for count in 2...8 {
    let area = CGRect(x: 0, y: 0, width: width, height: height)
    let sheet = PartySheet(area, commands: count, question: count == 2, lines: 0, hasSubject: true)
    let frames = Dictionary(uniqueKeysWithValues: sheet.rows.enumerated().map { ($0, $1) })
    let columns = count == 2 || (count > 3 && width >= 286) ? 2 : 1
    for i in 0..<count {
      let start = MenuSwipe("commands", i, frames: frames)
      if columns == 2 && i % 2 == 0 && i + 1 < count {
        precondition(start.destination(16, steps: 1) == i + 1)
      }
      if columns == 2 && i % 2 == 1 { precondition(start.destination(32, steps: 1) == i - 1) }
      if i + columns < count { precondition(start.destination(128, steps: 1) == i + columns) }
      if i >= columns { precondition(start.destination(64, steps: 1) == i - columns) }
    }
  }
}
"""
        subprocess.run(["swift", "-"], input=program, text=True, check=True)

    def test_mart(self):
        # Use the real shop input handlers with small synthetic cartridge pages.
        controls = (SOURCE / "TouchControls.swift").read_text()
        swipe = controls[controls.index("struct MenuSwipe"):controls.index("struct MenuTapArea")]
        program = "import CoreGraphics\n" + swipe + """
struct Pad { var keys: Int32 = 0, taps: Int32 = 0, digital: Int32 = 0 }
let MarketCounter = 1, MarketBrowse = 2, MarketQuantity = 3, MarketConfirm = 4
let SellBrowse = 5, SellQuantity = 6, SellConfirm = 7
struct Page {
  var mode: Int
  var ready = true, talking = false, waiting = false
  var cursor = 1, pocket = 0, choice = 0
}
"""
        for file, name in [("Market", "MarketMenu"), ("SellMenu", "SellMenu")]:
            text = (SOURCE / (file + ".swift")).read_text()
            program += text[text.index("final class "):text.index("  private(set) var page")]
            program += "  var page: Page?\n"
            program += text[text.index("  private var target:"):text.index("  private var held =")]
            program += "  var held = false, tapped = false, release = false, neutral = true\n"
            i = text.index("  private func cancel()")
            program += text[i:text.index("\n  }", i) + 4] + "\n"
            i = text.index("  func input(_ pad:")
            program += text[i:text.index("\n}", i) + 2] + "\n"
        program += """
let buy = MarketMenu(), sell = SellMenu()
func verify(_ input: (Pad) -> Pad) {
  for (x,y,key) in [(0,45,128), (0,-50,64), (-35,0,32), (50,0,16)] {
    let edge = MenuSwipe.direction(CGPoint(x: x, y: y))!
    precondition(input(Pad(taps: edge)).taps == Int32(key))
    precondition(input(Pad()).taps == 0)
  }
  precondition(input(Pad(taps: 1)).taps == 1)
  precondition(input(Pad()).taps == 0)
}
for mode in [MarketCounter, MarketBrowse, MarketQuantity, MarketConfirm] {
  buy.page = Page(mode: mode)
  verify(buy.input)
}
for mode in [SellBrowse, SellQuantity, SellConfirm] {
  sell.page = Page(mode: mode)
  verify(sell.input)
}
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
