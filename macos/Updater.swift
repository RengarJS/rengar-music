import AppKit
import CryptoKit

private let files = FileManager.default
private let appID = "com.RengarJS.RengarMusic"

private struct Failure: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

private func run(_ executable: String, _ arguments: [String]) throws {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: executable)
  process.arguments = arguments
  try process.run()
  process.waitUntilExit()
  guard process.terminationStatus == 0 else { throw Failure("无法处理安装包，请手动安装。") }
}

private struct Release: Decodable {
  struct Asset: Decodable {
    let name: String
    let digest: String?
  }
  let tag_name: String
  let assets: [Asset]
  let draft, prerelease: Bool

  func verify(_ image: URL, current: String) throws -> String {
    let version = String(tag_name.dropFirst())
    let pattern = #"^[0-9]+\.[0-9]+\.[0-9]+$"#
    guard !draft, !prerelease, tag_name.hasPrefix("v"),
          [current, version].allSatisfy({ $0.range(of: pattern, options: .regularExpression) != nil }),
          version.compare(current, options: .numeric) == .orderedDescending,
          image.lastPathComponent == "RengarMusic-\(version)-macos-arm-64.dmg",
          let digest = assets.first(where: { $0.name == image.lastPathComponent })?.digest
    else { throw Failure("版本或校验信息已变化，请重新检查更新。") }
    let data = try Data(contentsOf: image, options: .mappedIfSafe)
    let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    guard digest == "sha256:" + hash else { throw Failure("安装包校验失败，请重新下载。") }
    return version
  }
}

private func stage(_ image: URL, in folder: URL, version: String) throws -> URL {
  let mount = folder.appendingPathComponent("volume")
  try files.createDirectory(at: mount, withIntermediateDirectories: false)
  try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen",
                              "-mountpoint", mount.path, image.path])
  defer { try? run("/usr/bin/hdiutil", ["detach", mount.path]) }
  let staged = folder.appendingPathComponent("RengarMusic.app")
  try files.copyItem(at: mount.appendingPathComponent("RengarMusic.app"), to: staged)
  guard let bundle = Bundle(url: staged), bundle.bundleIdentifier == appID,
        bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == version,
        bundle.executableArchitectures?.contains(NSNumber(value: CPU_TYPE_ARM64)) == true else { throw Failure("安装包与当前应用不匹配。") }
  try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
  return staged
}

private func swap(_ first: URL, _ second: URL) throws {
  guard renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 else {
    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
  }
}

@main
@MainActor
final class Updater: NSObject, NSApplicationDelegate {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = Updater()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }

  private var started = false

  func application(_ application: NSApplication, open urls: [URL]) {
    guard !started else { return }
    started = true
    Task { await start(urls) }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    if !started { NSApp.terminate(nil) }
  }

  private func start(_ urls: [URL]) async {
    let app = NSApplication.shared
    defer { app.terminate(nil) }
    do {
      guard urls.count == 1, let image = urls.first, image.isFileURL,
            image.pathExtension.lowercased() == "dmg"
      else { throw Failure("请选择一个 DMG 安装包。") }
      try await install(image)
    } catch {
      app.activate(ignoringOtherApps: true)
      let alert = NSAlert(error: error)
      alert.messageText = "自动更新失败"
      alert.informativeText = error.localizedDescription + "\n可在访达中打开 DMG 手动安装。"
      alert.runModal()
    }
  }

  private func install(_ source: URL) async throws {
    let target = Bundle.main.bundleURL.deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let identity = try target.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
    guard let identity, target.lastPathComponent == "RengarMusic.app",
          let old = NSRunningApplication.runningApplications(withBundleIdentifier: appID)
            .first(where: { $0.bundleURL?.path == target.path }),
          let current = Bundle(url: target)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    else { throw Failure("无法识别当前运行的应用，请从 RengarMusic 内重新启动安装助手。") }
    guard files.isWritableFile(atPath: target.deletingLastPathComponent().path)
    else { throw Failure("请将应用安装到可写的应用程序目录后重试。") }

    // Never trust the invoking process or the download proxy for the expected hash.
    let url = URL(string: "https://api.github.com/repos/RengarJS/rengar-music/releases/latest")!
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
    request.setValue("RengarMusic", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw Failure("无法向 GitHub 确认最新版本。")
    }
    let release = try JSONDecoder().decode(Release.self, from: data)
    let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                               appropriateFor: target, create: true)
    var cleanup = true
    defer { if cleanup { try? files.removeItem(at: folder) } }
    let image = folder.appendingPathComponent(source.lastPathComponent)
    guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else { throw Failure("安装包文件无效。") }
    try files.copyItem(at: source, to: image)
    let version = try release.verify(image, current: current)
    let staged = try stage(image, in: folder, version: version)

    NSApp.activate(ignoringOtherApps: true)
    let prompt = NSAlert()
    prompt.messageText = "安装 RengarMusic \(version) 并重启？"
    prompt.informativeText = "当前播放将中断。"
    prompt.addButton(withTitle: "安装并重启")
    prompt.addButton(withTitle: "取消")
    guard prompt.runModal() == .alertFirstButtonReturn else { return }
    guard identity.isEqual(try target.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier)
    else { throw Failure("应用已被移动或替换，请重新检查更新。") }
    guard !old.isTerminated, old.terminate() else { throw Failure("无法退出当前应用。") }
    for _ in 0..<150 where !old.isTerminated {
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    guard old.isTerminated, !NSRunningApplication.runningApplications(withBundleIdentifier: appID)
      .contains(where: { $0.bundleURL?.path == target.path })
    else { throw Failure("应用仍在运行，已取消替换。") }
    var swapped = false
    do {
      try swap(target, staged)
      swapped = true
      _ = try await NSWorkspace.shared.openApplication(at: target, configuration: .init())
    } catch {
      if swapped {
        cleanup = false
        do { try swap(target, staged) }
        catch { throw Failure("无法恢复旧版，备份位于 \(staged.path)") }
        cleanup = true
      }
      _ = try? await NSWorkspace.shared.openApplication(at: target, configuration: .init())
      throw error
    }
  }
}
