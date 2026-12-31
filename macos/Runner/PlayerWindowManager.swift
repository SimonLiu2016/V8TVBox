import Cocoa
import FlutterMacOS

/// 管理独立原生 macOS 播放窗口（单窗复用）。
///
/// 主窗口通过 `com.v8tv.app/player_window` 调用 `openPlayer` 打开或切换播放内容；
/// 播放窗口通过 `com.v8tv.app/player_window_control` 与原生层交互（置顶、全屏、拖拽、安全关闭）。
final class PlayerWindowManager: NSObject, NSWindowDelegate {
  static let shared = PlayerWindowManager()

  private var mainChannel: FlutterMethodChannel?
  private var playerWindow: NSWindow?
  private var playerViewController: FlutterViewController?
  private var playerChannel: FlutterMethodChannel?

  private var pendingPayload: String?
  private var isPlayerReady = false
  private var isClosing = false

  private override init() {
    super.init()
  }

  /// 绑定主窗口的 BinaryMessenger，接收打开/关闭播放窗口请求。
  func attachMainMessenger(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "com.v8tv.app/player_window",
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "openPlayer":
        guard let payload = call.arguments as? String else {
          result(
            FlutterError(
              code: "INVALID_ARGS",
              message: "Expected JSON string payload",
              details: nil
            )
          )
          return
        }
        DispatchQueue.main.async {
          self.openOrReusePlayer(payload: payload)
          result(true)
        }
      case "closePlayer":
        DispatchQueue.main.async {
          self.requestGracefulClose()
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.mainChannel = channel
  }

  /// 打开独立播放窗口；若已打开则直接复用并切换播放内容，同时置前获得焦点。
  private func openOrReusePlayer(payload: String) {
    if isClosing {
      destroyPlayerWindow()
    }

    if let existingWindow = playerWindow, playerViewController != nil {
      if isPlayerReady {
        playerChannel?.invokeMethod("loadMedia", arguments: payload)
      } else {
        pendingPayload = payload
      }
      if existingWindow.isMiniaturized {
        existingWindow.deminiaturize(nil)
      }
      existingWindow.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      return
    }

    pendingPayload = payload
    isPlayerReady = false
    isClosing = false

    let project = FlutterDartProject()
    project.dartEntrypointArguments = ["--window=player"]

    let vc = FlutterViewController(project: project)
    RegisterGeneratedPlugins(registry: vc)

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1120, height: 630),
      styleMask: [
        .titled,
        .closable,
        .miniaturizable,
        .resizable,
        .fullSizeContentView,
      ],
      backing: .buffered,
      defer: false
    )
    window.title = "V8 视听 播放器"
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = false
    window.backgroundColor = .black
    window.isReleasedWhenClosed = false
    window.minSize = NSSize(width: 640, height: 360)
    window.collectionBehavior.insert(.fullScreenPrimary)
    window.contentViewController = vc
    window.delegate = self
    window.center()

    let controlChannel = FlutterMethodChannel(
      name: "com.v8tv.app/player_window_control",
      binaryMessenger: vc.engine.binaryMessenger
    )
    controlChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      DispatchQueue.main.async {
        switch call.method {
        case "ready":
          self.isPlayerReady = true
          if let pending = self.pendingPayload {
            self.pendingPayload = nil
            self.playerChannel?.invokeMethod("loadMedia", arguments: pending)
          }
          result(nil)
        case "closeWindow":
          self.destroyPlayerWindow()
          result(nil)
        case "setAlwaysOnTop":
          let enabled = (call.arguments as? Bool) ?? false
          self.playerWindow?.level = enabled ? .floating : .normal
          result(enabled)
        case "toggleFullscreen":
          self.playerWindow?.toggleFullScreen(nil)
          result(nil)
        case "isFullscreen":
          let fs = self.playerWindow?.styleMask.contains(.fullScreen) ?? false
          result(fs)
        case "setTitle":
          if let title = call.arguments as? String, !title.isEmpty {
            self.playerWindow?.title = title
          }
          result(nil)
        case "startDrag":
          if let event = NSApp.currentEvent {
            self.playerWindow?.performDrag(with: event)
          }
          result(nil)
        case "toggleZoom":
          self.playerWindow?.zoom(nil)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    self.playerViewController = vc
    self.playerWindow = window
    self.playerChannel = controlChannel

    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  /// 系统红叉或外部请求关闭时：先隐藏窗口，通知 Dart 停播并保存进度，超时兜底强制销毁。
  func requestGracefulClose() {
    guard let window = playerWindow else { return }
    if isClosing { return }
    isClosing = true

    if window.styleMask.contains(.fullScreen) {
      window.toggleFullScreen(nil)
    }
    window.orderOut(nil)

    if isPlayerReady, let channel = playerChannel {
      channel.invokeMethod("willClose", arguments: nil)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
        guard let self = self, self.isClosing else { return }
        self.destroyPlayerWindow()
      }
    } else {
      destroyPlayerWindow()
    }
  }

  /// 彻底销毁播放窗口与次级 FlutterViewController，确保零 libmpv 音频或线程残留。
  private func destroyPlayerWindow() {
    playerChannel?.setMethodCallHandler(nil)
    playerChannel = nil

    if let window = playerWindow {
      window.delegate = nil
      window.contentViewController = nil
      window.close()
    }
    playerViewController = nil
    playerWindow = nil
    pendingPayload = nil
    isPlayerReady = false
    isClosing = false
  }

  // MARK: - NSWindowDelegate

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if sender == playerWindow {
      requestGracefulClose()
      return false
    }
    return true
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    playerChannel?.invokeMethod("fullscreenChanged", arguments: true)
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    playerChannel?.invokeMethod("fullscreenChanged", arguments: false)
  }
}
