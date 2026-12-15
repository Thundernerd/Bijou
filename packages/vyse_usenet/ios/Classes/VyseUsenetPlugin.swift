#if os(iOS) || os(tvOS)
import Flutter
import Foundation

/// Nothing to call: this plugin exists so its pod links the engine library
/// (VyseUsenet-ios.xcframework) into the iPhone app. The torrent plugin's pod depends on it and
/// calls the torrent engine's entry points (VyseUsenetEngine.h).
public class VyseUsenetPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}

  /// Never called. Each pod is its own framework, and the linker only takes code from the
  /// engine library into this one when something here calls it; the torrent plugin's framework
  /// then finds the engine through this one. (The Usenet calls used to do this: without them the
  /// iPhone build failed with "Undefined symbol: _TorrServerStart".)
  @inline(never)
  public static func linkEngine() {
    TorrServerFree(TorrServerStart(0, nil, nil))
    TorrServerFree(TorrServerStop())
    _ = TorrServerIsRunning()
  }
}
#endif
