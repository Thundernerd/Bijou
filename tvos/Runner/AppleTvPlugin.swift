import Flutter
import UIKit

final class AppleTvPlugin: NSObject, FlutterPlugin {
  /// Each scheme must be listed in Info.plist's LSApplicationQueriesSchemes to be probed.
  private static let players: [(name: String, probe: String, open: (String) -> String)] = [
    ("VLC", "vlc-x-callback://", { "vlc-x-callback://x-callback-url/stream?url=\(encode($0))" }),
    ("Infuse", "infuse://", { "infuse://x-callback-url/play?url=\(encode($0))" }),
  ]

  private static func encode(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "vyse/apple_tv", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(AppleTvPlugin(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "keepAwake":
      let on = (call.arguments as? [String: Any])?["on"] as? Bool ?? false
      DispatchQueue.main.async {
        UIApplication.shared.isIdleTimerDisabled = on
        result(nil)
      }
    case "externalPlayers":
      DispatchQueue.main.async {
        result(AppleTvPlugin.players.filter { p in
          URL(string: p.probe).map { UIApplication.shared.canOpenURL($0) } ?? false
        }.map { $0.name })
      }
    case "openExternal":
      let args = call.arguments as? [String: Any]
      guard let name = args?["player"] as? String, let url = args?["url"] as? String,
        let player = AppleTvPlugin.players.first(where: { $0.name == name }),
        let link = URL(string: player.open(url))
      else {
        result(false)
        return
      }
      DispatchQueue.main.async { UIApplication.shared.open(link, options: [:]) { ok in result(ok) } }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
