import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var desktopLyricsPanel: NSPanel?
  private var desktopLyricsView: DesktopLyricsView?
  private var desktopLyricsChannel: FlutterMethodChannel?
  private var desktopLyricsStyle: [String: Any] = [:]
  private var accessedDirectories: [String: URL] = [:]
  private var statusItem: NSStatusItem?
  private var statusChannel: FlutterMethodChannel?
  private var singleClick: DispatchWorkItem?
  private var hasSong = false
  private var isPlaying = false
  private var isFavorite = false
  private var lyricsVisible = false
  private var lyricsAvailable = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = NSSize(width: 640, height: 480)
    self.styleMask.insert(.fullSizeContentView)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.isMovableByWindowBackground = true

    RegisterGeneratedPlugins(registry: flutterViewController)

    setupStatusItem(messenger: flutterViewController.engine.binaryMessenger)
    setupDesktopLyrics(messenger: flutterViewController.engine.binaryMessenger)

    let channel = FlutterMethodChannel(name: "rengar_music/download_storage", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "musicDirectory":
        result(FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first?.path)
      case "chooseDirectory":
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择"
        panel.beginSheetModal(for: self) { response in
          guard response == .OK, let url = panel.url else { result(nil); return }
          do {
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            var bookmarks = UserDefaults.standard.dictionary(forKey: "downloadDirectoryBookmarks") as? [String: Data] ?? [:]
            bookmarks[url.path] = data
            UserDefaults.standard.set(bookmarks, forKey: "downloadDirectoryBookmarks")
            try self.accessDirectory(url.path)
            result(url.path)
          } catch {
            result(FlutterError(code: "directory_access", message: error.localizedDescription, details: nil))
          }
        }
      case "accessDirectory":
        do {
          if let args = call.arguments as? [String: Any], let path = args["directory"] as? String {
            try self.accessDirectory(path)
          }
          result(nil)
        } catch {
          result(FlutterError(code: "directory_access", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }

  override func performClose(_ sender: Any?) {
    orderOut(sender)
  }

  private func setupDesktopLyrics(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/desktop_lyrics", binaryMessenger: messenger)
    desktopLyricsChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "show":
        if self.desktopLyricsPanel == nil {
          let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 900, height: 700)
          let width = min(720, screen.width)
          let panel = NSPanel(contentRect: NSRect(x: screen.midX - width / 2, y: screen.minY + 80, width: width, height: 110), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
          panel.isOpaque = false
          panel.backgroundColor = .clear
          panel.hasShadow = false
          panel.level = .floating
          panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
          panel.hidesOnDeactivate = false
          panel.isReleasedWhenClosed = false
          let view = DesktopLyricsView(frame: NSRect(x: 0, y: 0, width: width, height: 110))
          view.onClose = { [weak self] in
            self?.desktopLyricsPanel?.orderOut(nil)
            self?.desktopLyricsChannel?.invokeMethod("closed", arguments: nil)
          }
          panel.contentView = view
          self.desktopLyricsPanel = panel
          self.desktopLyricsView = view
          self.updateDesktopLyricsStyle()
        }
        self.desktopLyricsPanel?.orderFrontRegardless()
        result(nil)
      case "hide":
        self.desktopLyricsPanel?.orderOut(nil)
        result(nil)
      case "setStyle":
        self.desktopLyricsStyle = call.arguments as? [String: Any] ?? [:]
        self.updateDesktopLyricsStyle()
        result(nil)
      case "setText":
        self.desktopLyricsView?.setText(call.arguments as? [String: Any] ?? [:])
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func updateDesktopLyricsStyle() {
    guard let panel = desktopLyricsPanel, let view = desktopLyricsView else { return }
    view.setStyle(desktopLyricsStyle)
    let height = max(72, view.fontSize * CGFloat(view.lineCount) * 1.45 + 24)
    var frame = panel.frame
    frame.origin.y += frame.height - height
    frame.size.height = height
    panel.setFrame(frame, display: true)
  }

  private func setupStatusItem(messenger: FlutterBinaryMessenger) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    if let button = item.button {
      button.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "RengarMusic")
      button.image?.isTemplate = true
      button.target = self
      button.action = #selector(statusItemClicked(_:))
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
      button.toolTip = "RengarMusic"
    }
    let channel = FlutterMethodChannel(name: "rengar_music/macos_menu_bar", binaryMessenger: messenger)
    statusChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      guard call.method == "setState", let state = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.hasSong = state["hasSong"] as? Bool ?? false
      self.isPlaying = state["isPlaying"] as? Bool ?? false
      self.isFavorite = state["isFavorite"] as? Bool ?? false
      self.lyricsVisible = state["lyricsVisible"] as? Bool ?? false
      self.lyricsAvailable = state["lyricsAvailable"] as? Bool ?? false
      result(nil)
    }
  }

  @objc private func statusItemClicked(_ sender: Any?) {
    guard let event = NSApp.currentEvent else { return }
    if event.type == .rightMouseUp || event.clickCount >= 2 {
      singleClick?.cancel()
      singleClick = nil
      showStatusMenu()
      return
    }
    singleClick?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.deminiaturize(nil)
      self.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
    }
    singleClick = work
    DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
  }

  private func showStatusMenu() {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for (title, action, symbol, enabled) in [
      (isPlaying ? "暂停" : "播放", "togglePlayback", isPlaying ? "pause.fill" : "play.fill", hasSong),
      ("上一首", "previousTrack", "backward.end.fill", hasSong),
      ("下一首", "nextTrack", "forward.end.fill", hasSong),
      (isFavorite ? "已添加到我喜欢" : "添加到我喜欢", "addFavorite", isFavorite ? "heart.fill" : "heart", hasSong && !isFavorite),
      (lyricsVisible ? "关闭桌面歌词" : "开启桌面歌词", "toggleDesktopLyrics", lyricsVisible ? "text.bubble.fill" : "text.bubble", lyricsAvailable),
    ] {
      let entry = NSMenuItem(title: title, action: #selector(statusMenuAction(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = action
      entry.isEnabled = enabled
      entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
      entry.image?.isTemplate = true
      menu.addItem(entry)
    }
    menu.addItem(.separator())
    let quit = NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    quit.target = NSApp
    quit.isEnabled = true
    quit.image = NSImage(systemSymbolName: "power", accessibilityDescription: "退出")
    quit.image?.isTemplate = true
    menu.addItem(quit)
    guard let item = statusItem else { return }
    item.menu = menu
    item.button?.performClick(nil)
    item.menu = nil
  }

  @objc private func statusMenuAction(_ sender: NSMenuItem) {
    guard let action = sender.representedObject as? String else { return }
    statusChannel?.invokeMethod(action, arguments: nil)
  }

  private func accessDirectory(_ path: String) throws {
    if accessedDirectories[path] != nil { return }
    var bookmarks = UserDefaults.standard.dictionary(forKey: "downloadDirectoryBookmarks") as? [String: Data] ?? [:]
    guard let data = bookmarks[path] else { return }
    var stale = false
    let url = try URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
    guard url.startAccessingSecurityScopedResource() else {
      throw NSError(domain: "DownloadDirectory", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法访问所选目录，请重新选择"])
    }
    accessedDirectories[path] = url
    if stale {
      bookmarks[path] = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
      UserDefaults.standard.set(bookmarks, forKey: "downloadDirectoryBookmarks")
    }
  }
}

/// A transparent floating view that draws the same word timing as the player.
private class DesktopLyricsView: NSView {
  var onClose: (() -> Void)?
  var fontSize: CGFloat = 28
  var lineCount = 2
  private var textColor = NSColor.white
  private var highlightColor = NSColor.cyan
  private var background = NSColor.clear
  private var text = "暂无歌词"
  private var next = ""
  private var lineIndex: Int?
  private var segments: [[String: Any]] = []
  private let closeButton = DesktopLyricsCloseButton()
  private let lockButton = DesktopLyricsCloseButton()
  private var locked = false
  private var showUnlock = false

  override init(frame: NSRect) {
    super.init(frame: frame)
    closeButton.title = "×"
    closeButton.font = .systemFont(ofSize: 20, weight: .medium)
    closeButton.contentTintColor = .white
    closeButton.bezelStyle = .circular
    closeButton.isBordered = false
    closeButton.toolTip = "关闭桌面歌词"
    closeButton.target = self
    closeButton.action = #selector(closeLyrics)
    addSubview(closeButton)
    lockButton.image = NSImage(systemSymbolName: "lock", accessibilityDescription: "锁定桌面歌词")
    lockButton.imagePosition = .imageOnly
    lockButton.contentTintColor = .white
    lockButton.isBordered = false
    lockButton.toolTip = "锁定桌面歌词"
    lockButton.target = self
    lockButton.action = #selector(toggleLock)
    addSubview(lockButton)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override var isFlipped: Bool { true }
  override func layout() {
    super.layout()
    closeButton.frame = NSRect(x: bounds.width - 34, y: 4, width: 28, height: 28)
    lockButton.frame = NSRect(x: bounds.width - (locked ? 34 : 66), y: 4, width: 28, height: 28)
  }
  @objc private func closeLyrics() { onClose?() }
  @objc private func toggleLock() {
    locked.toggle()
    showUnlock = false
    closeButton.isHidden = locked
    lockButton.isHidden = locked
    lockButton.image = NSImage(systemSymbolName: locked ? "lock.open" : "lock", accessibilityDescription: locked ? "解锁桌面歌词" : "锁定桌面歌词")
    lockButton.toolTip = locked ? "解锁桌面歌词" : "锁定桌面歌词"
    needsLayout = true
    needsDisplay = true
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    if locked {
      showUnlock = true
      lockButton.isHidden = false
      needsDisplay = true
    } else {
      window?.performDrag(with: event)
    }
  }

  private func color(_ value: Any?, fallback: NSColor, alpha: CGFloat = 1) -> NSColor {
    guard let number = value as? NSNumber else { return fallback }
    let n = number.uint32Value
    return NSColor(srgbRed: CGFloat((n >> 16) & 255) / 255, green: CGFloat((n >> 8) & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: alpha)
  }
  func setStyle(_ style: [String: Any]) {
    fontSize = CGFloat((style["fontSize"] as? NSNumber)?.doubleValue ?? 28)
    lineCount = (style["lineCount"] as? NSNumber)?.intValue == 1 ? 1 : 2
    textColor = color(style["textColor"], fallback: .white)
    highlightColor = color(style["highlightColor"], fallback: .cyan)
    let alpha = CGFloat((style["backgroundOpacity"] as? NSNumber)?.doubleValue ?? 0)
    background = color(style["backgroundColor"], fallback: .clear, alpha: alpha)
    needsDisplay = true
  }
  func setText(_ data: [String: Any]) {
    text = data["text"] as? String ?? ""
    next = data["next"] as? String ?? ""
    lineIndex = (data["lineIndex"] as? NSNumber)?.intValue
    segments = data["segments"] as? [[String: Any]] ?? []
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    if background.alphaComponent > 0 {
      background.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
    NSColor.black.withAlphaComponent(0.6).setFill()
    if !locked {
      NSBezierPath(ovalIn: NSRect(x: bounds.width - 32, y: 6, width: 24, height: 24)).fill()
      NSBezierPath(ovalIn: NSRect(x: bounds.width - 64, y: 6, width: 24, height: 24)).fill()
    } else if showUnlock {
      NSBezierPath(ovalIn: NSRect(x: bounds.width - 32, y: 6, width: 24, height: 24)).fill()
    }
    let rowHeight = fontSize * 1.45
    let alternating = lineCount == 2 && lineIndex != nil
    let count = alternating ? 2 : 1
    let top = (bounds.height - CGFloat(count) * rowHeight) / 2
    if alternating, let index = lineIndex {
      let currentOnTop = index % 2 == 0
      drawLine(text, at: currentOnTop ? top : top + rowHeight, alignment: currentOnTop ? .left : .right, highlighted: true)
      drawLine(next, at: currentOnTop ? top + rowHeight : top, alignment: currentOnTop ? .right : .left, highlighted: false)
    } else {
      drawLine(text, at: top, alignment: .center, highlighted: true)
    }
  }
  private func drawLine(_ line: String, at y: CGFloat, alignment: NSTextAlignment, highlighted: Bool) {
    guard !line.isEmpty else { return }
    let available = max(1, bounds.width - 102)
    var size = fontSize
    var font = NSFont.systemFont(ofSize: size, weight: .semibold)
    while size > 12 && (line as NSString).size(withAttributes: [.font: font]).width > available {
      size -= 1
      font = NSFont.systemFont(ofSize: size, weight: .semibold)
    }
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
    shadow.shadowBlurRadius = 3
    shadow.shadowOffset = NSSize(width: 0, height: 1)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor, .shadow: shadow]
    let ns = line as NSString
    let width = ns.size(withAttributes: attributes).width
    let x: CGFloat
    switch alignment {
    case .left: x = 20
    case .right: x = bounds.width - 50 - width
    default: x = (bounds.width - width) / 2
    }
    let point = NSPoint(x: x, y: y + (fontSize * 1.45 - font.ascender + font.descender) / 2)
    ns.draw(at: point, withAttributes: attributes)
    guard highlighted, let context = NSGraphicsContext.current?.cgContext else { return }
    var highlightAttributes = attributes
    highlightAttributes[.foregroundColor] = highlightColor
    for segment in segments {
      let start = (segment["start"] as? NSNumber)?.intValue ?? 0
      let length = (segment["length"] as? NSNumber)?.intValue ?? 0
      let progress = CGFloat((segment["progress"] as? NSNumber)?.doubleValue ?? 0)
      guard start >= 0, length > 0, start + length <= ns.length, progress > 0 else { continue }
      let prefix = ns.substring(to: start) as NSString
      let word = ns.substring(with: NSRange(location: start, length: length)) as NSString
      let left = prefix.size(withAttributes: attributes).width
      let wordWidth = word.size(withAttributes: attributes).width
      context.saveGState()
      context.clip(to: CGRect(x: x + left, y: y - 5, width: wordWidth * min(1, progress), height: fontSize * 1.6 + 10))
      ns.draw(at: point, withAttributes: highlightAttributes)
      context.restoreGState()
    }
  }
}

private class DesktopLyricsCloseButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
