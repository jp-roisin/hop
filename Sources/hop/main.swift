import AppKit
import Carbon.HIToolbox
import CoreServices
import JavaScriptCore

// hop: ⌘Space launcher. Bookmarks + system commands by keyword, files with a leading space.

// MARK: - Theme (ayu mirage / ayu light, follows macOS appearance)

extension NSColor {
  static func ayu(_ mirage: UInt32, _ light: UInt32) -> NSColor {
    func rgb(_ h: UInt32) -> NSColor {
      NSColor(srgbRed: CGFloat(h >> 16 & 0xff) / 255, green: CGFloat(h >> 8 & 0xff) / 255, blue: CGFloat(h & 0xff) / 255, alpha: 1)
    }
    return NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? rgb(mirage) : rgb(light) }
  }
}

enum Theme {
  static let bg = NSColor.ayu(0x1f2430, 0xfcfcfc)
  static let fg = NSColor.ayu(0xcbccc6, 0x5c6166)
  static let dim = NSColor.ayu(0x707a8c, 0x8a9199)
  static let accent = NSColor.ayu(0xfdcc60, 0xeba54d)
  static let border = NSColor.ayu(0x414550, 0xd8d8d8)
  static let separator = NSColor.ayu(0x2a2f3c, 0xefefef)
  static let selection = NSColor.ayu(0x2d3343, 0xe8edf2)

  static func font(_ size: CGFloat, weight: Int = 5) -> NSFont {
    NSFontManager.shared.font(withFamily: "JetBrainsMono Nerd Font", traits: [], weight: weight, size: size)
      ?? .monospacedSystemFont(ofSize: size, weight: weight > 5 ? .semibold : .regular)
  }
}

// Layer-backed view whose colors re-resolve when the appearance flips.
final class Box: NSView {
  var fill: NSColor? { didSet { needsDisplay = true } }
  var stroke: NSColor? { didSet { needsDisplay = true } }
  var strokeWidth: CGFloat = 1
  var radius: CGFloat = 0
  var onClick: (() -> Void)?

  init(fill: NSColor? = nil, stroke: NSColor? = nil, radius: CGFloat = 0) {
    self.fill = fill
    self.stroke = stroke
    self.radius = radius
    super.init(frame: .zero)
    wantsLayer = true
  }
  required init?(coder: NSCoder) { fatalError() }

  override var wantsUpdateLayer: Bool { true }
  override func updateLayer() {
    layer?.backgroundColor = fill?.cgColor
    layer?.borderColor = stroke?.cgColor
    layer?.borderWidth = stroke == nil ? 0 : strokeWidth
    layer?.cornerRadius = radius
  }
  override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
  override func mouseDown(with event: NSEvent) { onClick?() ?? super.mouseDown(with: event) }
}

func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
  let l = NSTextField(labelWithString: text)
  l.font = font
  l.textColor = color
  l.lineBreakMode = .byTruncatingMiddle
  l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  return l
}

func symbol(_ name: String) -> NSImage {
  NSImage(systemSymbolName: name, accessibilityDescription: nil)!
}

// MARK: - Items

struct Item {
  let title: String
  let subtitle: String
  let icon: () -> NSImage
  let open: () -> Void
  var reveal: (() -> Void)? = nil
  var id: String { "\(title)\n\(subtitle)" }
}

struct Entry {
  let keyword: String
  let item: Item
}

struct Bookmark: Decodable {
  let keyword: String
  let title: String
  let url: String
}

let bookmarksPath = NSHomeDirectory() + "/.config/hop/bookmarks.json"
let iconsDir = NSHomeDirectory() + "/.config/hop/icons"

