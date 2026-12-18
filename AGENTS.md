# UCloud Flutter client

Start with [the wiki](wiki/index.md). Read [current state](wiki/state.md) and [prioritized TODOs](wiki/todo.md) before changing code. Keep those pages synchronized with actual test evidence. Record significant changes in [the log](wiki/log.md).

Build a native client for cloud.sdu.dk on macOS, iOS, Linux, Windows and Android. Prove each workflow on macOS first. Follow [the plan](wiki/plan.md) from institutional sign-in to workspace selection, dashboards, project administration, launch, live monitoring and web sessions. See [integration notes](wiki/contracts.md) before changing API calls.

- Keep Flutter screens in lib and macOS login in macos/Runner/MainFlutterWindow.swift. Keep demo data isolated from production. The sibling UCloud and Mimir trees are read-only references.
- Never record passwords, verification codes, tokens, private job output or session links. Let the user handle identity provider interactions. Confirm writes in the active workspace. Use fixtures for destructive and billable tests unless explicitly authorized.
- Run dart format lib test, flutter analyze, flutter test and flutter build macos --release. Record platform, test mode and gaps. Never treat a demo as a production test.
- Maintain wiki/ in OKF 0.2. Root index.md declares okf_version and links every concept. Give concept Markdown files YAML type, title and description. Keep log.md newest first using ISO dates. Do not put credentials in the wiki.

See [local agent access](wiki/agents.md) for MCP setup and boundaries. Use synthetic data for tests. Never enable sharing or start or stop real workloads as part of routine verification.
