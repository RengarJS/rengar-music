import Cocoa
import FlutterMacOS

private let mainWindowFrameAutosaveName = "RengarMusicMainWindow"

class MainFlutterWindow: NSWindow {
  private var desktopLyricsPanel: NSPanel?
  private var desktopLyricsView: DesktopLyricsView?
  private var desktopLyricsChannel: FlutterMethodChannel?
  private var desktopLyricsStyle: [String: Any] = [:]
  private var accessedDirectories: [String: URL] = [:]
  private var statusItem: NSStatusItem?
  private var statusChannel: FlutterMethodChannel?
  private var desktopCloseChannel: FlutterMethodChannel?
  private var hiddenToMenuBar = false
  private var hasSong = false
  private var isPlaying = false
  private var isFavorite = false
  private var lyricsVisible = false
  private var lyricsAvailable = false
  private var playerWindowControlsGeneration = 0

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = NSSize(width: 640, height: 480)
    if setFrameAutosaveName(mainWindowFrameAutosaveName) {
      _ = setFrameUsingName(mainWindowFrameAutosaveName)
    }
    self.styleMask.insert(.fullSizeContentView)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.isMovableByWindowBackground = true

    RegisterGeneratedPlugins(registry: flutterViewController)

    SourceFiles.shared.attach(flutterViewController.engine.binaryMessenger)
    setupStatusItem(messenger: flutterViewController.engine.binaryMessenger)
    setupDesktopClose(messenger: flutterViewController.engine.binaryMessenger)
    setupPlayerWindowControls(messenger: flutterViewController.engine.binaryMessenger)
    setupWindowChrome(messenger: flutterViewController.engine.binaryMessenger)
    setupDesktopLyrics(messenger: flutterViewController.engine.binaryMessenger)
    setupAppUpdate(messenger: flutterViewController.engine.binaryMessenger)