func loadBookmarks() -> [Entry] {
  do {
    let bookmarks = try JSONDecoder().decode([Bookmark].self, from: Data(contentsOf: URL(fileURLWithPath: bookmarksPath)))
    return bookmarks.compactMap { b in
      guard let url = URL(string: b.url) else { return nil }
      return Entry(keyword: b.keyword, item: Item(title: b.title, subtitle: "\(b.keyword) · \(b.url)", icon: { NSImage(contentsOfFile: "\(iconsDir)/\(b.keyword).png") ?? symbol("globe") }, open: { NSWorkspace.shared.open(url) }))
    }
  } catch {
    FileHandle.standardError.write("hop: \(bookmarksPath): \(error)\n".data(using: .utf8)!)
    return []
  }
}

func run(_ path: String, _ args: String...) {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  try? p.run()
}

// Same private call the menu bar "Lock Screen" item uses; no permissions needed.
func lockScreenSymbol() -> UnsafeMutableRawPointer? {
  dlsym(dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW), "SACLockScreenImmediate")
}

func lockScreen() {
  guard let sym = lockScreenSymbol() else { return run("/usr/bin/pmset", "displaysleepnow") }
  _ = unsafeBitCast(sym, to: (@convention(c) () -> Int32).self)()
}

// System Events asks for Automation permission the first time.
func systemEvents(_ verb: String) {
  run("/usr/bin/osascript", "-e", "tell application \"System Events\" to \(verb)")
}

let commands: [Entry] = [
  Entry(keyword: "lock", item: Item(title: "Lock", subtitle: "Lock the screen", icon: { symbol("lock") }, open: lockScreen)),
  Entry(keyword: "sleep", item: Item(title: "Sleep", subtitle: "Put the Mac to sleep", icon: { symbol("moon") }, open: { run("/usr/bin/pmset", "sleepnow") })),
  Entry(keyword: "restart", item: Item(title: "Restart", subtitle: "Restart the Mac", icon: { symbol("arrow.clockwise") }, open: { systemEvents("restart") })),
  Entry(keyword: "shutdown", item: Item(title: "Shut Down", subtitle: "Power off the Mac", icon: { symbol("power") }, open: { systemEvents("shut down") })),
  Entry(keyword: "emptytrash", item: Item(title: "Empty Trash", subtitle: "Empty the bin", icon: { symbol("trash") }, open: { run("/usr/bin/osascript", "-e", "tell application \"Finder\" to empty trash") })),
  Entry(keyword: "theme", item: Item(title: "Toggle Theme", subtitle: "Switch between dark and light mode", icon: { symbol("circle.lefthalf.filled") }, open: { systemEvents("tell appearance preferences to set dark mode to not dark mode") })),
  Entry(keyword: "logout", item: Item(title: "Log Out", subtitle: "Log out of this session", icon: { symbol("rectangle.portrait.and.arrow.right") }, open: { systemEvents("log out") })),
]

let appDirs = [
  "/Applications", "/Applications/Utilities", "/Applications/Nix Apps",
  "/System/Applications", "/System/Applications/Utilities", "/System/Library/CoreServices/Applications",
  NSHomeDirectory() + "/Applications", NSHomeDirectory() + "/Applications/Home Manager Apps",
]

func loadApps() -> [Entry] {
  let paths = appDirs.flatMap { dir in
    ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".app") }.map { "\(dir)/\($0)" }
  } + ["/System/Library/CoreServices/Finder.app"]
  return paths.map { path in
    let url = URL(fileURLWithPath: path)
    let name = url.deletingPathExtension().lastPathComponent
    let item = Item(
      title: name, subtitle: path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), icon: { NSWorkspace.shared.icon(forFile: path) },
      open: { NSWorkspace.shared.openApplication(at: url, configuration: .init()) },
      reveal: { NSWorkspace.shared.activateFileViewerSelecting([url]) })
    return Entry(keyword: name, item: item)
  }
}

// System Settings panes, opened by bundle id like Alfred does. Scanned once (~0.4s) at launch.
let settingsDir = "/System/Library/ExtensionKit/Extensions"
let settingsNames = ["com.apple.Battery-Settings.extension": "Battery", "com.apple.HeadphoneSettings": "Headphones"]

