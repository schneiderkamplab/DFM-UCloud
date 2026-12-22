# Apple engine builds

UCloud uses the DFM Mimir engine patches with Flutter 3.47.5 at
`6a19cca56475dbfba1478ee68d7bd0c2ef891da1` and Dart
`b530c21f7de367b94fb04787bfed9d8e989d75e8`. Use a separate source
checkout. Keep the Flutter SDK used to build the app unchanged.

Follow Flutter's engine setup with depot_tools, the standard engine .gclient
and gclient sync. Set UCLOUD_APPLE_ENGINE_ROOT to the prepared Flutter
source root (default .tools/flutter-os-tls in this repository). Apply
flutter.patch and apple-linker.patch at that root and dart.patch in
engine/src/flutter/third_party/dart. The patches switch the shader cache
hash to CommonCrypto, support the Xcode linker and remove unconditional
BoringSSL dependencies from builds without Dart secure sockets.

From engine/src on an Apple Silicon Mac with Xcode 27 run

```sh
flags="dart_disable_secure_socket=true apple_system_linker=\"$(xcrun -f ld)\""
python3 flutter/tools/gn --runtime-mode release --mac-cpu arm64 --no-lto --gn-args "$flags"
python3 flutter/tools/gn --ios --runtime-mode release --no-lto --gn-args "$flags"
python3 flutter/tools/gn --ios --simulator --simulator-cpu arm64 --runtime-mode debug --no-lto --gn-args "$flags"
../../third_party/ninja/ninja -C out/host_release_arm64 FlutterMacOS.framework
../../third_party/ninja/ninja -C out/ios_release flutter_framework
../../third_party/ninja/ninja -C out/ios_debug_sim_arm64 flutter_framework
```

Release builds check the patched checkout and dependency graph and install
the engine before signing. CI previews explicitly use the stock engine
on unsigned iOS and ad hoc macOS. Never submit preview artifacts.

Run from the app root with tmux and Python asyncssh available. Use a
fresh simulator for the iOS test. The loopback server generates a temporary
Ed25519 identity and two echo panes. No account is needed.

```sh
swift test --package-path apple
python3 tool/apple_fixture.py macos
UCLOUD_APPLE_OS_TLS=1 python3 tool/apple_fixture.py "$SIMULATOR_ID"
flutter build macos --release
python3 tool/apple_engine.py audit --platform macos --app build/macos/Build/Products/Release/UCloud.app
```

On a fresh, disposable iOS simulator, exercise gestures and verify that the
terminal dialog restores the last mode and custom session across two launches.
Use the same simulator for both passes. This writes synthetic preferences.

```sh
for restore in false true; do
  UCLOUD_APPLE_OS_TLS=1 flutter test --no-uninstall -d "$SIMULATOR_ID" \
    --dart-define=UCLOUD_DISPOSABLE_DEVICE=true \
    --dart-define=CHECK_RELAUNCH="$restore" \
    integration_test/terminal_preferences_test.dart || exit 1
done
```

For signed iOS builds install ImageMagick 7. The release phase checks the
reviewed pixels of every source icon. The archive and IPA audits also verify
the compiled marketing rendition and the exported iPhone and iPad images.
Keep /usr/bin before Homebrew in PATH when running xcodebuild -exportArchive
so Apple's rsync uses its matching helper for extended attributes.

After archiving and before exporting for internal testing run

```sh
python3 tool/apple_engine.py symbols --platform ios --archive "$ARCHIVE"
```

This checks the signed app and replaces the stock engine dSYM with a UUID-matched
one. Export the IPA, extract in a new directory with ditto -x -k and run
`python3 tool/apple_engine.py audit --platform ios --app "$EXTRACTED/Payload/Runner.app"`.
Check linked libraries, package resolution and build logs for changes in
encryption dependencies. A marker scan alone cannot establish compliance.
