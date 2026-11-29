import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // CarPlay: the phone app sends the car screen its position, route and turns
    if let messenger = engineBridge.pluginRegistry.registrar(forPlugin: "CarPlayBridge")?.messenger() {
      CarPlayBridge.shared.attachPhone(messenger)
    }
  }
}
