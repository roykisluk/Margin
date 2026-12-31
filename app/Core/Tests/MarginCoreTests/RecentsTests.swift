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
    r.update("a") { $0.name = "Growth notes"; $0.folder = "Macro"; $0.pinned = true; $0.repository = "R" }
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

  // MARK: the mirror (`library.json` in the shared folder)

  /// Two devices, each with its own settings, one shared folder.
  func devices() -> (Recents, Recents) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("margin-mirror-" + UUID().uuidString)
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let a = Recents(defaults), b = Recents(UserDefaults(suiteName: "margin-test-" + UUID().uuidString)!)
    a.mirror = folder; b.mirror = folder
    return (a, b)
  }

  func testPaperReachesTheOtherDeviceWithoutItsFileLinks() {
    let (a, b) = devices()
    a.opened(recent("p"))
    a.update("p") { $0.name = "Growth notes"; $0.folder = "Macro"; $0.pinned = true; $0.page = 4 }
    a.sync(); b.sync()
    let got = b.list.first
    XCTAssertEqual(got?.name, "Growth notes")
    XCTAssertEqual(got?.folder, "Macro")
    XCTAssertEqual(got?.pinned, true)
    XCTAssertEqual(got?.page, 4)
    XCTAssertNil(got?.ownFile)   // a.pdf is in a's documents, not b's
    XCTAssertEqual(a.list.first?.ownFile, "p.pdf")   // and a keeps its own
  }

  func testLaterChangeWins() {
    let (a, b) = devices()
    a.opened(recent("p")); a.sync(); b.sync()
    a.update("p") { $0.name = "Old" }
    Thread.sleep(forTimeInterval: 0.01)
    b.update("p") { $0.name = "New" }
    b.sync(); a.sync()
    XCTAssertEqual(a.list.first?.name, "New")
    a.sync(); b.sync()
    XCTAssertEqual(b.list.first?.name, "New")
  }

  func testRemovalReachesTheOtherDeviceAndOpeningAgainBringsItBack() {
    let (a, b) = devices()
    a.opened(recent("p")); a.opened(recent("q")); a.sync(); b.sync()
    XCTAssertEqual(Set(b.list.map(\.id)), ["p", "q"])
    b.remove("p"); b.sync(); a.sync()
    XCTAssertEqual(a.list.map(\.id), ["q"])
    Thread.sleep(forTimeInterval: 0.01)
    a.opened(recent("p")); a.sync(); b.sync()
    XCTAssertEqual(Set(b.list.map(\.id)), ["p", "q"])
  }

  /// As the library does with several papers chosen: each is changed or removed, then one sync.
  func testMovingAndRemovingSeveralReachTheOtherDevice() {
    let (a, b) = devices()
    for id in ["p", "q", "r", "s", "t"] { a.opened(recent(id)) }
    a.sync(); b.sync()
    Thread.sleep(forTimeInterval: 0.01)
    for id in ["p", "q"] { a.update(id) { $0.folder = "Papers" } }
    for id in ["r", "s"] { a.remove(id) }
    a.sync()
    b.update("t") { $0.page = 3 }   // meanwhile there
    b.sync(); a.sync()
    for r in [a, b] {
      XCTAssertEqual(Set(r.list.filter { $0.folder == "Papers" }.map(\.id)), ["p", "q"])
      XCTAssertEqual(Set(r.list.map(\.id)), ["p", "q", "t"])
      XCTAssertEqual(r.list.first { $0.id == "t" }?.page, 3)
      XCTAssertEqual(r.folders, ["Papers"])
    }
  }

  func testNoMirrorFolderNoFile() {
    let r = Recents(defaults)
    r.mirror = FileManager.default.temporaryDirectory.appendingPathComponent("margin-none-" + UUID().uuidString)
    r.opened(recent("p")); r.sync()
    XCTAssertFalse(FileManager.default.fileExists(atPath: r.mirror!.path))
    XCTAssertEqual(r.list.map(\.id), ["p"])
  }

  /// A live deck's folder is on this Mac only, so the other device does not hear of it.
  func testLiveDeckStaysHere() throws {
    let dir = tempDir(), mine = Recents(UserDefaults(suiteName: UUID().uuidString)!), other = Recents(UserDefaults(suiteName: UUID().uuidString)!)
    mine.mirror = dir; other.mirror = dir
    var r = Recent(id: "doc-1", name: "talk", bookmark: nil, ownFile: nil)
    r.live = "doc-1"
    mine.opened(r)
    mine.opened(Recent(id: "p", name: "Paper", bookmark: nil, ownFile: nil))
    mine.sync(); other.sync(); mine.sync()
    XCTAssertEqual(other.list.map(\.id), ["p"])
    XCTAssertEqual(Set(mine.list.map(\.id)), ["p", "doc-1"])
    XCTAssertEqual(mine.list.first { $0.id == "doc-1" }?.live, "doc-1")
  }

  /// The library's file still in iCloud: not waited for, not written over, and merged once it is here.
  func testLibraryStillInICloud() throws {
    let dir = tempDir(), mac = Recents(UserDefaults(suiteName: UUID().uuidString)!), pad = Recents(UserDefaults(suiteName: UUID().uuidString)!)
    mac.mirror = dir; pad.mirror = dir
    pad.opened(Recent(id: "p", name: "Paper", bookmark: nil, ownFile: nil)); pad.sync()
    mac.opened(Recent(id: "m", name: "Mine", bookmark: nil, ownFile: nil))
    var asked = 0
    mac.inCloud = { _ in asked += 1; return asked == 1 }
    let arrived = expectation(description: "arrived")
    mac.sync { mac.sync(); arrived.fulfill() }
    XCTAssertEqual(mac.list.map(\.id), ["m"])
    wait(for: [arrived], timeout: 5)
    XCTAssertEqual(Set(mac.list.map(\.id)), ["m", "p"])
    pad.sync()
    XCTAssertEqual(Set(pad.list.map(\.id)), ["m", "p"])
  }
}
