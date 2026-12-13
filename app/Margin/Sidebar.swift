import UIKit
import MarginCore

/// This PDF's questions, as in the web reader's list: by page, then down the page; each with its mark's number, its
/// page and the first line of its question. The open one is selected. Tapping one calls `onPick`; swiping it to the
/// left calls `onClose`.
final class Sidebar: UITableView, UITableViewDataSource, UITableViewDelegate {
  let marks: PageMarks
  var onPick: (Question) -> Void = { _ in }
  var onClose: () -> Void = {}
  private var list: [Question] = []

  init(marks: PageMarks) {
    self.marks = marks
    super.init(frame: .zero, style: .plain)
    dataSource = self
    delegate = self
    backgroundColor = .secondarySystemBackground
    register(UITableViewCell.self, forCellReuseIdentifier: "q")
    accessibilityIdentifier = "sidebar"
    let empty = UILabel()
    empty.text = "No questions yet. Select text or draw a box, then Ask Claude."
    empty.numberOfLines = 0
    empty.textAlignment = .center
    empty.textColor = .secondaryLabel
    empty.font = .preferredFont(forTextStyle: .footnote)
    backgroundView = empty
    let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
    swipe.direction = .left
    addGestureRecognizer(swipe)
  }

  @objc func swiped() { onClose() }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    backgroundView?.frame = bounds.insetBy(dx: 24, dy: 0)
  }

  func reload() {
    list = marks.questions.sorted { ($0.page, $0.rect.y) < ($1.page, $1.rect.y) }
    backgroundView?.isHidden = !list.isEmpty
    reloadData()
    if let i = list.firstIndex(where: { $0.id == marks.openID }) {
      selectRow(at: IndexPath(row: i, section: 0), animated: false, scrollPosition: .none)
    }
  }

  func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { list.count }

  func tableView(_ t: UITableView, cellForRowAt i: IndexPath) -> UITableViewCell {
    let q = list[i.row]
    let cell = t.dequeueReusableCell(withIdentifier: "q", for: i)
    var c = UIListContentConfiguration.subtitleCell()
    c.image = UIImage(systemName: "\(marks.number(q)).square.fill")
    c.imageProperties.tintColor = PageMarks.Mark.blue
    c.text = "Page \(q.page + 1)"
    c.textProperties.font = .preferredFont(forTextStyle: .caption1)
    c.textProperties.color = .secondaryLabel
    let asked = q.turns.first { $0.role == "user" }?.content ?? defaultQuestion
    c.secondaryText = asked.split(separator: "\n").first.map(String.init) ?? asked
    c.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
    c.secondaryTextProperties.numberOfLines = 2
    cell.contentConfiguration = c
    cell.backgroundColor = .clear
    return cell
  }

  func tableView(_ t: UITableView, didSelectRowAt i: IndexPath) { onPick(list[i.row]) }
}
