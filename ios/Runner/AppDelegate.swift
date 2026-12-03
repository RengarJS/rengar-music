import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private let bookmarkKey = "rengarMusicDownloadsBookmark"
  private var downloadURL: URL?
  private var pendingResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "rengar_music/download_storage",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "root":
        result(self.restoreDownloadURL()?.path)
      case "ensureAccess":
        if let url = self.restoreDownloadURL() {
          result(url.path)
        } else if self.pendingResult != nil {
          result(FlutterError(code: "busy", message: "正在选择下载目录", details: nil))
        } else if let controller = self.presentingController() {
          self.pendingResult = result
          let alert = UIAlertController(
            title: "选择下载文件夹",
            message: "请选择系统的“下载”文件夹，歌曲将保存到其中的 RengarMusic 文件夹。",
            preferredStyle: .alert
          )
          alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            self?.pendingResult?(nil)
            self?.pendingResult = nil
          })
          alert.addAction(UIAlertAction(title: "选择文件夹", style: .default) { [weak self, weak controller, weak alert] _ in
            alert?.dismiss(animated: true) {
              guard let self = self, let controller = controller else { return }
              let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
              picker.delegate = self
              picker.allowsMultipleSelection = false
              controller.present(picker, animated: true)
            }
          })
          controller.present(alert, animated: true)
        } else {
          result(FlutterError(code: "unavailable", message: "无法打开文件选择器", details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func presentingController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    var controller = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
    while let presented = controller?.presentedViewController { controller = presented }
    return controller
  }

  private func restoreDownloadURL() -> URL? {
    if let url = downloadURL { return url }
    guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
    do {
      var stale = false
      let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
      guard !stale, url.startAccessingSecurityScopedResource() else { return nil }
      downloadURL = url
      return url
    } catch {
      return nil
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { pendingResult = nil }
    guard let url = urls.first, url.startAccessingSecurityScopedResource() else {
      pendingResult?(FlutterError(code: "denied", message: "无法访问所选目录", details: nil))
      return
    }
    do {
      let bookmark = try url.bookmarkData()
      UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
      downloadURL = url
      pendingResult?(url.path)
    } catch {
      url.stopAccessingSecurityScopedResource()
      pendingResult?(FlutterError(code: "bookmark", message: "无法保存目录权限", details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingResult?(nil)
    pendingResult = nil
  }
}
