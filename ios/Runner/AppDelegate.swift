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
  }
}