func loadSettingsPanes() -> [Entry] {
  ((try? FileManager.default.contentsOfDirectory(atPath: settingsDir)) ?? []).compactMap { file in
    guard let bundle = Bundle(path: "\(settingsDir)/\(file)"), let id = bundle.bundleIdentifier,
      let attrs = bundle.infoDictionary?["EXAppExtensionAttributes"] as? [String: Any],
      attrs["EXExtensionPointIdentifier"] as? String == "com.apple.Settings.extension.ui",
      (attrs["SettingsExtensionAttributes"] as? [String: Any])?["allowsXAppleSystemPreferencesURLScheme"] as? Bool == true,
      let name = settingsNames[id] ?? bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String
        ?? bundle.infoDictionary?["CFBundleDisplayName"] as? String,
      let url = URL(string: "x-apple.systempreferences:\(id)")
    else { return nil }
    return Entry(keyword: name, item: Item(
      title: name, subtitle: "System Settings", icon: { NSWorkspace.shared.icon(forFile: "\(settingsDir)/\(file)") },
      open: { NSWorkspace.shared.open(url) }))
  }
}

let settingsPanes = loadSettingsPanes()

let maxResults = 9

// Lowercase, punctuation dropped: "Wi‑Fi" and "wi-fi" both become "wifi".
func normalize(_ s: String) -> String {
  s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " }.trimmingCharacters(in: .whitespaces)
}

// Last item opened for each query, so picking "System Settings" for "sys" puts it first next time.
let picksKey = "picks"
func loadPicks() -> [String: String] { UserDefaults.standard.dictionary(forKey: picksKey) as? [String: String] ?? [:] }

func match(_ query: String, _ entries: [Entry], picks: [String: String] = [:]) -> [Item] {
  let q = normalize(query)
  guard !q.isEmpty else { return [] }
  return entries.compactMap { e -> (Int, Entry)? in
    let k = normalize(e.keyword), t = normalize(e.item.title)
    if k.hasPrefix(q) { return (0, e) }
    if t.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { return (1, e) }
    if k.contains(q) || t.contains(q) || e.item.subtitle.lowercased().contains(q) { return (2, e) }
    return nil
  }
  .map { (picks[q] == $0.1.item.id ? -1 : $0.0, $0.1) }
  .sorted { ($0.0, normalize($0.1.keyword)) < ($1.0, normalize($1.1.keyword)) }
  .prefix(maxResults).map(\.1.item)
}

// MARK: - File search (Spotlight)

struct Hit {
  let path: String
  let used: Date?
}

let noise: Set<Substring> = ["node_modules", "build", "target", "dist", "vendor", "Library", "DerivedData"]

func isNoise(_ path: String) -> Bool {
  path.split(separator: "/").contains { $0.hasPrefix(".") || noise.contains($0) }
}

// Names starting with the query first, then recently opened, then shallower paths.
func rank(_ hits: [Hit], prefix: String) -> [Hit] {
  let prefix = prefix.lowercased()
  func key(_ h: Hit) -> (Int, Int, Int, Double) {
    let name = (h.path as NSString).lastPathComponent.lowercased()
    return (name.hasPrefix(prefix) ? 0 : 1, h.used == nil ? 1 : 0, h.path.split(separator: "/").count, -(h.used?.timeIntervalSince1970 ?? 0))
  }
  return hits.filter { !isNoise($0.path) }.sorted { key($0) < key($1) }
}

