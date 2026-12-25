import XCTest
@testable import MarginCore

final class DocumentsTests: XCTestCase {
  let all = ["Talks/labor/main.typ", "Talks/labor/appendix.typ", "Lectures/Botany/syllabus.tex", "notes.typ",
             "Talks/Archive/growth/main.typ", "packages/slides/examples/demo.typ", "packages/slides/themes/plain.typ",
             "packages/slides/sources/logo.typ", ".cache/draft.tex", "Lectures/Botany/archived.tex"]

  func opened(_ document: String, _ at: Double, name: String? = nil) -> Recent {
    var r = Recent(id: documentID(document), name: name ?? documentName(document), bookmark: nil, ownFile: nil,
                   openedAt: Date(timeIntervalSince1970: at))
    r.document = document
    return r
  }

  func shown(_ groups: [DocumentGroup]) -> [String] { groups.map { "\($0.title): " + $0.rows.map(\.name).joined(separator: ", ") } }

  func testGroupsByFolderAndLeavesAsideWhatIsNotWorkedOn() {
    XCTAssertEqual(shown(documentGroups(all, library: [])),
                   ["No Folder: notes", "Lectures › Botany: archived, syllabus", "Talks › labor: appendix, labor"])
    XCTAssertEqual(documentGroups(all, library: [], showAll: true).flatMap(\.rows).map(\.path).sorted(), all.sorted())
  }

  func testRecentFirstFiveAtMostAndNotTwice() {
    let many = (1...7).map { "Talks/t\($0)/talk\($0).typ" }
    let library = many.enumerated().map { opened($1, Double($0)) }
      + [opened("Talks/gone.typ", 99), Recent(id: "p", name: "A paper", bookmark: nil, ownFile: nil)]   // not the relay's: left out
    let groups = documentGroups(many, library: library)
    XCTAssertEqual(shown(groups), ["Recent: talk7, talk6, talk5, talk4, talk3", "Talks › t1: talk1", "Talks › t2: talk2"])
  }

  func testRecentKeepsTheLibrarysNameAndShowsOneFromAnArchive() {
    let library = [opened("Talks/Archive/growth/main.typ", 1, name: "Job talk")]
    XCTAssertEqual(documentGroups(all, library: library).first,
                   DocumentGroup(title: "Recent", rows: [DocumentRow(path: "Talks/Archive/growth/main.typ", name: "Job talk")]))
    XCTAssertEqual(shown(documentGroups(all, library: library, search: "job")), ["Recent: Job talk"])
  }

  func testSearchLooksThroughEverythingByNameAndPath() {
    func paths(_ s: String) -> [String] { documentGroups(all, library: [], search: s).flatMap(\.rows).map(\.path) }
    XCTAssertEqual(paths("GROWTH"), ["Talks/Archive/growth/main.typ"])
    XCTAssertEqual(paths("slides demo "), ["packages/slides/examples/demo.typ"])   // every word, in any order
    XCTAssertEqual(paths("draft"), [".cache/draft.tex"])
    XCTAssertEqual(paths("nowhere"), [])
    XCTAssertEqual(documentGroups(all, library: [], search: "  "), documentGroups(all, library: []))   // blank is no search
  }
}
