import Flutter
import UIKit

// The engine lives in vyse_usenet's Go library (one Go runtime per app). On iOS its pod module
// declares the entry points; on tvOS the app's bridging header does.
#if canImport(vyse_usenet)
  import vyse_usenet
#endif

public class TorrserverFlutterPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "torrserver_flutter", binaryMessenger: registrar.messenger())
    let instance = TorrserverFlutterPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  /// Frees [error] through the engine, which allocated it.
  private static func message(_ error: UnsafeMutablePointer<CChar>?) -> String? {
    guard let error else { return nil }
    defer { TorrServerFree(error) }
    return String(cString: error)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startServer":
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "INVALID_ARGS", message: "Arguments must be a dictionary", details: nil))
        return
      }
      let port = args["port"] as? Int ?? 8090
      let dataDir = args["dataDir"] as? String ?? ""
      // Without an address TorrServer binds every interface, exposing its unauthenticated API.
      let ip = args["ip"] as? String ?? "127.0.0.1"

      DispatchQueue.global(qos: .userInitiated).async {
        let error = dataDir.withCString { dir in
          ip.withCString { ip in
            TorrserverFlutterPlugin.message(
              TorrServerStart(Int32(port), UnsafeMutablePointer(mutating: dir), UnsafeMutablePointer(mutating: ip)))
          }
        }
        DispatchQueue.main.async {
          if let error, !error.isEmpty {
            result(FlutterError(code: "START_FAILED", message: error, details: nil))
          } else {
            result(nil)
          }
        }
      }
    case "stopServer":
      DispatchQueue.global(qos: .userInitiated).async {
        let error = TorrserverFlutterPlugin.message(TorrServerStop())
        DispatchQueue.main.async {
          if let error, !error.isEmpty {
            result(FlutterError(code: "STOP_FAILED", message: error, details: nil))
          } else {
            result(nil)
          }
        }
      }
    case "hasEngine":
      result(true)
    case "isRunning":
      result(TorrServerIsRunning() != 0)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