// Word-prefix match on the name, limited to things you've opened plus folders.
// ponytail: capped at 1000 raw hits before noise filtering, a broad 2-letter query can miss a shallow folder.
func searchFiles(_ text: String) -> [Hit] {
  let words = text.split(separator: " ").map { $0.filter { !"'\"*\\".contains($0) } }.filter { !$0.isEmpty }
  guard words.joined().count >= 2 else { return [] }
  let name = words.map { "kMDItemFSName == '\($0)*'cdw" }.joined(separator: " && ")
  let query = MDQueryCreate(kCFAllocatorDefault, "\(name) && (kMDItemLastUsedDate == * || kMDItemContentType == public.folder)" as CFString, nil, nil)!
  MDQuerySetSearchScope(query, [NSHomeDirectory()] as CFArray, 0)
  MDQuerySetMaxCount(query, 1000)
  MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
  let hits = (0..<MDQueryGetResultCount(query)).compactMap { i -> Hit? in
    let item = unsafeBitCast(MDQueryGetResultAtIndex(query, i), to: MDItem.self)
    guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { return nil }
    return Hit(path: path, used: MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date)
  }
  // Spotlight hides TCC-protected folders (~/Downloads, ~/Documents, ~/Desktop) from apps
  // without Full Disk Access, so also match the folders in ~ by name.
  let known = Set(hits.map(\.path))
  let home = ((try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory())) ?? [])
    .filter { $0.lowercased().hasPrefix(words[0].lowercased()) }
    .map { NSHomeDirectory() + "/" + $0 }
    .filter { !known.contains($0) }
    .map { Hit(path: $0, used: nil) }
  return Array(rank(hits + home, prefix: words[0]).prefix(maxResults))
}

func fileItem(_ hit: Hit) -> Item {
  let url = URL(fileURLWithPath: hit.path)
  let dir = url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
  return Item(
    title: url.lastPathComponent, subtitle: dir, icon: { NSWorkspace.shared.icon(forFile: hit.path) },
    open: { NSWorkspace.shared.open(url) },
    reveal: { NSWorkspace.shared.activateFileViewerSelecting([url]) })
}

// MARK: - Calculator

let js = JSContext()!
let numberFormat: NumberFormatter = {
  let f = NumberFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.numberStyle = .decimal
  f.usesGroupingSeparator = false
  f.maximumFractionDigits = 10
  return f
}()

// Only digits, operators and parens reach JS, so it can't do anything but math. ^ is power.
// A leading space stays file search. Strict mode so "010" is an error instead of octal 8.
func calc(_ text: String) -> String? {
  let expr = text.replacingOccurrences(of: "^", with: "**")
  guard !text.hasPrefix(" "), expr.allSatisfy({ "0123456789.+-*/%() ".contains($0) }), expr.contains(where: { "+-*/%".contains($0) }),
    let v = js.evaluateScript("'use strict'; \(expr)")?.toDouble(), v.isFinite
  else { return nil }
  return numberFormat.string(from: v as NSNumber)
}

func calcItem(_ text: String, _ result: String) -> Item {
  Item(title: result, subtitle: "\(text) · ⏎ to copy", icon: { symbol("equal.circle") }, open: {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(result, forType: .string)
  })
}

// MARK: - Window

final class Panel: NSPanel {
  var onKey: ((NSEvent) -> Bool)?
  override var canBecomeKey: Bool { true }
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, onKey?(event) == true { return }
    super.sendEvent(event)
  }
}

final class Launcher: NSObject {
  let width: CGFloat = 560
  let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  let field = NSTextField()
  // Our own placeholder: AppKit draws its placeholder a few points above typed text with this
  // font, and custom cells break the field editor's layout. Hidden once there's text.
  let placeholder = label("Search", Theme.font(18), Theme.dim)

  override init() {
    super.init()
    setup()
  }
  let list = NSStackView()
  var entries: [Entry] = []
  var items: [Item] = []
  var rows: [Box] = []
  var selected = 0
  var generation = 0
  var top: CGFloat = 0

