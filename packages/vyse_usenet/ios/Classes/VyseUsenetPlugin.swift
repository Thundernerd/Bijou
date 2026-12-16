#if os(iOS) || os(tvOS)
import Flutter
import Foundation

/// Exists only so its pod links the engine library into the iPhone app for the torrent plugin.
public class VyseUsenetPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}

  /// Never called: referencing the symbols makes the linker pull the engine into this framework
  /// (without it: "Undefined symbol: _TorrServerStart").
  @inline(never)
  public static func linkEngine() {
    TorrServerFree(TorrServerStart(0, nil, nil))
    TorrServerFree(TorrServerStop())
    _ = TorrServerIsRunning()
  }
}
#endif
