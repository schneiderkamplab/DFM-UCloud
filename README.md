# UCloud

Independent Flutter client for cloud.sdu.dk. Start with the [wiki](wiki/index.md) and [verification status](wiki/state.md).

Use Flutter 3.47.5, Xcode and CocoaPods on Mac. Run `flutter pub get`, `flutter test`, then `flutter run -d macos`. Choose **Explore offline demo** for simulated workspaces and telemetry. Production submissions consume real allocations. Closing the client does not stop jobs.

## Platform previews

The manual **UCloud preview builds** workflow runs analysis, Flutter tests and an isolated MCP check before packaging five targets. It requires no UCloud account or signing secrets. In GitHub Actions, choose **UCloud preview builds** and **Run workflow**. The build artifacts expire after seven days.

All five runners include [institutional sign-in](wiki/sign-in.md). Live WAYF sign-in and optional saved sessions have only been verified on macOS. System-browser authorization requires SDU registration and is disabled by default. The Linux and Windows packages, debug Android APK and unsigned iOS bundle are for development. An unsigned iOS bundle requires signing before installation on a device.

See the [dashboard guide](wiki/dashboard.md) and [local MCP setup](wiki/agents.md). Keep MCP keys, login credentials and job output out of source control and Actions logs.
