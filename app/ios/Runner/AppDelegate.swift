import Flutter
import UIKit
import Security

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var privacyChannel: FlutterMethodChannel?
  private var secureModeEnabled = true
  private var privacyCoverView: UIView?

  private let screenshotProtectionKey = "screenshot_protection_enabled"
  private let screensaverTimeoutKey = "screensaver_timeout_seconds"
  private let privacyCoverTag = 0x53484457 // "SHDW"

  private let keychainService = "com.shadowspeak.secure"
  private let identitySeedAccount = "shadowspeak_identity_seed"
  private let screenSaverAccount = "shadowspeak_screensaver_verifier"
  private let backendTokensAccount = "shadowspeak_backend_tokens"
  private let backendRefreshPendingAccount = "shadowspeak_backend_refresh_pending"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    secureModeEnabled = UserDefaults.standard.object(
      forKey: screenshotProtectionKey
    ) as? Bool ?? true

    return super.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )
  }

  func didInitializeImplicitFlutterEngine(
    _ engineBridge: FlutterImplicitEngineBridge
  ) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "shadowspeak/privacy",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(
          code: "unavailable",
          message: "AppDelegate ist nicht verfügbar.",
          details: nil
        ))
        return
      }

      self.handlePrivacyCall(call, result: result)
    }

    privacyChannel = channel
  }

  override func applicationWillResignActive(_ application: UIApplication) {
    applyPrivacyCoverIfNeeded()
    super.applicationWillResignActive(application)
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)

    // Das Cover bleibt bestehen, bis Flutter setSecureMode aufruft
    // und den aktuell wirksamen Schutz bestätigt.
    excludeVaultFromBackupIfPresent()
  }

  private func handlePrivacyCall(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    switch call.method {
    case "loadScreensaverTimeout":
      let seconds = UserDefaults.standard.object(
        forKey: screensaverTimeoutKey
      ) as? Int ?? 120
      result(seconds)

    case "storeScreensaverTimeout":
      guard let args = call.arguments as? [String: Any],
            let seconds = args["seconds"] as? Int,
            [0, 30, 60, 300, 900].contains(seconds) else {
        result(FlutterError(
          code: "bad_args",
          message: "seconds fehlt oder ist ungültig.",
          details: nil
        ))
        return
      }

      UserDefaults.standard.set(seconds, forKey: screensaverTimeoutKey)
      result(
        UserDefaults.standard.integer(forKey: screensaverTimeoutKey) == seconds
      )

    case "loadScreenshotProtection":
      let enabled = UserDefaults.standard.object(
        forKey: screenshotProtectionKey
      ) as? Bool ?? true
      result(enabled)

    case "storeScreenshotProtection":
      guard let args = call.arguments as? [String: Any],
            let enabled = args["enabled"] as? Bool else {
        result(FlutterError(
          code: "bad_args",
          message: "enabled fehlt oder ist ungültig.",
          details: nil
        ))
        return
      }

      UserDefaults.standard.set(enabled, forKey: screenshotProtectionKey)
      result(UserDefaults.standard.bool(forKey: screenshotProtectionKey) == enabled)

    case "setSecureMode":
      guard let args = call.arguments as? [String: Any],
            let enabled = args["enabled"] as? Bool else {
        result(FlutterError(
          code: "bad_args",
          message: "enabled fehlt oder ist ungültig.",
          details: nil
        ))
        return
      }

      secureModeEnabled = enabled

      if enabled {
        if UIApplication.shared.applicationState != .active {
          applyPrivacyCoverIfNeeded()
        } else {
          // Flutter bestätigt den wirksamen Schutz nach der Rückkehr.
          // Erst jetzt darf das Übergangs-Cover verschwinden.
          removePrivacyCover()
        }
      } else {
        removePrivacyCover()
      }

      result(true)

    case "clearClipboard":
      UIPasteboard.general.items = []
      result(true)

    case "excludeFromBackup":
      guard let args = call.arguments as? [String: Any],
            let path = args["path"] as? String,
            !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        result(FlutterError(
          code: "bad_args",
          message: "path fehlt oder ist ungültig.",
          details: nil
        ))
        return
      }

      do {
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        result(true)
      } catch {
        result(FlutterError(
          code: "backup_exclude_failed",
          message: error.localizedDescription,
          details: nil
        ))
      }

    case "storeIdentitySeed":
      guard let args = call.arguments as? [String: Any],
            let seed = args["seed"] as? String,
            let decoded = Data(base64Encoded: seed),
            decoded.count == 32 else {
        result(FlutterError(
          code: "invalid_seed",
          message: "Identity seed muss Base64-kodiert und exakt 32 Bytes lang sein.",
          details: nil
        ))
        return
      }

      do {
        try saveKeychainValue(seed, account: identitySeedAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "loadIdentitySeed":
      do {
        guard let seed = try loadKeychainValue(account: identitySeedAccount) else {
          result(nil)
          return
        }

        guard let decoded = Data(base64Encoded: seed),
              decoded.count == 32 else {
          result(FlutterError(
            code: "invalid_seed",
            message: "Gespeicherter Identity seed ist ungültig.",
            details: nil
          ))
          return
        }

        result(seed)
      } catch {
        result(keychainError(error))
      }

    case "deleteIdentitySeed":
      do {
        try deleteKeychainValue(account: identitySeedAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "storeBackendTokens":
      guard let args = call.arguments as? [String: Any],
            let tokens = args["tokens"] as? String,
            !tokens.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        result(FlutterError(
          code: "invalid_tokens",
          message: "Backend tokens fehlen.",
          details: nil
        ))
        return
      }

      do {
        try saveKeychainValue(tokens, account: backendTokensAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "loadBackendTokens":
      do {
        result(try loadKeychainValue(account: backendTokensAccount))
      } catch {
        result(keychainError(error))
      }

    case "deleteBackendTokens":
      do {
        try deleteKeychainValue(account: backendTokensAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "markBackendRefreshPending":
      do {
        try saveKeychainValue(
          "pending-v1",
          account: backendRefreshPendingAccount
        )
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "hasPendingBackendRefresh":
      do {
        result(
          try loadKeychainValue(account: backendRefreshPendingAccount)
            == "pending-v1"
        )
      } catch {
        result(keychainError(error))
      }

    case "clearBackendRefreshPending":
      do {
        try deleteKeychainValue(account: backendRefreshPendingAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "deleteBackendSecureStorage":
      var firstError: Error?

      do {
        try deleteKeychainValue(account: backendTokensAccount)
      } catch {
        firstError = error
      }

      do {
        try deleteKeychainValue(account: backendRefreshPendingAccount)
      } catch {
        if firstError == nil {
          firstError = error
        }
      }

      if let error = firstError {
        result(keychainError(error))
      } else {
        result(true)
      }

    case "storeScreenSaverVerifier":
      guard let args = call.arguments as? [String: Any],
            let verifier = args["verifier"] as? String,
            !verifier.isEmpty else {
        result(FlutterError(
          code: "invalid_verifier",
          message: "Screen saver verifier fehlt.",
          details: nil
        ))
        return
      }

      do {
        try saveKeychainValue(verifier, account: screenSaverAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    case "loadScreenSaverVerifier":
      do {
        result(try loadKeychainValue(account: screenSaverAccount))
      } catch {
        result(keychainError(error))
      }

    case "deleteScreenSaverVerifier":
      do {
        try deleteKeychainValue(account: screenSaverAccount)
        result(true)
      } catch {
        result(keychainError(error))
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func keychainQuery(account: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: account
    ]
  }

  private func saveKeychainValue(
    _ value: String,
    account: String
  ) throws {
    guard let data = value.data(using: .utf8) else {
      throw NSError(
        domain: "ShadowSpeak.Keychain",
        code: -1,
        userInfo: [NSLocalizedDescriptionKey: "Wert konnte nicht kodiert werden."]
      )
    }

    let query = keychainQuery(account: account)
    let attributes: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    ]

    let updateStatus = SecItemUpdate(
      query as CFDictionary,
      attributes as CFDictionary
    )

    if updateStatus == errSecSuccess {
      return
    }

    guard updateStatus == errSecItemNotFound else {
      throw keychainNSError(updateStatus)
    }

    var addQuery = query
    addQuery.merge(attributes) { _, new in new }

    let addStatus = SecItemAdd(addQuery as CFDictionary, nil)

    guard addStatus == errSecSuccess else {
      throw keychainNSError(addStatus)
    }
  }

  private func loadKeychainValue(account: String) throws -> String? {
    var query = keychainQuery(account: account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)

    if status == errSecItemNotFound {
      return nil
    }

    guard status == errSecSuccess else {
      throw keychainNSError(status)
    }

    guard let data = item as? Data,
          let value = String(data: data, encoding: .utf8) else {
      throw NSError(
        domain: "ShadowSpeak.Keychain",
        code: -2,
        userInfo: [NSLocalizedDescriptionKey: "Keychain-Eintrag ist ungültig."]
      )
    }

    return value
  }

  private func deleteKeychainValue(account: String) throws {
    let status = SecItemDelete(keychainQuery(account: account) as CFDictionary)

    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw keychainNSError(status)
    }
  }

  private func keychainNSError(_ status: OSStatus) -> NSError {
    let message = SecCopyErrorMessageString(status, nil) as String?
      ?? "Unbekannter Keychain-Fehler (\(status))."

    return NSError(
      domain: "ShadowSpeak.Keychain",
      code: Int(status),
      userInfo: [NSLocalizedDescriptionKey: message]
    )
  }

  private func keychainError(_ error: Error) -> FlutterError {
    return FlutterError(
      code: "keychain_error",
      message: error.localizedDescription,
      details: nil
    )
  }

  // SHADOWSPEAK_VAULT_BACKUP_EXCLUSION_START
  private func excludeVaultFromBackupIfPresent() {
    guard let appSupport = FileManager.default.urls(
      for: .applicationSupportDirectory,
      in: .userDomainMask
    ).first else { return }

    var vaultDir = appSupport.appendingPathComponent("shadowspeak_vault", isDirectory: true)
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: vaultDir.path, isDirectory: &isDir), isDir.boolValue else {
      return
    }

    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? vaultDir.setResourceValues(values)
  }
  // SHADOWSPEAK_VAULT_BACKUP_EXCLUSION_END

  private func activeKeyWindow() -> UIWindow? {
    if #available(iOS 13.0, *) {
      let scenes = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }

      for scene in scenes where
        scene.activationState == .foregroundActive ||
        scene.activationState == .foregroundInactive {
        if let keyWindow = scene.windows.first(where: { $0.isKeyWindow }) {
          return keyWindow
        }
      }
    }

    return window
  }

  private func applyPrivacyCoverIfNeeded() {
    guard secureModeEnabled,
          let appWindow = activeKeyWindow(),
          privacyCoverView == nil,
          appWindow.viewWithTag(privacyCoverTag) == nil else {
      return
    }

    let cover = UIView(frame: appWindow.bounds)
    cover.tag = privacyCoverTag
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    cover.backgroundColor = UIColor(
      red: 0.05,
      green: 0.05,
      blue: 0.07,
      alpha: 1.0
    )

    let label = UILabel()
    label.text = "INK"
    label.textColor = UIColor(
      red: 1.0,
      green: 0.58,
      blue: 0.0,
      alpha: 0.9
    )
    label.font = UIFont.monospacedSystemFont(ofSize: 20, weight: .bold)
    label.translatesAutoresizingMaskIntoConstraints = false
    cover.addSubview(label)

    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
    ])

    appWindow.addSubview(cover)
    appWindow.bringSubviewToFront(cover)
    privacyCoverView = cover
  }

  private func removePrivacyCover() {
    privacyCoverView?.removeFromSuperview()
    privacyCoverView = nil
  }

}