    let channel = FlutterMethodChannel(name: "rengar_music/download_storage", binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "musicDirectory":
        result(FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first?.path)
      case "openDirectory":
        guard let args = call.arguments as? [String: Any],
              let path = args["directory"] as? String,
              !path.isEmpty else {
          result(FlutterError(code: "invalid_directory", message: "下载目录无效", details: nil))
          return
        }
        do {
          try self.accessDirectory(path)
          var isDirectory: ObjCBool = false
          guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            result(FlutterError(code: "missing_directory", message: "下载目录不存在", details: nil))
            return
          }
          NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path, isDirectory: true)])
          result(nil)
        } catch {
          result(FlutterError(code: "open_directory", message: error.localizedDescription, details: nil))
        }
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
    delegate = self
    registerForDraggedTypes([.fileURL])
  }

  override func performClose(_ sender: Any?) {
    desktopCloseChannel?.invokeMethod("requestClose", arguments: nil)
  }

  private func setupWindowChrome(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/window_chrome", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      if call.method == "toggleMaximize" {
        self.performZoom(nil)
        result(nil)
        return
      }
      guard call.method == "startDrag" else { result(FlutterMethodNotImplemented); return }
      if let event = NSApp.currentEvent, event.type == .leftMouseDragged || event.type == .leftMouseDown {
        self.performDrag(with: event)
      }
      result(nil)
    }
  }

  private func setupPlayerWindowControls(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/player_window_controls", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setVisible", let visible = call.arguments as? Bool else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self = self else { result(nil); return }
      self.playerWindowControlsGeneration += 1
      let generation = self.playerWindowControlsGeneration
      let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
        .compactMap { self.standardWindowButton($0) }
      if visible {
        buttons.forEach { $0.isHidden = false }
      }
      NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.3
        buttons.forEach { $0.animator().alphaValue = visible ? 1 : 0 }
      }, completionHandler: { [weak self] in
        guard let self = self, self.playerWindowControlsGeneration == generation, !visible else { return }
        buttons.forEach { $0.isHidden = true }
      })
      result(nil)
    }
  }

  func showMainWindow() {
    if hiddenToMenuBar {
      NSApp.setActivationPolicy(.regular)
      hiddenToMenuBar = false
    }
    deminiaturize(nil)
    makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func setupDesktopClose(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/desktop_close", binaryMessenger: messenger)
    desktopCloseChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "minimize":
        if let self = self, self.statusItem?.button != nil {
          self.orderOut(nil)
          self.hiddenToMenuBar = NSApp.setActivationPolicy(.accessory)
        } else {
          self?.miniaturize(nil)
        }
        result(nil)
      case "quit":
        result(nil)
        NSApp.terminate(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupAppUpdate(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/app_update", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getAppVersion":
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        result(["version": version, "buildNumber": buildNumber])
      case "installUpdate":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else {
          result(FlutterError(code: "invalid_file", message: "安装包不存在", details: nil))
          return
        }
        let url = URL(fileURLWithPath: path)
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/RengarUpdater.app")
        if url.pathExtension == "dmg", FileManager.default.fileExists(atPath: helper.path) {
          let config = NSWorkspace.OpenConfiguration()
          config.createsNewApplicationInstance = true
          NSWorkspace.shared.open([url], withApplicationAt: helper, configuration: config) { app, error in
            DispatchQueue.main.async {
              if app != nil {
                result(["status": "started"])
              } else {
                result(FlutterError(code: "update_failed", message: error?.localizedDescription, details: nil))
              }
            }
          }
        } else if NSWorkspace.shared.open(url) {
          result(["status": "opened"])
        } else {
          result(FlutterError(code: "open_failed", message: "无法打开安装包", details: nil))
        }
      case "revealFile":
        guard let args = call.arguments as? [String: Any],
              let path = args["path"] as? String,
              !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else {
          result(FlutterError(code: "invalid_file", message: "安装包不存在", details: nil))
          return
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        result(nil)
      case "openUrl":
        guard let args = call.arguments as? [String: Any],
              let raw = args["url"] as? String,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
          result(FlutterError(code: "invalid_url", message: "不支持的链接地址", details: nil))
          return
        }
        if NSWorkspace.shared.open(url) {
          result(nil)
        } else {
          result(FlutterError(code: "open_url_failed", message: "无法打开链接", details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupDesktopLyrics(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/desktop_lyrics", binaryMessenger: messenger)
    desktopLyricsChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "show":
        if self.desktopLyricsPanel == nil {
          let display = self.screen ?? NSScreen.main
          let screen = display?.visibleFrame ?? NSRect(x: 0, y: 0, width: 900, height: 700)
          let width = (display?.frame.width ?? screen.width) * 0.8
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
          view.onFontSizeChange = { [weak self] delta in
            self?.desktopLyricsChannel?.invokeMethod("changeFontSize", arguments: delta)
          }
          view.onLockChange = { [weak self] locked in
            self?.desktopLyricsChannel?.invokeMethod("lockChanged", arguments: locked)
          }
          view.onOpenSettings = { [weak self] in
            guard let self = self else { return }
            self.showMainWindow()
            self.desktopLyricsChannel?.invokeMethod("openSettings", arguments: nil)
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
    let height = max(72, view.fontSize * CGFloat(view.lineCount) * 1.45 + 44)
    var frame = panel.frame
    frame.origin.y += frame.height - height
    frame.size.height = height
    panel.setFrame(frame, display: true)
  }

  private func setupStatusItem(messenger: FlutterBinaryMessenger) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    if let button = item.button {
      button.image = menuBarLogo()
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

  private func menuBarLogo() -> NSImage? {
    let size = 64
    guard let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap),
       let pixels = bitmap.bitmapData else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    NSApp.applicationIconImage.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()

    // The white mark in the app icon becomes the mask; its colored background
    // remains transparent so macOS can tint the logo for the menu bar.
    var minX = size, minY = size, maxX = -1, maxY = -1
    for y in 0..<size {
      for x in 0..<size {
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
        let brightness = min(color.redComponent, color.greenComponent, color.blueComponent)
        let alpha = max(0, min(1, (brightness - 0.65) / 0.25)) * color.alphaComponent
        let offset = y * bitmap.bytesPerRow + x * 4
        pixels[offset] = 0
        pixels[offset + 1] = 0
        pixels[offset + 2] = 0
        pixels[offset + 3] = UInt8((alpha * 255).rounded())
        if pixels[offset + 3] > 0 {
          minX = min(minX, x)
          minY = min(minY, y)
          maxX = max(maxX, x)
          maxY = max(maxY, y)
        }
      }
    }
    guard maxX >= minX, maxY >= minY, let source = bitmap.cgImage,
          let cropped = source.cropping(to: CGRect(
            x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1
          )) else { return nil }
    let scale = 19.0 / CGFloat(max(cropped.width, cropped.height))
    let imageSize = NSSize(width: CGFloat(cropped.width) * scale, height: CGFloat(cropped.height) * scale)
    let representation = NSBitmapImageRep(cgImage: cropped)
    representation.size = imageSize
    let image = NSImage(size: imageSize)
    image.addRepresentation(representation)
    image.isTemplate = true
    image.accessibilityDescription = "RengarMusic"
    return image
  }

  @objc private func statusItemClicked(_ sender: Any?) {
    guard let event = NSApp.currentEvent else { return }
    if event.type == .rightMouseUp || event.clickCount >= 2 {
      showStatusMenu()
      return
    }
    showMainWindow()
  }

  private func showStatusMenu() {
    let menu = NSMenu()
    menu.autoenablesItems = false
    let windowVisible = isVisible && !isMiniaturized && !NSApp.isHidden
    let toggleWindow = NSMenuItem(title: windowVisible ? "隐藏窗口" : "显示窗口", action: #selector(toggleMainWindow(_:)), keyEquivalent: "")
    toggleWindow.target = self
    toggleWindow.image = NSImage(systemSymbolName: windowVisible ? "eye.slash" : "eye", accessibilityDescription: toggleWindow.title)
    toggleWindow.image?.isTemplate = true
    menu.addItem(toggleWindow)
    menu.addItem(.separator())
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
      entry.image = action == "toggleDesktopLyrics"
        ? desktopLyricsMenuImage(visible: lyricsVisible)
        : NSImage(systemSymbolName: symbol, accessibilityDescription: title)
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

  @objc private func toggleMainWindow(_ sender: NSMenuItem) {
    if isVisible && !isMiniaturized && !NSApp.isHidden {
      orderOut(nil)
      hiddenToMenuBar = NSApp.setActivationPolicy(.accessory)
    } else {
      NSApp.unhide(nil)
      showMainWindow()
    }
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

extension MainFlutterWindow: NSWindowDelegate {
  func windowDidUpdate(_ notification: Notification) {
    guard !styleMask.contains(.fullScreen),
          let button = standardWindowButton(.closeButton),
          let container = button.superview?.superview,
          container.superview === contentView?.superview else { return }
    // Keep AppKit's rounded titlebar edge flush with the window.
    let height: CGFloat = 48 // Flutter desktopTitleBarHeight
    if container.frame.height != height {
      var rect = container.frame
      rect.origin.y = rect.maxY - height
      rect.size.height = height
      container.frame = rect
    }
    for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      guard let control = standardWindowButton(type), let parent = control.superview else { continue }
      let center = parent.convert(NSPoint(x: 0, y: frame.height - height / 2), from: nil)
      let offset = center.y - control.frame.midY
      if abs(offset) >= 0.5 {
        control.frame.origin.y += offset
      }
    }
  }

  func windowDidMove(_ notification: Notification) {
    saveFrame(usingName: mainWindowFrameAutosaveName)
  }

  func windowDidResize(_ notification: Notification) {
    saveFrame(usingName: mainWindowFrameAutosaveName)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    desktopCloseChannel?.invokeMethod("requestClose", arguments: nil)
    return false
  }
}

private func desktopLyricsMenuImage(visible: Bool) -> NSImage {
  let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
    guard let context = NSGraphicsContext.current?.cgContext else { return false }
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    defer { context.endTransparencyLayer() }
    NSColor.black.setStroke()
    let circle = NSBezierPath(ovalIn: NSRect(x: 1.2, y: 1.2, width: 13.6, height: 13.6))
    circle.lineWidth = 1
    circle.stroke()
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 9, weight: .semibold),
      .foregroundColor: NSColor.black,
    ]
    let text = "词" as NSString
    let size = text.size(withAttributes: attributes)
    text.draw(at: NSPoint(x: (16 - size.width) / 2, y: (16 - size.height) / 2), withAttributes: attributes)
    if !visible {
      let slash = NSBezierPath()
      slash.move(to: NSPoint(x: 2.9, y: 2.9))
      slash.line(to: NSPoint(x: 13.1, y: 13.1))
      slash.lineCapStyle = .round
      context.saveGState()
      context.setBlendMode(.clear)
      slash.lineWidth = 2.3
      slash.stroke()
      context.restoreGState()
      NSColor.black.setStroke()
      slash.lineWidth = 1.1
      slash.stroke()
    }
    return true
  }
  image.isTemplate = true
  return image
}

/// A transparent floating view that draws the same word timing as the player.
private class DesktopLyricsView: NSView {
  var onClose: (() -> Void)?
  var onLockChange: ((Bool) -> Void)?
  var onFontSizeChange: ((Int) -> Void)?
  var onOpenSettings: (() -> Void)?
  var fontSize: CGFloat = 28
  var lineCount = 2
  private var horizontalOffset: CGFloat = 0
  private var textColor = NSColor.white
  private var highlightColor = NSColor.cyan
  private var background = NSColor.clear
  private var text = "暂无歌词"
  private var next = ""
  private var lineIndex: Int?
  private var segments: [[String: Any]] = []
  private let closeButton = DesktopLyricsCloseButton()
  private let lockButton = DesktopLyricsCloseButton()
  private let smallerButton = DesktopLyricsCloseButton()
  private let largerButton = DesktopLyricsCloseButton()
  private let settingsButton = DesktopLyricsCloseButton()
  private var locked = false
  private var hovering = false
  private var lockedUnlockVisible = false
  private var hoverTrackingArea: NSTrackingArea?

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
    configureButton(smallerButton, symbol: "textformat.size.smaller", fallback: "minus", tooltip: "缩小歌词字体", action: #selector(smallerFont))
    configureButton(largerButton, symbol: "textformat.size.larger", fallback: "plus", tooltip: "放大歌词字体", action: #selector(largerFont))
    smallerButton.image = fontSizeImage(increase: false)
    largerButton.image = fontSizeImage(increase: true)
    configureButton(settingsButton, symbol: "gearshape", fallback: "gear", tooltip: "桌面歌词设置", action: #selector(openSettings))
    updateControlVisibility()
  }
  private func fontSizeImage(increase: Bool) -> NSImage {
    // Material Symbols by Google: https://github.com/google/material-design-icons/blob/master/LICENSE
    let image = NSImage(size: NSSize(width: 20, height: 20), flipped: true) { _ in
      let path = NSBezierPath()
      path.windingRule = .evenOdd
      func polygon(_ points: [(CGFloat, CGFloat)]) {
        for (index, point) in points.enumerated() {
          let scaled = NSPoint(x: point.0 * 20 / 24, y: point.1 * 20 / 24)
          if index == 0 { path.move(to: scaled) } else { path.line(to: scaled) }
        }
        path.close()
      }
      polygon([(1, 19), (6.25, 5), (8.75, 5), (14, 19), (11.6, 19), (10.325, 15.425), (4.675, 15.425), (3.4, 19)])
      polygon([(5.4, 13.4), (9.6, 13.4), (7.55, 7.6), (7.45, 7.6)])
      if increase {
        polygon([(18, 16), (18, 13), (15, 13), (15, 11), (18, 11), (18, 8), (20, 8), (20, 11), (23, 11), (23, 13), (20, 13), (20, 16)])
      } else {
        polygon([(15, 13), (15, 11), (23, 11), (23, 13)])
      }
      NSColor.black.setFill()
      path.fill()
      return true
    }
    image.isTemplate = true
    return image
  }
  private func configureButton(_ button: NSButton, symbol: String, fallback: String, tooltip: String, action: Selector) {
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) ?? NSImage(systemSymbolName: fallback, accessibilityDescription: tooltip)
    button.imagePosition = .imageOnly
    button.contentTintColor = .white
    button.isBordered = false
    button.toolTip = tooltip
    button.target = self
    button.action = action
    addSubview(button)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override var isFlipped: Bool { true }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let area = hoverTrackingArea { removeTrackingArea(area) }
    let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
    addTrackingArea(area)
    hoverTrackingArea = area
  }
  override func mouseEntered(with event: NSEvent) {
    hovering = true
    updateControlVisibility()
    needsDisplay = true
  }
  override func mouseExited(with event: NSEvent) {
    hovering = false
    lockedUnlockVisible = false
    updateControlVisibility()
    needsDisplay = true
  }
  override func layout() {
    super.layout()
    closeButton.frame = NSRect(x: bounds.midX + 50, y: 4, width: 28, height: 28)
    lockButton.frame = NSRect(x: bounds.midX - 78, y: 4, width: 28, height: 28)
    smallerButton.frame = NSRect(x: bounds.midX - 46, y: 4, width: 28, height: 28)
    largerButton.frame = NSRect(x: bounds.midX - 14, y: 4, width: 28, height: 28)
    settingsButton.frame = NSRect(x: bounds.midX + 18, y: 4, width: 28, height: 28)
  }
  @objc private func closeLyrics() { onClose?() }
  @objc private func smallerFont() { onFontSizeChange?(-1) }
  @objc private func largerFont() { onFontSizeChange?(1) }
  @objc private func openSettings() { onOpenSettings?() }
  @objc private func toggleLock() {
    setLocked(!locked)
    onLockChange?(locked)
  }
  private func setLocked(_ value: Bool) {
    guard locked != value else { return }
    locked = value
    lockedUnlockVisible = false
    lockButton.image = NSImage(systemSymbolName: locked ? "lock.open" : "lock", accessibilityDescription: locked ? "解锁桌面歌词" : "锁定桌面歌词")
    lockButton.toolTip = locked ? "解锁桌面歌词" : "锁定桌面歌词"
    updateControlVisibility()
    needsLayout = true
    needsDisplay = true
  }
  private func updateControlVisibility() {
    let controlsVisible = hovering && !locked
    closeButton.isHidden = !controlsVisible
    smallerButton.isHidden = !controlsVisible
    largerButton.isHidden = !controlsVisible
    settingsButton.isHidden = !controlsVisible
    lockButton.isHidden = locked ? !lockedUnlockVisible : !hovering
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    if locked {
      lockedUnlockVisible = true
      updateControlVisibility()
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
    setLocked(style["locked"] as? Bool ?? false)
    fontSize = CGFloat((style["fontSize"] as? NSNumber)?.doubleValue ?? 28)
    lineCount = (style["lineCount"] as? NSNumber)?.intValue == 1 ? 1 : 2
    horizontalOffset = min(50, max(-50, CGFloat((style["horizontalOffsetPercent"] as? NSNumber)?.doubleValue ?? 0)))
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
    if hovering && !locked {
      let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
      NSColor.black.withAlphaComponent(0.18).setFill()
      outline.fill()
      NSColor.white.withAlphaComponent(0.75).setStroke()
      outline.lineWidth = 2
      outline.stroke()
    }
    NSColor.black.withAlphaComponent(0.6).setFill()
    let buttons = [lockButton, smallerButton, largerButton, settingsButton, closeButton]
    for button in buttons where !button.isHidden {
      NSBezierPath(ovalIn: button.frame.insetBy(dx: 2, dy: 2)).fill()
    }
    let rowHeight = fontSize * 1.45
    let doubleLine = lineCount == 2 && lineIndex != nil
    let count = doubleLine ? 2 : 1
    let top = 36 + (bounds.height - 36 - CGFloat(count) * rowHeight) / 2
    if doubleLine && horizontalOffset != 0, let index = lineIndex {
      let currentOnTop = index % 2 == 0
      let currentOnLeft = currentOnTop == (horizontalOffset > 0)
      drawLine(text, at: currentOnTop ? top : top + rowHeight, alignment: currentOnLeft ? .left : .right, highlighted: true)
      drawLine(next, at: currentOnTop ? top + rowHeight : top, alignment: currentOnLeft ? .right : .left, highlighted: false)
    } else if doubleLine {
      drawLine(text, at: top, alignment: .center, highlighted: true)
      drawLine(next, at: top + rowHeight, alignment: .center, highlighted: false)
    } else {
      drawLine(text, at: top, alignment: .center, highlighted: true)
    }
  }
  private func drawLine(_ line: String, at y: CGFloat, alignment: NSTextAlignment, highlighted: Bool) {
    guard !line.isEmpty else { return }
    let inset = min(20, max(0, (bounds.width - 80) / 2))
    let available = max(1, bounds.width - 2 * inset)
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
    let offset = min(bounds.width * abs(horizontalOffset) / 100, max(0, (available - width) / 2))
    let centerX = (bounds.width - width) / 2
    let x: CGFloat
    switch alignment {
    case .left: x = centerX - offset
    case .right: x = centerX + offset
    default: x = centerX
    }
    let point = NSPoint(x: x, y: y + (fontSize * 1.45 - font.ascender + font.descender) / 2)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSBezierPath(rect: NSRect(x: inset, y: y - 5, width: available, height: fontSize * 1.6 + 10)).addClip()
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

extension MainFlutterWindow: NSDraggingDestination {
  private func sourceURLs(_ sender: NSDraggingInfo) -> [URL] {
    let urls = sender.draggingPasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    return urls.filter { $0.pathExtension.lowercased() == "js" }
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    sourceURLs(sender).isEmpty ? [] : .copy
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let urls = sourceURLs(sender)
    guard !urls.isEmpty else { return false }
    SourceFiles.shared.receive(urls)
    return true
  }
}
