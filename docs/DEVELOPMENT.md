# ShadowSpeak Entwicklung und Builds

## Voraussetzungen

- Rust stable / Cargo
- Flutter und Dart gemaess `app/pubspec.yaml`
- Android SDK und Android NDK fuer Android
- Xcode und CocoaPods fuer iOS

Die Versionen werden nicht zentral durch eine CI-Matrix festgelegt. Bei
abweichenden Toolchain-Versionen koennen native Builds Unterschiede zeigen.

## Rust-Tests

```sh
cargo test --workspace
cargo build -p shadowspeak-core -p shadowspeak-relay
```

## Flutter-Checks

```sh
cd app
flutter pub get
flutter analyze
flutter test
```

## Native Rust-Bibliothek

Flutter benoetigt eine fuer die Plattform gebaute `shadowspeak-core`-
Bibliothek. Ein erfolgreiches `cargo build` fuer den Host erzeugt keine
Android- oder iOS-Bibliothek. Achte darauf, keine Build-Artefakte aus
`target/` als portable Release-Binaries zu behandeln.

### iOS und iOS-Simulator

Die aktuellen Xcode-Konfigurationen referenzieren statische Rust-Bibliotheken
fuer iOS-Geraete und arm64-Simulatoren. Der Simulator-Build ist auf arm64
beschraenkt; Intel-Simulatoren werden damit nicht abgedeckt.

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
cargo build -p shadowspeak-core --target aarch64-apple-ios
cargo build -p shadowspeak-core --target aarch64-apple-ios-sim
cd app
flutter pub get
flutter build ios --simulator --debug
```

Fuer ein physisches Geraet sind Signierung und die passende Xcode-
Bereitstellung zusaetzlich erforderlich.

### Android

Android benoetigt eine Rust-`cdylib` fuer `aarch64-linux-android` und den
passenden Android-NDK-Linker. Beispiel fuer einen arm64-Emulator bzw. ein
arm64-Geraet auf macOS mit installiertem NDK:

```sh
rustup target add aarch64-linux-android
export ANDROID_NDK_HOME="$ANDROID_SDK_ROOT/ndk/<ndk-version>"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-arm64/bin/aarch64-linux-android24-clang"
cargo build -p shadowspeak-core --target aarch64-linux-android
mkdir -p app/android/app/src/main/jniLibs/arm64-v8a
cp target/aarch64-linux-android/debug/libshadowspeak_core.so app/android/app/src/main/jniLibs/arm64-v8a/
cd app
flutter build apk --debug
```

Auf Intel-macOS ist im NDK-Pfad `darwin-x86_64` statt `darwin-arm64` zu
verwenden. Weitere Android-ABIs benoetigen jeweils einen Rust-Target-Build,
NDK-Linker und passenden `jniLibs/<abi>`-Ordner. Im Repository ist kein
vollstaendiger Cross-Compile-/Packaging-Automatismus dokumentiert.

## Lokaler Demo-Start

```sh
./scripts/run_demo.sh
```

Das Skript baut Core und Relay, startet den Relay auf `127.0.0.1:8080` und
startet danach den Flutter-macOS-Client. Der Relay wird beim Beenden des
Skripts beendet. Das ist eine lokale Entwicklungsdemo, kein Deployment.

## Netzwerk und Relay

Standardmaessig bindet der Relay an `127.0.0.1:8080`. `SHADOWSPEAK_RELAY_BIND`
kann die Bind-Adresse ueberschreiben; eine oeffentliche Bind-Adresse macht
den Dienst nicht sicher. Es gibt im Relay selbst kein TLS. Fuer nicht-lokale
Tests ist ein korrekt konfigurierter TLS-Endpunkt erforderlich.

Debug-Builds verwenden im Android-Emulator `http://10.0.2.2:8080` und sonst
`http://127.0.0.1:8080`. Release-Builds muessen eine HTTPS-Adresse explizit
ueber `--dart-define=SHADOWSPEAK_RELAY_URL=https://relay.example.org`
erhalten. Eine Self-Host-Vorlage mit Caddy und privatem Relay-Backend liegt
unter [`deploy/relay`](../deploy/relay/README.md). Sie ist nicht live
bereitgestellt oder unabhaengig geprueft.

## Release-Hinweise

Die derzeitigen Bundle-/Application-IDs unterscheiden sich je Plattform:
Android verwendet `com.example.app`, iOS `com.example.shadowspeakApp`
und macOS `com.example.app`. Diese Werte sind noch keine konsistente,
finale Produktidentitaet. Produktionssignierung, Distributionskonfiguration
und unabhaengige Release-Pruefung sind nicht abgeschlossen. Vor einer
Verteilung muessen die IDs bewusst festgelegt und die Signierung,
Schluesselverwaltung, TLS-Konfiguration, Protokollintegration und ein
unabhaengiges Sicherheitsreview abgeschlossen werden.
