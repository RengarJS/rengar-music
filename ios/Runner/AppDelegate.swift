import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Either scene can launch first. Both must use the same playback queue.
  let engine = FlutterEngine(name: "RengarMusic")
  private let audioFolder = AudioFolderPicker()
  private let sourceScenes = SourceSceneHandler()
  private var playbackTasks: [Int: UIBackgroundTaskIdentifier] = [:]
  private var nextPlaybackTask = 0

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    engine.run()
    registerPlugins()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func registerPlugins() {
    CarPlaySceneDelegate.register(engine.binaryMessenger)
    engine.registrar(forPlugin: "RengarSourceFiles")?.addSceneDelegate(sourceScenes)
    SourceFiles.shared.attach(engine.binaryMessenger)
    GeneratedPluginRegistrant.register(with: engine)
    let localAudio = FlutterMethodChannel(name: "rengar_music/local_audio",
      binaryMessenger: engine.binaryMessenger)
    localAudio.setMethodCallHandler { [weak self] call, result in
      guard let picker = self?.audioFolder else { result(nil); return }
      switch call.method {
      case "openFolder": picker.open(result)
      case "closeFolder": picker.close(); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    let playbackTaskChannel = FlutterMethodChannel(
      name: "rengar_music/playback_task",
      binaryMessenger: engine.binaryMessenger
    )
    playbackTaskChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "begin":
        self.nextPlaybackTask += 1
        let token = self.nextPlaybackTask
        let task = UIApplication.shared.beginBackgroundTask(withName: "Switch playback track") { [weak self] in
          self?.endPlaybackTask(token)
        }
        guard task != .invalid else {
          result(nil)
          return
        }
        self.playbackTasks[token] = task
        result(token)
      case "end":
        guard let token = call.arguments as? Int else {
          result(FlutterError(code: "invalid_task", message: "Invalid playback task", details: nil))
          return
        }
        // just_audio starts playback asynchronously after loading finishes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
          self?.endPlaybackTask(token)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let channel = FlutterMethodChannel(
      name: "rengar_music/device_info",
      binaryMessenger: engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "getInfo" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let type: String
      switch UIDevice.current.userInterfaceIdiom {
      case .phone: type = "mobile"
      case .pad: type = "pad"
      case .mac: type = "pc"
      default: type = "unknown"
      }
      #if targetEnvironment(simulator)
      let isSimulator = true
      #else
      let isSimulator = false
      #endif
      result(["type": type, "model": UIDevice.current.model, "isSimulator": isSimulator] as [String: Any])
    }

    let updateChannel = FlutterMethodChannel(
      name: "rengar_music/app_update",
      binaryMessenger: engine.binaryMessenger
    )
    updateChannel.setMethodCallHandler { [weak self] call, result in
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
        DispatchQueue.main.async {
          guard let presenter = self?.topViewController() else {
            result(FlutterError(code: "no_presenter", message: "无法弹出打开方式选择窗口", details: nil))
            return
          }
          let fileURL = URL(fileURLWithPath: path)
          let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
          if let popover = activity.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
              x: presenter.view.bounds.midX,
              y: presenter.view.bounds.midY,
              width: 1,
              height: 1
            )
            popover.permittedArrowDirections = []
          }
          presenter.present(activity, animated: true) {
            result(["status": "chooser_opened"])
          }
        }
      case "openUrl":
        guard let args = call.arguments as? [String: Any],
              let raw = args["url"] as? String,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
          result(FlutterError(code: "invalid_url", message: "不支持的链接地址", details: nil))
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { success in
            if success {
              result(nil)
            } else {
              result(FlutterError(code: "open_url_failed", message: "无法打开链接", details: nil))
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func endPlaybackTask(_ token: Int) {
    guard let task = playbackTasks.removeValue(forKey: token) else { return }
    UIApplication.shared.endBackgroundTask(task)
  }

  private func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
    let windows = scenes.flatMap { $0.windows }
    let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
    var top = window?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }
}

private final class SourceSceneHandler: NSObject, FlutterSceneLifeCycleDelegate, UIDropInteractionDelegate {
  private lazy var drop = UIDropInteraction(delegate: self)

  func sceneDidBecomeActive(_ scene: UIScene) {
    guard let window = (scene.delegate as? FlutterSceneDelegate)?.window,
          drop.view !== window else { return }
    window.addInteraction(drop)
  }

  private func sourceType(_ provider: NSItemProvider) -> String? {
    SourceFiles.dropType(provider.registeredTypeIdentifiers, name: provider.suggestedName)
  }

  func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
    session.items.contains { sourceType($0.itemProvider) != nil }
  }

  func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
    UIDropProposal(operation: .copy)
  }

  func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
    for item in session.items {
      let provider = item.itemProvider
      guard let type = sourceType(provider) else { continue }
      if type == UTType.fileURL.identifier {
        // A file URL representation contains the location, not the script bytes.
        provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
          let url = (item as? URL) ?? (item as? Data).flatMap {
            URL(dataRepresentation: $0, relativeTo: nil)
          }
          SourceFiles.shared.receiveDrop(url?.isFileURL == true ? url : nil)
        }
      } else {
        provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
          SourceFiles.shared.receiveDrop(url)
        }
      }
    }
  }

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
             options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    receive(connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) -> Bool {
    receive(contexts)
  }

  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    let urls = contexts.map(\.url).filter { $0.isFileURL && $0.pathExtension.lowercased() == "js" }
    guard !urls.isEmpty else { return false }
    for url in urls { SourceFiles.shared.receiveDrop(url) }
    return true
  }
}

private final class AudioFolderPicker: NSObject, UIDocumentPickerDelegate {
  private var pending: FlutterResult?
  private var folder: URL?

  func open(_ result: @escaping FlutterResult) {
    guard pending == nil, folder == nil,
      var presenter = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
      result(FlutterError(code: "busy", message: "无法选择文件夹", details: nil))
      return
    }
    while let next = presenter.presentedViewController { presenter = next }
    pending = result
    let picker = UIDocumentPickerViewController(documentTypes: ["public.folder"], in: .open)
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pending?(nil)
    pending = nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    defer { pending = nil }
    guard let url = urls.first, url.startAccessingSecurityScopedResource() else {
      pending?(FlutterError(code: "access", message: "无法访问文件夹", details: nil))
      return
    }
    folder = url
    pending?(url.path)
  }

  func close() {
    folder?.stopAccessingSecurityScopedResource()
    folder = nil
  }
}

extension SourceFiles {
  static func dropType(_ identifiers: [String], name: String?) -> String? {
    if let script = identifiers.first(where: { UTType($0)?.conforms(to: .javaScript) == true }) {
      return script
    }
    guard name?.lowercased().hasSuffix(".js") == true else { return nil }
    if identifiers.contains(UTType.fileURL.identifier) { return UTType.fileURL.identifier }
    return identifiers.first { UTType($0)?.conforms(to: .plainText) == true }
      ?? identifiers.first { $0 == UTType.data.identifier }
  }
}
