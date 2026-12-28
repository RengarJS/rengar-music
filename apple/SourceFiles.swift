#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif
import Foundation

final class SourceFiles {
  static let shared = SourceFiles()
  private var channel: FlutterMethodChannel?

  private static func read(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    return try handle.read(upToCount: 4 * 1024 * 1024 + 1) ?? Data()
  }

#if os(iOS)
  private var drops: [Result<Data, Error>] = []

  func receiveDrop(_ url: URL?) {
    let result = Result<Data, Error> {
      guard let url else { throw CocoaError(.fileReadUnknown) }
      return try Self.read(url)
    }
    DispatchQueue.main.async {
      self.drops.append(result)
      self.channel?.invokeMethod("available", arguments: nil)
    }
  }
#else
  private var pending: [URL] = []
#endif

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "rengar_music/source_files", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "take" else { result(FlutterMethodNotImplemented); return }
      guard let self else { result(nil); return }
#if os(iOS)
      guard !self.drops.isEmpty else { result(nil); return }
      switch self.drops.removeFirst() {
      case .success(let data): result(FlutterStandardTypedData(bytes: data))
      case .failure(let error):
        result(FlutterError(code: "read_failed", message: error.localizedDescription, details: nil))
      }
#else
      guard !self.pending.isEmpty else { result(nil); return }
      let url = self.pending.removeFirst()
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let data = try Self.read(url)
          DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: data)) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "read_failed", message: error.localizedDescription, details: nil))
          }
        }
      }
#endif
    }
  }

#if os(macOS)
  func receive(_ urls: [URL]) {
    for url in urls where url.isFileURL && url.pathExtension.lowercased() == "js" {
      if !pending.contains(url) { pending.append(url) }
    }
    if !pending.isEmpty { channel?.invokeMethod("available", arguments: nil) }
  }
#endif
}