  func setup() {
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .popUpMenu
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.onKey = { [unowned self] in self.key($0) }

    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = Theme.font(18)
    field.textColor = Theme.fg
    field.cell?.usesSingleLineMode = true
    let glass = NSImageView(image: symbol("magnifyingglass"))
    glass.contentTintColor = Theme.dim
    let input = Box(stroke: Theme.accent, radius: 8)
    input.strokeWidth = 2
    let inputRow = NSStackView(views: [glass, field])
    inputRow.spacing = 10
    inputRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
    inputRow.translatesAutoresizingMaskIntoConstraints = false
    input.addSubview(inputRow)
    NSLayoutConstraint.activate([
      input.heightAnchor.constraint(equalToConstant: 50),
      inputRow.leadingAnchor.constraint(equalTo: input.leadingAnchor),
      inputRow.trailingAnchor.constraint(equalTo: input.trailingAnchor),
      inputRow.centerYAnchor.constraint(equalTo: input.centerYAnchor),
    ])
    placeholder.translatesAutoresizingMaskIntoConstraints = false
    input.addSubview(placeholder)
    NSLayoutConstraint.activate([
      placeholder.leadingAnchor.constraint(equalTo: field.leadingAnchor),
      placeholder.centerYAnchor.constraint(equalTo: field.centerYAnchor),
    ])

    list.orientation = .vertical
    list.spacing = 0

    let stack = NSStackView(views: [input, list])
    stack.orientation = .vertical
    stack.spacing = 8
    stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
    stack.translatesAutoresizingMaskIntoConstraints = false
    for v in [input, list] { v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }

    let root = Box(fill: Theme.bg, stroke: Theme.border, radius: 12)
    root.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: root.topAnchor),
      stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      stack.widthAnchor.constraint(equalToConstant: width),
    ])
    panel.contentView = root

    NotificationCenter.default.addObserver(forName: NSControl.textDidChangeNotification, object: field, queue: .main) { [unowned self] _ in self.update() }
    NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [unowned self] _ in self.hide() }
  }

  func toggle() { panel.isVisible ? hide() : show() }

  func show() {
    entries = loadBookmarks() + commands + settingsPanes + loadApps()
    field.stringValue = ""
    let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main!
    top = screen.frame.maxY - screen.frame.height * 0.2
    panel.setFrameOrigin(NSPoint(x: screen.frame.midX - width / 2, y: top))
    update()
    panel.makeKeyAndOrderFront(nil)
    panel.makeFirstResponder(field)
    let editor = field.currentEditor() as? NSTextView
    editor?.insertionPointColor = Theme.accent
    editor?.selectedTextAttributes = [.backgroundColor: Theme.selection]
  }

  func hide() { panel.orderOut(nil) }

  func update() {
    generation += 1
    placeholder.isHidden = !field.stringValue.isEmpty
    let text = field.stringValue
    if let result = calc(text) { return render([calcItem(text, result)]) }
    guard text.hasPrefix(" ") else { return render(match(text, entries, picks: loadPicks())) }
    let gen = generation
    DispatchQueue.global(qos: .userInitiated).async {
      let hits = searchFiles(String(text.dropFirst()))
      DispatchQueue.main.async {
        guard gen == self.generation else { return }
        self.render(hits.map(fileItem))
      }
    }
  }

  func render(_ items: [Item]) {
    self.items = items
    selected = 0
    list.arrangedSubviews.forEach { $0.removeFromSuperview() }
    rows = items.enumerated().map { i, item in row(item, i) }
    for (i, r) in rows.enumerated() {
      if i > 0 {
        let line = Box(fill: Theme.separator)
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        list.addArrangedSubview(line)
        line.widthAnchor.constraint(equalTo: list.widthAnchor, constant: -16).isActive = true
      }
      list.addArrangedSubview(r)
      r.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
    }
    list.isHidden = items.isEmpty
    select(0)
    let content = panel.contentView!
    content.layoutSubtreeIfNeeded()
    let height = content.fittingSize.height
    panel.setFrame(NSRect(x: panel.frame.minX, y: top - height, width: width, height: height), display: true)
  }

  func row(_ item: Item, _ index: Int) -> Box {
    let icon = NSImageView(image: item.icon())
    icon.contentTintColor = Theme.accent
    icon.imageScaling = .scaleProportionallyUpOrDown
    NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 32), icon.heightAnchor.constraint(equalToConstant: 32)])
    let text = NSStackView(views: [label(item.title, Theme.font(15, weight: 6), Theme.fg), label(item.subtitle, Theme.font(12), Theme.dim)])
    text.orientation = .vertical
    text.alignment = .leading
    text.spacing = 2
    let hint = label("⌘\(index + 1)", Theme.font(13), Theme.dim)
    hint.setContentCompressionResistancePriority(.required, for: .horizontal)
    let stack = NSStackView(views: [icon, text, NSView(), hint])
    stack.spacing = 12
    stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 12)
    stack.translatesAutoresizingMaskIntoConstraints = false
    let box = Box(radius: 6)
    box.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: box.topAnchor),
      stack.bottomAnchor.constraint(equalTo: box.bottomAnchor),
      stack.leadingAnchor.constraint(equalTo: box.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: box.trailingAnchor),
    ])
    box.onClick = { [unowned self] in self.open(index, reveal: false) }
    return box
  }

  func select(_ i: Int) {
    guard !rows.isEmpty else { return }
    selected = (i + rows.count) % rows.count
    for (j, r) in rows.enumerated() { r.fill = j == selected ? Theme.selection : nil }
  }

  func open(_ i: Int, reveal: Bool) {
    guard items.indices.contains(i) else { return }
    let item = items[i]
    if !field.stringValue.hasPrefix(" ") {
      UserDefaults.standard.set(loadPicks().merging([normalize(field.stringValue): item.id]) { $1 }, forKey: picksKey)
    }
    hide()
    (reveal ? item.reveal : nil)?() ?? item.open()
  }

  // ↑↓ / ⌃P ⌃N move, ⏎ opens, ⌘⏎ reveals in Finder, ⌘1-9 opens directly, esc hides.
  func key(_ e: NSEvent) -> Bool {
    let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
    let chars = e.charactersIgnoringModifiers ?? ""
    switch Int(e.keyCode) {
    case kVK_Escape: hide()
    case kVK_UpArrow: select(selected - 1)
    case kVK_DownArrow: select(selected + 1)
    case kVK_Return, kVK_ANSI_KeypadEnter: open(selected, reveal: mods.contains(.command))
    case kVK_ANSI_P where mods == .control: select(selected - 1)
    case kVK_ANSI_N where mods == .control: select(selected + 1)
    default:
      if mods == .command, let n = Int(chars), (1...9).contains(n) { open(n - 1, reveal: false); return true }
      // No main menu in an accessory app, so wire the editing shortcuts by hand.
      let edit: [String: Selector] = ["a": #selector(NSText.selectAll(_:)), "c": #selector(NSText.copy(_:)),
                                      "v": #selector(NSText.paste(_:)), "x": #selector(NSText.cut(_:)), "z": Selector(("undo:"))]
      if mods == .command, let action = edit[chars] { return NSApp.sendAction(action, to: nil, from: nil) }
      return false
    }
    return true
  }
}

