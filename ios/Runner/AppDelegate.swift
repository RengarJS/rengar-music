import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: "rengar_music/device_info",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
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
      result(["type": type, "model": UIDevice.current.model])
    }

    let updateChannel = FlutterMethodChannel(
      name: "rengar_music/app_update",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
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
