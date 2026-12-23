#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif
import Foundation

final class SourceFiles {
  static let shared = SourceFiles()
  private var pending: [URL] = []
  private var channel: FlutterMethodChannel?

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/source_files", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "take" else { result(FlutterMethodNotImplemented); return }
      guard let self = self, !self.pending.isEmpty else { result(nil); return }
      let url = self.pending.removeFirst()
      DispatchQueue.global(qos: .userInitiated).async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
          guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
          }
          let handle = try FileHandle(forReadingFrom: url)
          defer { try? handle.close() }
          let data = try handle.read(upToCount: 4 * 1024 * 1024 + 1) ?? Data()
          DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "read_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }

  func receive(_ urls: [URL]) {
    for url in urls where url.isFileURL && url.pathExtension.lowercased() == "js" {
      if !pending.contains(url) { pending.append(url) }
    }
    if !pending.isEmpty { channel?.invokeMethod("available", arguments: nil) }
  }
}
