---
type: Operations
title: Release checklist
description: Test isolation, native builds, installer checks and signing requirements for UCloud.
---
# Release checklist

Check [current evidence](state.md) and [open acceptance checks](todo.md) against the exact release revision. Keep production credentials and private signing files out of source, logs and artifacts. Confirm the publisher and bundle identifiers before signing. Generate icons from the original SVG with `bash tool/icons.sh` using librsvg and ImageMagick.

The repository is public. Run **UCloud release builds** on GitHub Actions for release-mode artifacts retained for seven days. Apple builds use the reviewed catalogs in Git. For macOS, release builds check the source PNG hashes and the local audit compares decoded 16px, 32px, 128px and 256px ICNS renditions with the approved artwork. Review intentional artwork changes before updating the hash. Other platforms download generated icons from a separate job in the same run. Android produces an unsigned AAB and iOS produces an unsigned device app. Windows includes an installer and a portable archive. Linux includes a Debian package and a tarball. The macOS ZIP contains the release app. These artifacts still require the distribution checks below.

## Verification

Run formatting, Flutter analysis, host tests, browser and MCP loopback tests and the five native workflow jobs. On an empty disposable runner only, use `flutter test -d DEVICE --dart-define=UCLOUD_DISPOSABLE_DEVICE=true integration_test/platform_test.dart`. For iOS, run `python3 -I tool/ios_fixture.py` to create and remove a temporary simulator. This retries only simulator boot failures. The storage fixture checks for empty slots before writing synthetic values, then replaces and removes them. Keep this option off on personal devices.

Browser session storage is opt-in. Workspace API tokens default to secure saving. Only the device’s boolean saving preference goes into shared preferences. The two credential stores use separate keys. Existing macOS and iOS token entries and macOS session entries use native Keychain bridges. Other entries use [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage) with device-only unlocked iOS access, Android Keystore-backed storage, Linux Secret Service or Windows protected storage. Test unavailable storage, cancellation, relaunch, expiry, renewal, account switching and removal after sign-out. Verify a fresh login and a read-only dashboard on each supported OS. Never use a real workload to validate submission without separate authorization.

## iOS test plugin isolation

The iOS Podfile limits the Flutter integration test plugin to Debug. The Runner build phase uses [a configuration-specific registrant](../tool/ios_registrant.py) in Xcode's derived files. Debug retains the generated source. Profile and Release omit the test plugin while preserving the other registrations. Unexpected test registration syntax stops the build. Do not edit the generated source or Flutter SDK.

Run `python3 -B tool/ios_registrant_test.py` and exercise the Debug simulator fixtures before rebuilding the device archive with `lib/main.dart`. The [Apple binary audit](../tool/apple_engine.py) rejects test bundles, the integration test framework, XCTest linkage and residual Runner registration. An ad hoc inspection signature provides local verification only.

## iOS artwork verification

Keep the reviewed iOS PNGs in the asset catalog. Signed release builds use ImageMagick 7 to verify all 15 decoded images before signing. Archive and extracted IPA audits check the iPhone and iPad PNGs and the compiled 1024px marketing rendition in Assets.car against the approved artwork. Run both audits before uploading. If the design or Xcode encoding changes, inspect the generated icons and the compiled asset before updating the expected digests in tool/apple_engine.py.

## Apple networking and SSH

Run `bash tool/prepare_ssh.sh` before SwiftPM or Flutter builds on a clean Apple checkout. It prepares the pinned Apple swift-nio-ssh 0.15.5 sources and applies the RSA signing and algorithm negotiation patches. The generated source stays outside Git.

Package only the llama.cpp native runtime for [downloadable models](chat.md). The optional iOS framework must declare the minimum OS encoded in its Mach-O binary. Flutter generates the app target in the wrapper by default. The release phase reconciles this before signing and the archive audit checks it. Check the Apple system model on supported devices. Private Cloud Compute requires [Apple’s managed entitlement](https://developer.apple.com/documentation/FoundationModels/PrivateCloudComputeLanguageModel). Keep model files out of the bundle.

Use the [engine build and audit guide](../tool/apple_os_tls/README.md) before signing. Both store targets require the pinned custom Flutter engine. GitHub's unsigned previews use the stock engine and are ineligible for store upload. The qualified macOS build targets Apple Silicon.

HTTPS, browser token exchange and job WebSockets use ephemeral URLSession connections. The embedded terminal uses SwiftNIO SSH with the Crypto product backed by CryptoKit. Check the resolved dependencies and every signed Mach-O on each build. Do not select an OS-only answer based on an earlier build. Apple clients accept passwords and [protected and unprotected private keys](dashboard.md#ssh-keys-on-all-devices). For protected OpenSSH files, macOS invokes the system `/usr/bin/ssh-keygen` on an encrypted copy in a private directory. It sends the passphrase by pipe and replaces the copy with a FIFO after OpenSSH reads it and before it requests the unlocked output. Unexpected prompts fail closed. iOS uses encrypted transfer or backup restore. PEM decryption uses Apple APIs. Run `python3 tool/system_ssh_import_test.py` with cryptography and bcrypt installed for synthetic sandbox checks and `python3 tool/apple_engine_test.py` for audit regression tests. The audit checks bcrypt and Blowfish symbols and byte signatures in stripped binaries. Passing these checks alone does not establish an export exemption. RSA uses Apple Security for key import and RSA-SHA2-512 signatures. BigInt 5.7.0 formats existing private key components for PKCS#1 import. To verify the RSA path against the isolated server run `python3 tool/apple_fixture.py macos --rsa` and repeat with a fresh simulator ID and `--disposable`. Repeat both commands with `--ctr-etm` to exercise a server offering only AES-CTR with SHA-2 MACs. The Apple client prefers AES-GCM, then supports AES-128-CTR through CommonCrypto with CryptoKit HMAC-SHA-256 in OpenSSH encrypt-then-MAC mode. Verify the host fingerprint independently before accepting it.

## Distribution

* **Android** — Use an approved upload key. Keep `android/key.properties` local with `storeFile` relative to the Android directory or absolute, `storePassword`, `keyAlias` and `keyPassword`. Unset `UCLOUD_ANDROID_PREVIEW` and run `flutter build appbundle --release`. Without key configuration the output is unsigned. Verify the signer fingerprint against the approved key and test an upgrade through the intended distribution channel. The [Android signing guide](https://developer.android.com/studio/publish/app-signing) covers upload and app signing keys.
* **iOS** — Configure the approved team and provisioning profile in Runner, archive with Xcode, regenerate matching engine symbols, audit the archive and exported IPA and test a signed build on a physical device.
* **macOS** — Build with `flutter build macos --release`. For direct distribution sign with Developer ID and hardened runtime, notarize and staple. Verify the nested signatures and Gatekeeper assessment on a clean Mac.
* **Linux** — Build on Ubuntu 24.04 x64 with GTK 3, WebKitGTK 4.1 and libsecret development packages. Run `flutter build linux --release` then `bash tool/package-linux.sh`. Verify dependencies, desktop entry, installation, upgrade and removal in a clean VM with Secret Service. Sign the package repository or checksum manifest before distribution.
* **Windows** — Build x64 with `flutter build windows --release`. Sign the executable and owned libraries before running Inno Setup 6 on `tool/windows.iss`. Sign and timestamp the resulting installer. Verify Authenticode, Visual C++ runtime and WebView2 availability, then install, upgrade and uninstall in a clean user profile.

Preview packages are only for testing. Record platform, test mode, revision and results without account identifiers or session data.
