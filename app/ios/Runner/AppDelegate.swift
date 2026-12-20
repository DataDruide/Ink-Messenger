import Flutter
import UIKit
import Security

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var privacyCover: UIView?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    _keepShadowSpeakSymbols()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func configurePrivacyChannel(for controller: FlutterViewController) {
    let privacyChannel = FlutterMethodChannel(
      name: "shadowspeak/privacy",
      binaryMessenger: controller.binaryMessenger
    )
    privacyChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "setSecureMode":
        let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
        self?.setPrivacyCover(enabled)
        result(true)
      case "clearClipboard":
        UIPasteboard.general.items = []
        result(true)
      case "excludeFromBackup":
        guard let arguments = call.arguments as? [String: Any],
              let path = arguments["path"] as? String else {
          result(false)
          return
        }
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
          try url.setResourceValues(values)
          result(true)
        } catch {
          result(false)
        }
      case "storeIdentitySeed":
        guard let arguments = call.arguments as? [String: Any],
              let seed = arguments["seed"] as? String,
              let data = seed.data(using: .utf8),
              let decoded = Data(base64Encoded: seed),
              decoded.count == 32 else {
          result(FlutterError(code: "invalid_seed", message: "Identity seed must be 32 bytes encoded as Base64.", details: nil))
          return
        }

        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrAccount as String: "shadowspeak_identity_seed",
        ]

        let attributes: [String: Any] = [
          kSecValueData as String: data,
          kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]

        let addStatus = SecItemAdd(
          query.merging(attributes) { _, new in new } as CFDictionary,
          nil
        )

        if addStatus == errSecSuccess {
          result(true)
        } else if addStatus == errSecDuplicateItem {
          let updateStatus = SecItemUpdate(
            query as CFDictionary,
            attributes as CFDictionary
          )
          if updateStatus == errSecSuccess {
            result(true)
          } else {
            result(FlutterError(code: "keychain_error", message: "Could not update identity seed.", details: updateStatus))
          }
        } else {
          result(FlutterError(code: "keychain_error", message: "Could not store identity seed.", details: addStatus))
        }
      case "loadIdentitySeed":
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrAccount as String: "shadowspeak_identity_seed",
          kSecReturnData as String: true,
          kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)

        if status == errSecItemNotFound {
          result(nil)
        } else if status == errSecSuccess,
                  let data = item as? Data,
                  let seed = String(data: data, encoding: .utf8),
                  let decoded = Data(base64Encoded: seed),
                  decoded.count == 32 {
          result(seed)
        } else {
          result(FlutterError(code: "keychain_error", message: "Could not read a valid identity seed.", details: status))
        }
      case "storeScreenSaverVerifier":
        guard let arguments = call.arguments as? [String: Any],
              let verifier = arguments["verifier"] as? String,
              !verifier.isEmpty,
              let data = verifier.data(using: .utf8) else {
          result(FlutterError(code: "invalid_verifier", message: nil, details: nil))
          return
        }
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrAccount as String: "shadowspeak_screensaver_verifier",
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        attributes[kSecValueData as String] = data
        result(SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess)
      case "loadScreenSaverVerifier":
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrAccount as String: "shadowspeak_screensaver_verifier",
          kSecReturnData as String: true,
          kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess,
           let data = item as? Data,
           let verifier = String(data: data, encoding: .utf8) {
          result(verifier)
        } else if status == errSecItemNotFound {
          result(nil)
        } else {
          result(FlutterError(code: "keychain_error", message: "Could not read screen saver verifier", details: status))
        }
      case "deleteScreenSaverVerifier":
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrAccount as String: "shadowspeak_screensaver_verifier",
        ]
        let status = SecItemDelete(query as CFDictionary)
        result(status == errSecSuccess || status == errSecItemNotFound)
      case "deleteIdentitySeed":
        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrAccount as String: "shadowspeak_identity_seed",
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecSuccess || status == errSecItemNotFound {
          result(true)
        } else {
          result(FlutterError(code: "keychain_error", message: "Could not delete identity seed.", details: status))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    setPrivacyCover(true)
    super.applicationDidEnterBackground(application)
  }

  override func applicationWillEnterForeground(_ application: UIApplication) {
    setPrivacyCover(false)
    super.applicationWillEnterForeground(application)
  }

  private func setPrivacyCover(_ enabled: Bool) {
    guard let window = window else { return }
    if enabled {
      if privacyCover == nil {
        let cover = UIView(frame: window.bounds)
        cover.backgroundColor = UIColor(red: 3/255, green: 7/255, blue: 4/255, alpha: 1)
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(cover)
        privacyCover = cover
      }
      privacyCover?.isHidden = false
      privacyCover?.frame = window.bounds
    } else {
      privacyCover?.isHidden = true
    }
  }

  private func _keepShadowSpeakSymbols() {
    let f1: @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32 = shadowspeak_vault_init
    let f2: @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32 = shadowspeak_vault_unlock
    let f3: @convention(c) (UnsafePointer<CChar>?) -> Int32 = shadowspeak_vault_exists
    let f4: @convention(c) (UnsafePointer<CChar>?, UInt64, UInt64) -> Int32 = shadowspeak_vault_enforce_inactivity
    let f5: @convention(c) (UnsafePointer<CChar>?, UnsafeMutablePointer<UInt8>?, UInt32, UnsafeMutablePointer<UInt32>?) -> Int32 = shadowspeak_screensaver_password_hash
    let f6: @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32 = shadowspeak_screensaver_password_verify
    if ProcessInfo.processInfo.environment["SHADOWSPEAK_FORCE_SYMBOL_CHECK"] == "NEVER_TRUE_RUNTIME_GUARD" {
      _ = f1(nil, nil, nil)
      _ = f2(nil, nil)
      _ = f3(nil)
      _ = f4(nil, 0, 0)
      _ = f5(nil, nil, 0, nil)
      _ = f6(nil, nil)
    }
  }
}
