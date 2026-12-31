import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // 无原生标题栏沉浸式暗色窗口
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.isMovableByWindowBackground = false
    self.backgroundColor = NSColor(
      red: 0x0A / 255.0,
      green: 0x0A / 255.0,
      blue: 0x0A / 255.0,
      alpha: 1.0
    )
    self.minSize = NSSize(width: 960, height: 620)
    if windowFrame.width < 1180 || windowFrame.height < 720 {
      self.setContentSize(NSSize(width: 1280, height: 800))
      self.center()
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    // 主窗口拖拽 / 最大化通道
    let windowChannel = FlutterMethodChannel(
      name: "com.v8en.tv/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    windowChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "startDrag":
        if let event = NSApp.currentEvent {
          self.performDrag(with: event)
        }
        result(nil)
      case "toggleZoom":
        self.zoom(nil)
        result(nil)
      case "getSystemProxy":
        result(Self.readSystemHttpProxy())
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // 注册独立原生播放窗口管理通道
    PlayerWindowManager.shared.attachMainMessenger(
      flutterViewController.engine.binaryMessenger
    )

    super.awakeFromNib()
  }

  /// 读取 macOS 系统代理设置（CFNetworkCopySystemProxySettings），返回 "host:port" 或 nil。
  private static func readSystemHttpProxy() -> String? {
    guard let unmanaged = CFNetworkCopySystemProxySettings(),
          let dict = unmanaged.takeRetainedValue() as? [String: Any] else {
      return nil
    }
    if let enabled = dict[kCFNetworkProxiesHTTPSEnable as String] as? Int,
       enabled == 1,
       let host = dict[kCFNetworkProxiesHTTPSProxy as String] as? String,
       let port = dict[kCFNetworkProxiesHTTPSPort as String] as? Int,
       !host.isEmpty, port > 0 {
      return "\(host):\(port)"
    }
    if let enabled = dict[kCFNetworkProxiesHTTPEnable as String] as? Int,
       enabled == 1,
       let host = dict[kCFNetworkProxiesHTTPProxy as String] as? String,
       let port = dict[kCFNetworkProxiesHTTPPort as String] as? Int,
       !host.isEmpty, port > 0 {
      return "\(host):\(port)"
    }
    return nil
  }
}
