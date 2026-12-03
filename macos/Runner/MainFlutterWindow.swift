import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var accessedDirectories: [String: URL] = [:]

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.contentMinSize = NSSize(width: 640, height: 480)

    RegisterGeneratedPlugins(registry: flutterViewController)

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
