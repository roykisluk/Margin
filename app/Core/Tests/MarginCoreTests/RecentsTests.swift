import XCTest
@testable import MarginCore

final class RecentsTests: XCTestCase {
  var defaults: UserDefaults!
  override func setUp() {
    defaults = UserDefaults(suiteName: "margin-test-" + UUID().uuidString)!
  }

  func recent(_ id: String, page: Int = 0) -> Recent {
    Recent(id: id, name: id, bookmark: nil, ownFile: id + ".pdf", page: page, y: 0, scale: 0, openedAt: Date())
  }

  func testReopenMovesToTopKeepingPlace() {
    let r = Recents(defaults)
    r.opened(recent("a"))
    r.update("a") { $0.page = 7; $0.y = 120; $0.scale = 1.5 }
    r.opened(recent("b"))
    var again = recent("a")
    again.ownFile = "a 2.pdf"
    let got = r.opened(again)
    XCTAssertEqual(r.list.map(\.id), ["a", "b"])
    XCTAssertEqual(got.page, 7)
    XCTAssertEqual(got.y, 120)
    XCTAssertEqual(got.scale, 1.5)
    XCTAssertEqual(got.ownFile, "a 2.pdf")   // where it is now
    XCTAssertEqual(Recents(defaults).list, r.list)   // saved
  }

  func testKeepsEveryPaper() {
    let r = Recents(defaults)
    for i in 0...40 { r.opened(recent("p\(i)")) }
    XCTAssertEqual(r.list.count, 41)
    XCTAssertEqual(r.list.first?.id, "p40")
  }

  func testNameAndFolderSurviveReopening() {
    let r = Recents(defaults)
    r.opened(recent("a"))
    r.update("a") { $0.name = "Growth notes"; $0.folder = "Macro"; $0.pinned = true }
    r.opened(recent("b"))
    r.update("b") { $0.folder = "Banking" }
    let got = r.opened(recent("a"))   // the same PDF again, from Files or Mail, under its file name
    XCTAssertEqual(got.name, "Growth notes")
    XCTAssertEqual(got.folder, "Macro")
    XCTAssertEqual(got.pinned, true)
    XCTAssertEqual(Recents(defaults).folders, ["Banking", "Macro"])
  }

  func testOldSavedDataStillReads() {   // saved before `folder` existed
    defaults.set(Data(#"[{"id":"a","name":"A","page":3,"y":0,"scale":0,"openedAt":0}]"#.utf8), forKey: Recents.key)
    XCTAssertEqual(Recents(defaults).list.map(\.page), [3])
  }

  func testUnreadableDataGivesEmptyList() {
    defaults.set(Data("not json".utf8), forKey: Recents.key)
    XCTAssertEqual(Recents(defaults).list, [])
  }

  func testRemove() {
    let r = Recents(defaults)
    r.opened(recent("a"))
    r.remove("a")
    XCTAssertEqual(Recents(defaults).list, [])
  }
}
