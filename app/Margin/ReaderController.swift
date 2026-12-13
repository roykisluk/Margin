import UIKit
import PDFKit
import UniformTypeIdentifiers

/// Task 1: a full-size PDFView, an Open button, and the two on-device checks (the folder, the Ask button).
final class ReaderController: UIViewController, UIDocumentPickerDelegate {
  let pdfView = PDFView()
  let askButton = UIButton(configuration: .filled())
  var selectionTimer: Timer?
  var picking: Picking = .pdf
  enum Picking { case pdf, folder }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    pdfView.autoScales = true
    pdfView.displayMode = .singlePageContinuous
    pdfView.isFindInteractionEnabled = true
    pdfView.frame = view.bounds
    pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(pdfView)

    askButton.configuration?.title = "Ask Claude"
    askButton.isHidden = true
    askButton.addAction(UIAction { [weak self] _ in self?.ask() }, for: .touchUpInside)
    view.addSubview(askButton)

    navigationItem.rightBarButtonItems = [
      UIBarButtonItem(title: "Open", primaryAction: UIAction { [weak self] _ in self?.pick(.pdf) }),
      UIBarButtonItem(title: "Folder test", primaryAction: UIAction { [weak self] _ in self?.folderTest() }),
    ]
    NotificationCenter.default.addObserver(forName: .PDFViewSelectionChanged, object: pdfView, queue: .main) { [weak self] _ in
      self?.selectionChanged()
    }
  }

  func open(_ url: URL) {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let doc = PDFDocument(url: url) else { return }
    pdfView.document = doc
    title = url.deletingPathExtension().lastPathComponent
  }

  // MARK: the Ask button follows the selection (check 2)

  func selectionChanged() {
    askButton.isHidden = true
    selectionTimer?.invalidate()
    selectionTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in self?.placeAskButton() }
  }

  func placeAskButton() {
    guard let sel = pdfView.currentSelection, let page = sel.pages.first,
          !(sel.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    let r = view.convert(pdfView.convert(sel.bounds(for: page), from: page), from: pdfView)
    askButton.sizeToFit()
    let s = askButton.bounds.size
    let y = r.minY - s.height - 8 > view.safeAreaInsets.top ? r.minY - s.height - 8 : r.maxY + 8   // above, else below
    askButton.frame.origin = CGPoint(x: min(max(8, r.midX - s.width / 2), view.bounds.width - s.width - 8), y: y)
    askButton.isHidden = false
  }

  func ask() {
    let text = pdfView.currentSelection?.string ?? ""
    let alert = UIAlertController(title: "Ask Claude", message: String(text.prefix(200)), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "OK", style: .default))
    present(alert, animated: true)
  }

  // MARK: the picked folder survives restarts and reinstalls (check 1)

  static let bookmarkKey = "chatsFolderBookmark"

  func folderTest() {
    guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return pick(.folder) }
    var stale = false
    do {
      let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
      guard url.startAccessingSecurityScopedResource() else { return report("Folder: access refused") }
      defer { url.stopAccessingSecurityScopedResource() }
      if stale { UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.bookmarkKey) }
      let name = "margin-check-\(Int(Date().timeIntervalSince1970)).txt"
      try Data("written \(Date())\n".utf8).write(to: url.appendingPathComponent(name))
      let count = (try FileManager.default.contentsOfDirectory(atPath: url.path)).filter { $0.hasPrefix("margin-check-") }.count
      report("Folder: wrote \(name)\(stale ? " (bookmark was stale, renewed)" : ""). \(count) check files there.")
    } catch {
      report("Folder: \(error.localizedDescription)")
    }
  }

  func pick(_ what: Picking) {
    picking = what
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: what == .pdf ? [.pdf] : [.folder])
    picker.delegate = self
    present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { return }
    if picking == .pdf { return open(url) }
    guard url.startAccessingSecurityScopedResource() else { return report("Folder: access refused") }
    defer { url.stopAccessingSecurityScopedResource() }
    do {
      UserDefaults.standard.set(try url.bookmarkData(), forKey: Self.bookmarkKey)
      folderTest()
    } catch { report("Folder: \(error.localizedDescription)") }
  }

  func report(_ s: String) {
    let a = UIAlertController(title: nil, message: s, preferredStyle: .alert)
    a.addAction(UIAlertAction(title: "OK", style: .default))
    present(a, animated: true)
  }
}
