import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)

    guard let controller = window?.rootViewController as? FlutterViewController else {
      assertionFailure("Expected a FlutterViewController from the Main storyboard")
      return
    }

    guard let appDelegate = UIApplication.shared.delegate as? AppDelegate else {
      assertionFailure("Expected the app delegate to be AppDelegate")
      return
    }

    appDelegate.configurePrivacyChannel(for: controller)
  }
}
