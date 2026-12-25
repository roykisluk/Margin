import UIKit
import MarginCore

/// This PDF's questions, as in the web reader's list: by page, then down the page; each with its mark's number, its
/// page and the first line of its question. The open one is selected. Tapping one calls `onPick`. In a document that Claude
/// edits, its edits come first, the newest on top: what was sent, and what Claude changed or asked.
final class Sidebar: UITableView, UITableViewDataSource, UITableViewDelegate {
  let marks: PageMarks
  var onPick: (Question) -> Void = { _ in }
  var edits: () -> [EditTalk] = { [] }, onEdit: (EditTalk) -> Void = { _ in }, onUndo: (String) -> Void = { _ in }
  private var list: [Question] = [], talks: [EditTalk] = []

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
    talks = edits().reversed()
    backgroundView?.isHidden = !(list.isEmpty && talks.isEmpty)
    reloadData()
    if let i = list.firstIndex(where: { $0.id == marks.openID }) {
      selectRow(at: IndexPath(row: i, section: 1), animated: false, scrollPosition: .none)
    }
  }

  func numberOfSections(in t: UITableView) -> Int { 2 }
  func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { s == 0 ? talks.count : list.count }
  func tableView(_ t: UITableView, titleForHeaderInSection s: Int) -> String? {
    talks.isEmpty || s == 1 && list.isEmpty ? nil : ["Edits", "Questions"][s]
  }

  /// With margins of its own: the table's plain header stood flush with the column's edge.
  func tableView(_ t: UITableView, viewForHeaderInSection s: Int) -> UIView? {
    guard let title = tableView(t, titleForHeaderInSection: s) else { return nil }
    var c = UIListContentConfiguration.header()
    c.text = title
    c.axesPreservingSuperviewLayoutMargins = []
    c.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16)
    let v = UITableViewHeaderFooterView()
    v.contentConfiguration = c
    return v
  }

  /// "Page 3 · Changed", what was sent, and Claude's last words; Undo while the last edit can be taken back.
  private func cell(_ e: EditTalk, _ cell: UITableViewCell) -> UITableViewCell {
    let last = e.turns.last { $0.role == "assistant" }
    let (icon, color, state): (String, UIColor, String) = e.waiting ? ("ellipsis.circle", .systemBlue, "Working…")
      : last?.undone == true ? ("arrow.uturn.backward.circle", .systemGray, "Undone")
      : last?.state == "done" ? ("checkmark.circle", .systemGreen, "Changed")
      : last?.state == "failed" ? ("exclamationmark.triangle", .systemOrange, "Failed") : ("questionmark.bubble", .systemOrange, "Nothing changed")
    var c = UIListContentConfiguration.subtitleCell()
    c.image = UIImage(systemName: icon)
    c.imageProperties.tintColor = color
    c.text = "Page \(e.page + 1) · \(state)"
    c.textProperties.font = .preferredFont(forTextStyle: .caption1)
    c.textProperties.color = .secondaryLabel
    let sent = e.turns.last { $0.role == "user" }.map { $0.content.isEmpty ? "Pen marks" : $0.content } ?? ""
    c.secondaryText = sent + (e.waiting ? "" : last.map { "\n→ " + $0.content } ?? "")
    c.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
    c.secondaryTextProperties.numberOfLines = 4
    cell.contentConfiguration = c
    if !e.waiting, let commit = last?.commit, last?.undone != true {
      let b = UIButton(configuration: .borderless(), primaryAction: UIAction(title: "Undo") { [weak self] _ in self?.onUndo(commit) })
      b.sizeToFit()
      cell.accessoryView = b
    }
    return cell
  }

  func tableView(_ t: UITableView, cellForRowAt i: IndexPath) -> UITableViewCell {
    let made = t.dequeueReusableCell(withIdentifier: "q", for: i)
    made.accessoryView = nil
    made.backgroundColor = .clear
    if i.section == 0 { return cell(talks[i.row], made) }
    let q = list[i.row]
    var c = UIListContentConfiguration.subtitleCell()
    c.image = Self.badge(i.row + 1)   // the list is in reading order, as the numbers are

    c.text = "Page \(q.page + 1)"
    c.textProperties.font = .preferredFont(forTextStyle: .caption1)
    c.textProperties.color = .secondaryLabel
    let asked = q.turns.first { $0.role == "user" }?.content ?? defaultQuestion
    c.secondaryText = asked.split(separator: "\n").first.map(String.init) ?? asked
    c.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
    c.secondaryTextProperties.numberOfLines = 2
    made.contentConfiguration = c
    return made
  }

  func tableView(_ t: UITableView, didSelectRowAt i: IndexPath) {
    if i.section == 0 { onEdit(talks[i.row]) } else { onPick(list[i.row]) }
  }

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
