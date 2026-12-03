import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var desktopLyricsPanel: NSPanel?
  private var desktopLyricsLabel: NSTextField?
  private var accessedDirectories: [String: URL] = [:]
  private var statusItem: NSStatusItem?
  private var statusChannel: FlutterMethodChannel?
  private var singleClick: DispatchWorkItem?
  private var hasSong = false
  private var isPlaying = false
  private var isFavorite = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = NSSize(width: 640, height: 480)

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
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "show":
        if self.desktopLyricsPanel == nil {
          let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 900, height: 700)
          let width = min(720, screen.width)
          let panel = NSPanel(contentRect: NSRect(x: screen.midX - width / 2, y: screen.minY + 80, width: width, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
          panel.isOpaque = false
          panel.backgroundColor = NSColor.black.withAlphaComponent(0.72)
          panel.hasShadow = true
          panel.level = .floating
          panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
          panel.isMovableByWindowBackground = true
          panel.hidesOnDeactivate = false
          panel.isReleasedWhenClosed = false
          panel.contentView?.wantsLayer = true
          panel.contentView?.layer?.cornerRadius = 12
          let label = NSTextField(wrappingLabelWithString: "暂无歌词")
          label.alignment = .center
          label.textColor = .white
          label.font = NSFont.systemFont(ofSize: 24, weight: .semibold)
          label.maximumNumberOfLines = 3
          label.lineBreakMode = .byTruncatingTail
          label.translatesAutoresizingMaskIntoConstraints = false
          panel.contentView?.addSubview(label)
          NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: panel.contentView!.leadingAnchor, constant: 20),
            label.trailingAnchor.constraint(equalTo: panel.contentView!.trailingAnchor, constant: -20),
            label.centerYAnchor.constraint(equalTo: panel.contentView!.centerYAnchor),
          ])
          self.desktopLyricsPanel = panel
          self.desktopLyricsLabel = label
        }
        self.desktopLyricsPanel?.orderFrontRegardless()
        result(nil)
      case "hide":
        self.desktopLyricsPanel?.orderOut(nil)
        result(nil)
      case "setText":
        self.desktopLyricsLabel?.stringValue = (call.arguments as? [String: Any])?["text"] as? String ?? ""
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupStatusItem(messenger: FlutterBinaryMessenger) {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    if let button = item.button {
      button.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Rengar Music")
      button.image?.isTemplate = true
      button.target = self
      button.action = #selector(statusItemClicked(_:))
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
      button.toolTip = "Rengar Music"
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
    for (title, action, enabled) in [
      (isPlaying ? "暂停" : "播放", "togglePlayback", hasSong),
      ("上一首", "previousTrack", hasSong),
      ("下一首", "nextTrack", hasSong),
      (isFavorite ? "已添加到我喜欢" : "添加到我喜欢", "addFavorite", hasSong && !isFavorite),
    ] {
      let entry = NSMenuItem(title: title, action: #selector(statusMenuAction(_:)), keyEquivalent: "")
      entry.target = self
      entry.representedObject = action
      entry.isEnabled = enabled
      menu.addItem(entry)
    }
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