// MARK: - Hotkey (⌘Space)

var launcher: Launcher!

func registerHotKey() {
  var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
  InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in launcher.toggle(); return noErr }, 1, &spec, nil, nil)
  var ref: EventHotKeyRef?
  let status = RegisterEventHotKey(UInt32(kVK_Space), UInt32(cmdKey), EventHotKeyID(signature: 0x686f_7030, id: 1), GetApplicationEventTarget(), 0, &ref)
  if status != noErr { FileHandle.standardError.write("hop: ⌘Space is taken (\(status)), quit Alfred / disable the Spotlight shortcut\n".data(using: .utf8)!) }
}

// MARK: - Main

if CommandLine.arguments.contains("--check") {
  let e = { (k: String, t: String) in Entry(keyword: k, item: Item(title: t, subtitle: "", icon: { NSImage() }, open: {})) }
  let m = match("li", [e("ml", "Linear stuff"), e("linear", "Open Linear"), e("oll", "OLL")]).map(\.title)
  precondition(m == ["Open Linear", "Linear stuff"], "\(m)")
  precondition(match("code", [e("Visual Studio Code", "Visual Studio Code"), e("x", "Xcodes")]).map(\.title) == ["Visual Studio Code", "Xcodes"])
  precondition(loadApps().contains { $0.keyword == "Finder" })
  precondition(["Displays", "Appearance", "Sound", "Battery", "Wi‑Fi"].allSatisfy { n in settingsPanes.contains { $0.keyword == n } }, "\(settingsPanes.map(\.keyword))")
  precondition(match(" ", [e("a", "A")]).isEmpty)
  let sys = [e("sysdiag", "Sysdiag"), e("System Settings", "System Settings")]
  precondition(match("sys", sys, picks: ["sys": sys[1].item.id]).map(\.title) == ["System Settings", "Sysdiag"] && match("sys", sys).first?.title == "Sysdiag")
  precondition(match("s", [e("Safari", "Safari"), e("sleep", "Sleep")]).map(\.title) == ["Safari", "Sleep"])
  precondition(match("s", [e("Tsafari", "Signal"), e("sleep", "Sleep")]).map(\.title) == ["Sleep", "Signal"])
  precondition(match("wifi", [e("Wi‑Fi", "Wi‑Fi")]).count == 1 && match("wi-fi", [e("Wi‑Fi", "Wi‑Fi")]).count == 1)
  precondition(isNoise("/u/dev/x/node_modules/y") && isNoise("/u/.cache/y") && !isNoise("/u/dev/hop"))
  let now = Date()
  let hits = [Hit(path: "/u/x-res", used: now), Hit(path: "/u/a/b/res2", used: nil), Hit(path: "/u/res", used: nil), Hit(path: "/u/a/res3", used: now)]
  let r = rank(hits, prefix: "Res").map(\.path)
  precondition(r == ["/u/a/res3", "/u/res", "/u/a/b/res2", "/u/x-res"], "\(r)")
  precondition(calc("2+3*4") == "14" && calc("7/2") == "3.5" && calc("0.1+0.2") == "0.3" && calc("2^10") == "1024" && calc("(1+2)*-3") == "-9")
  precondition([" 1+1", "2", "2+", "1/0", "010+1", "code", "alert(1)"].allSatisfy { calc($0) == nil })
  precondition(lockScreenSymbol() != nil, "SACLockScreenImmediate missing")
  print("ok")
  exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
launcher = Launcher()
registerHotKey()
if let i = CommandLine.arguments.firstIndex(of: "--show") {
  launcher.show()
  if CommandLine.arguments.indices.contains(i + 1) {
    for (n, ch) in CommandLine.arguments[i + 1].enumerated() {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.05 * Double(n + 1)) {
        let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: launcher.panel.windowNumber,
                                 context: nil, characters: String(ch), charactersIgnoringModifiers: String(ch), isARepeat: false, keyCode: 0)!
        launcher.panel.sendEvent(e)
      }
    }
  }
}
if let path = ProcessInfo.processInfo.environment["HOP_SNAPSHOT"] {
  // Capture the real on-screen window (own windows need no Screen Recording permission).
  // CGWindowListCreateImage is unavailable in the macOS 15 SDK headers, so look it up.
  typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
    let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Capture.self)
    let image = capture(.null, 1 << 3 /* including window */, UInt32(launcher.panel.windowNumber), 1 << 0 /* ignore framing */)!.takeRetainedValue()
    try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    exit(0)
  }
}
app.run()
