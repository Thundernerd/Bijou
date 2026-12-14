#if os(iOS) || os(tvOS)
import Flutter
import Foundation

/// Nothing to call: this plugin exists so its pod links the engine library
/// (VyseUsenet-ios.xcframework) into the iPhone app. The torrent plugin's pod depends on it and
/// calls the torrent engine's entry points (VyseUsenetEngine.h).
public class VyseUsenetPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}
}
#endif
