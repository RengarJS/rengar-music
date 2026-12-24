import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func application(_ application: NSApplication, open urls: [URL]) {
    SourceFiles.shared.receive(urls)
    (application.windows.first { $0 is MainFlutterWindow } as? MainFlutterWindow)?.showMainWindow()
  }

  private var quitTimer: Timer?
  private var quitKey: CGKeyCode = 0
  private var deadline: TimeInterval = 0
  private lazy var quitHint: NSPanel = {
    let panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 350, height: 74),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.level = .floating
    panel.ignoresMouseEvents = true
    let view = panel.contentView!
    view.wantsLayer = true
    view.layer?.cornerRadius = 16
    view.layer?.backgroundColor = NSColor(white: 0.35, alpha: 0.9).cgColor
    let label = NSTextField(labelWithString: "按住 ⌘Q 键即可退出")
    label.font = .boldSystemFont(ofSize: 22)
    label.textColor = .white
    label.sizeToFit()
    label.setFrameOrigin(NSPoint(x: view.bounds.midX - label.frame.midX,
                                 y: view.bounds.midY - label.frame.midY))
    view.addSubview(label)
    return panel
  }()

  override func awakeFromNib() {
    super.awakeFromNib()
    NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
      guard let self = self else { return event }
      let commandOnly = event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command
      if event.type == .keyDown && commandOnly && event.charactersIgnoringModifiers?.lowercased() == "q" {
        if !event.isARepeat {
          self.startQuitHold(key: event.keyCode)
        }
        return nil
      }
      if self.quitTimer != nil && event.type == .keyUp && event.keyCode == self.quitKey {
        self.cancelQuitHold()
        return nil
      }
      if self.quitTimer != nil && (!commandOnly || event.type == .keyDown) {
        self.cancelQuitHold()
      }
      return event
    }
    NotificationCenter.default.addObserver(self, selector: #selector(cancelQuitHold),
      name: NSApplication.didResignActiveNotification, object: NSApp)
  }

  private func startQuitHold(key: CGKeyCode) {
    quitTimer?.invalidate()
    guard let frame = NSApp.keyWindow?.frame ?? NSScreen.main?.visibleFrame else { return }
    NSObject.cancelPreviousPerformRequests(withTarget: quitHint, selector: #selector(NSWindow.orderOut(_:)), object: nil)
    quitKey = key
    quitHint.setFrameOrigin(NSPoint(x: frame.midX - quitHint.frame.width / 2,
                                    y: frame.midY - quitHint.frame.height / 2))
    quitHint.orderFront(nil)
    deadline = ProcessInfo.processInfo.systemUptime + 1
    // macOS may suppress keyUp while Command is down.
    quitTimer = Timer.scheduledTimer(timeInterval: 0.03, target: self,
      selector: #selector(checkQuitHold), userInfo: nil, repeats: true)
  }

  @objc private func checkQuitHold() {
    guard NSApp.isActive, NSEvent.modifierFlags.contains(.command),
          CGEventSource.keyState(.combinedSessionState, key: quitKey) else {
      cancelQuitHold()
      return
    }
    if ProcessInfo.processInfo.systemUptime >= deadline {
      cancelQuitHold()
      NSApp.terminate(nil)
    }
  }

  @objc private func cancelQuitHold() {
    guard let timer = quitTimer else { return }
    timer.invalidate()
    quitTimer = nil
    quitHint.perform(#selector(NSWindow.orderOut(_:)), with: nil, afterDelay: 0.8)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if let window = sender.windows.first(where: { $0 is MainFlutterWindow }) as? MainFlutterWindow {
      window.showMainWindow()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
