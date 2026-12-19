import UIKit
import MarginCore

/// This PDF's questions, as in the web reader's list: by page, then down the page; each with its mark's number, its
/// page and the first line of its question. The open one is selected. Tapping one calls `onPick`.
final class Sidebar: UITableView, UITableViewDataSource, UITableViewDelegate {
  let marks: PageMarks
  var onPick: (Question) -> Void = { _ in }
  private var list: [Question] = []

  init(marks: PageMarks) {
    self.marks = marks
    super.init(frame: .zero, style: .plain)
    dataSource = self
    delegate = self
    backgroundColor = .clear
    register(UITableViewCell.self, forCellReuseIdentifier: "q")
    accessibilityIdentifier = "sidebar"
    let empty = UILabel()
    empty.text = "No questions yet. Select text or draw a box, then Ask Claude."
    empty.numberOfLines = 0
    empty.textAlignment = .center
    empty.textColor = .secondaryLabel
    empty.font = .preferredFont(forTextStyle: .footnote)
    backgroundView = empty
  }

  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    backgroundView?.frame = bounds.insetBy(dx: 24, dy: 0)
  }

  func reload() {
    list = marks.questions.sorted(by: PageMarks.reading)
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
    c.image = Self.badge(i.row + 1)   // the list is in reading order, as the numbers are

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

  /// The mark's number on its blue tab, drawn here: SF Symbols' numbered squares stop at 50, and numbers now count
  /// through the whole document.
  static func badge(_ n: Int) -> UIImage {
    let text = NSAttributedString(string: "\(n)", attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                                                               .foregroundColor: UIColor.white])
    let size = CGSize(width: max(22, text.size().width + 10), height: 22)
    return UIGraphicsImageRenderer(size: size).image { _ in
      PageMarks.Mark.blue.setFill()
      UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 5).fill()
      let t = text.size()
      text.draw(at: CGPoint(x: (size.width - t.width) / 2, y: (size.height - t.height) / 2))
    }.withRenderingMode(.alwaysOriginal)
  }
}
