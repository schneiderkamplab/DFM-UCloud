# UCloud

Independent Flutter client for cloud.sdu.dk. Start with the [wiki](wiki/index.md) and [verification status](wiki/state.md).

Use Flutter 3.47.5, Xcode and CocoaPods on Mac. Run `bash tool/prepare_ssh.sh` to prepare the pinned SwiftNIO SSH dependency on Apple platforms, then `flutter pub get`, `flutter test`, then `flutter run -d macos`. Choose **Explore offline demo** for simulated workspaces and telemetry. Production submissions consume real allocations. Closing the client does not stop jobs.

## Local 3.1.0 review

Start with the [review questions](REVIEW-3.1.md#where-to-start-the-review) and [working tree checklist](TODO.md#implementation-310) for implemented workflows and remaining gaps. See the [AI comparison](AI-COMPARISON.md) for the differences between Workspace chat and Assistant. Publication is on hold for review.

Use **Quick find** in the sidebar or press **Ctrl/Cmd-K**. Use ↑ and ↓ to choose a match and Enter to open it. Under **Drives**, open a file’s action menu to preview or edit it. Use **Copy to folder** within a provider or **Transfer to provider** to copy a folder between providers. Under **Jobs**, open the launch editor to import job parameters. Under **Resources → AI**, use **Workspace chat** for provider conversations. The personal **Assistant** can receive a reviewed draft without sending it automatically.

For synthetic checks of folder transfers, model comparison, recovery after a disconnected message, resource price changes and file permissions, run `flutter test --no-pub -d macos integration_test/review_310_test.dart`. The test uses an in-memory workspace. No account is needed.

## Token sign-in

After browser sign-in, choose **Access → Connect devices → Send → Workspace access** and review the workspaces and expiry. Confirming creates one revocable API token per selected workspace and lets you [show a single QR](wiki/sign-in.md#connect-another-device). Keep it private. Anyone who captures it can use the tokens.

Choose **Scan a transfer code** on supported devices, **Connect with API tokens** for manual entry, or **API tokens** in the sidebar. Scans verify automatically. The sign-in screen offers direct access to verified saved workspaces. Add one [UCloud platform token](wiki/sign-in.md#existing-ucloud-platform-tokens) per workspace and verify the displayed account before continuing. Workspace token saving starts enabled on all five platforms. Uncheck **Save in Keychain** or **Save securely on this device** for temporary access. Continue remembers that choice on this device. Sign-out clears local tokens and keeps the preference. Revoke them separately in UCloud.

See the [distribution checklist](wiki/release.md) for signing requirements, native dependencies and test isolation.

## Release builds

The manual **UCloud release builds** workflow runs analysis, Flutter tests and an isolated MCP check before packaging five targets. It requires no UCloud account or signing secrets. In GitHub Actions, choose **UCloud release builds** and **Run workflow**. The build artifacts expire after seven days. Check the test steps as well as the artifacts. All five platforms run offline clone, storage and navigation fixtures. Apple builds use the reviewed icon catalogs. Other platforms use icons rendered from the SVG in the workflow.

To repeat on a clean test device, run `flutter test -d DEVICE_ID integration_test/platform_test.dart` with an ID from `flutter devices`. Use a fresh profile without saved credentials. For an Android arm64 preview use `UCLOUD_ANDROID_PREVIEW=1 flutter build apk --release --target-platform android-arm64`. Keep the dependency resolution step enabled when switching between test and release builds so Flutter regenerates the correct plugin registry. Android previews use a development signing key.

All five runners include [institutional sign-in](wiki/sign-in.md). Live WAYF sign-in and optional saved sessions have only been verified on macOS. System-browser authorization requires SDU registration and is disabled by default. The Linux and Windows packages, unsigned Android App Bundle and unsigned iOS bundle are for development. An unsigned iOS bundle requires signing before installation on a device.

Job details offer confirmed stops and queued cancellations. Enable **System alerts** for live events matching UCloud email preferences. MCP stop requests require a separate opt-in and local confirmation.

See the [dashboard guide](wiki/dashboard.md) and [local MCP setup](wiki/agents.md). Keep MCP keys, login credentials and job output out of source control and Actions logs.
