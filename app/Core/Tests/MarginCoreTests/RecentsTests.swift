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

  func testTwentyFirstPushesOutOldest() {
    let r = Recents(defaults)
    for i in 0...20 { r.opened(recent("p\(i)")) }
    XCTAssertEqual(r.list.count, 20)
    XCTAssertEqual(r.list.first?.id, "p20")
    XCTAssertFalse(r.list.contains { $0.id == "p0" })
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
