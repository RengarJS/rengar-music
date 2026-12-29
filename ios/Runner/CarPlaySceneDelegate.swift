import CarPlay
import Flutter

final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPInterfaceControllerDelegate {
  private static var channel: FlutterMethodChannel?
  private static weak var connected: CarPlaySceneDelegate?
  private static var ready = false
  private var interface: CPInterfaceController?
  private let root = CPListTemplate(title: "Rengar Music", sections: [])

  static func register(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "rengar_music/carplay", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { call, result in
      guard call.method == "ready" else { result(FlutterMethodNotImplemented); return }
      ready = true
      connected?.showMenu()
      result(nil)
    }
  }

  func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                didConnect controller: CPInterfaceController) {
    Self.connected = self
    interface = controller
    controller.delegate = self
    showMenu()
    controller.setRootTemplate(root, animated: false, completion: nil)
  }

  func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                didDisconnectInterfaceController controller: CPInterfaceController) {
    controller.delegate = nil
    interface = nil
    if Self.connected === self { Self.connected = nil }
  }

  private func showMenu() {
    guard Self.ready else {
      root.emptyViewTitleVariants = ["请先在 iPhone 上完成初始化"]
      return
    }
    let entries = [
      ("播放队列", "queue", "music.note.list"), ("我喜欢的音乐", "list:favorites", "heart"),
      ("最近播放", "recent", "clock"), ("我的歌单", "lists", "music.note"),
      ("本地歌曲", "list:local_audio", "folder"), ("已下载", "downloads", "arrow.down.circle")
    ]
    let items = entries.prefix(CPListTemplate.maximumItemCount).map { title, key, icon in
      let item = CPListItem(text: title, detailText: nil, image: UIImage(systemName: icon))
      item.accessoryType = .disclosureIndicator
      item.handler = { [weak self] _, done in
        self?.open(title, key)
        done()
      }
      return item
    }
    root.updateSections([CPListSection(items: items)])
  }

  private func open(_ title: String, _ key: String) {
    let list = CPListTemplate(title: title, sections: [])
    list.emptyViewTitleVariants = ["正在加载…"]
    list.userInfo = key
    interface?.pushTemplate(list, animated: true, completion: nil)
  }

  func templateWillAppear(_ template: CPTemplate, animated: Bool) {
    guard let list = template as? CPListTemplate, let key = list.userInfo as? String else { return }
    load(list, key, 0)
  }

  private func load(_ list: CPListTemplate, _ key: String, _ offset: Int) {
    let limit = min(40, CPListTemplate.maximumItemCount - 2)
    Self.channel?.invokeMethod("browse", arguments: [key, offset, limit] as [Any]) {
      [weak self, weak list] value in
      guard let self, let list, self.interface != nil else { return }
      guard let rows = value as? [[String: Any]] else {
        let retry = CPListItem(text: "加载失败，点击重试", detailText: nil)
        retry.handler = { [weak self, weak list] _, done in
          if let list { self?.load(list, key, offset) }
          done()
        }
        list.updateSections([CPListSection(items: [retry])])
        return
      }
      list.emptyViewTitleVariants = [key == "lists" ? "暂无歌单" : "暂无歌曲"]
      let items = rows.map { row in
        let title = row["title"] as? String ?? ""
        let item = CPListItem(text: title, detailText: row["artist"] as? String)
        item.isPlaying = row["playing"] as? Bool ?? false
        if row["list"] != nil { item.accessoryType = .disclosureIndicator }
        item.handler = { [weak self, weak list] _, done in
          guard let self, let list else { done(); return }
          if let next = row["offset"] as? Int {
            self.load(list, key, next)
          } else if let child = row["list"] as? String {
            self.open(title, child)
          } else if let token = row["token"] as? Int {
            Self.channel?.invokeMethod("play", arguments: token) { [weak self, weak list] result in
              defer { done() }
              guard let self, let list, let controller = self.interface,
                    controller.topTemplate === list else { return }
              if result as? Bool == true {
                controller.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
              } else {
                let action = CPAlertAction(title: "好", style: .default) { _ in }
                let alert = CPAlertTemplate(titleVariants: ["播放失败，请在 iPhone 上检查歌曲或音源"], actions: [action])
                controller.presentTemplate(alert, animated: true, completion: nil)
              }
            }
            return
          }
          done()
        }
        return item
      }
      list.updateSections(items.isEmpty ? [] : [CPListSection(items: items)])
    }
  }
}
