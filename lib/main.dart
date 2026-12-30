import 'live_changes.dart';
import 'workspace_snapshot.dart';
import 'refresh_policy.dart';
import 'workspace_routes.dart';

import 'package:flutter/gestures.dart' show PointerScrollEvent;

import 'ucx.dart';
import 'upload_receipts.dart';
import 'initialization.dart';
import 'interactive.dart';
import 'job_inputs.dart';

import 'package:collection/collection.dart' show DeepCollectionEquality;

import 'package:yaml/yaml.dart' show loadYaml, YamlException;

import 'report_export.dart';
import 'remote_frame.dart';

import 'dart:ui' as ui;

import 'ssh/keyboard.dart' show ShellTerminal;
import 'ssh/viewport.dart' show TerminalViewport, KeyBar;

import 'package:desktop_drop/desktop_drop.dart'
    show DropTarget, DropItemDirectory;
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:pasteboard/pasteboard.dart' show Pasteboard;
import 'package:mime/mime.dart' show lookupMimeType;
import 'package:share_plus/share_plus.dart' show SharePlus, ShareParams;

import 'storage_map.dart';
import 'invitation.dart';
import 'provider_inputs.dart';

import 'package:package_info_plus/package_info_plus.dart';

import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:file_selector/file_selector.dart'
    show openFiles, XFile, getDirectoryPath, getSaveLocation;

import 'assistant_reply.dart';
import 'sections.dart';
import 'chat_engine.dart';
import 'chat_model.dart';
import 'context_window.dart';
import 'model_files.dart';
import 'system_chat.dart';
import 'ssh/key_manager.dart';
import 'ssh/identities.dart' show KeyRing;
import 'guides/catalog.dart';
import 'guides/progress.dart';
import 'guides/wizard.dart';
import 'guides/spotlight.dart';
import 'guides/terminal_preview.dart';
import 'startup_lock.dart';
import 'apple_transport.dart';
import 'status.dart';
import 'observations.dart';
import 'alerts.dart';
import 'thresholds.dart';
import 'token_qr.dart';
import 'connect_device.dart';
import 'project_data.dart';
import 'browser_login.dart';

import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'availability.dart';
import 'draft.dart';
import 'workspace_links.dart';
import 'document_merge.dart';
import 'application_source.dart';
import 'parameter_import.dart';
import 'connections.dart';
import 'ssh_target.dart';
import 'telemetry_series.dart';
import 'telemetry_plot.dart';
import 'job_choices.dart';

import 'package:crypto/crypto.dart' show sha256;

import 'terminal.dart';
import 'allocation.dart';

import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, mapEquals, listEquals;

import 'cloud.dart';
import 'agent.dart';

import 'package:flutter/services.dart';

part 'token_login.dart';
part 'access_start.dart';
part 'guides.dart';
part 'guided_flows.dart';
part 'onboarding.dart';
part 'token_entry.dart';
part 'job.dart';
part 'archive_target.dart';
part 'launch.dart';
part 'provider_form.dart';
part 'provider_edits.dart';
part 'provider_sections.dart';
part 'provider_table.dart';
part 'provider_controls.dart';
part 'launch_editor.dart';
part 'launch_presets.dart';
part 'launch_review.dart';
part 'machine_picker.dart';
part 'job_access.dart';
part 'jobs.dart';
part 'view_memory.dart';
part 'editor_drafts.dart';
part 'past_jobs.dart';
part 'overview.dart';
part 'members.dart';
part 'allocations.dart';
part 'submission_receipt.dart';
part 'grant_application.dart';
part 'grant_revision.dart';
part 'grant_history.dart';
part 'grant_form.dart';
part 'grant_assistant.dart';
part 'grant_renewal.dart';
part 'renewal_wizard.dart';
part 'quota_split.dart';
part 'telemetry.dart';
part 'stop_job.dart';
part 'job_selection.dart';
part 'runtime.dart';
part 'runtime_editor.dart';
part 'dashboard.dart';
part 'palette.dart';
part 'navigation.dart';
part 'quick_find.dart';
part 'find_actions.dart';
part 'account_setup.dart';
part 'preferences.dart';
part 'interface_detail.dart';
part 'account_activity.dart';
part 'provider_connections.dart';
part 'notification_targets.dart';
part 'job_preferences.dart';
part 'access_pages.dart';
part 'workspace.dart';
part 'workspace_refresh.dart';
part 'feature_view.dart';
part 'drives.dart';
part 'drive_transfers.dart';
part 'local_files.dart';
part 'file_exchange.dart';
part 'provider_terminal.dart';
part 'job_components.dart';
part 'network_options.dart';
part 'remote_desktop.dart';
part 'tree_search.dart';
part 'document_editor.dart';
part 'tabular_preview.dart';
part 'drive_sizes.dart';
part 'drive_services.dart';
part 'drive_metadata.dart';
part 'file_transfer.dart';
part 'file_review.dart';
part 'resource_quote.dart';
part 'firewall_editor.dart';
part 'sync_monitor.dart';
part 'model_comparison.dart';
part 'provider_draft.dart';
part 'resources.dart';
part 'usage_detail.dart';
part 'usage_scope.dart';
part 'usage_legacy.dart';
part 'usage_compare.dart';
part 'resource_access.dart';
part 'project.dart';
part 'catalog.dart';
part 'catalog_management.dart';
part 'private_apps.dart';
part 'virtual_machines.dart';
part 'stack_actions.dart';
part 'stack_progress.dart';
part 'invitation_links.dart';
part 'profile_choices.dart';
part 'profile.dart';
part 'avatar.dart';
part 'avatar_preview.dart';
part 'workspace_ai.dart';
part 'playground.dart';
part 'provider_composer.dart';
part 'provider_uploads.dart';
part 'provider_transcript.dart';
part 'workspace_tools.dart';
part 'service_access.dart';
part 'service_selection.dart';
part 'configuration.dart';
part 'binding_picker.dart';
part 'folder_browser.dart';
part 'storage_sources.dart';
part 'advanced_settings.dart';
part 'sharing.dart';
part 'mcp_router.dart';
part 'chat.dart';
part 'chat_results.dart';
part 'chat_gpu.dart';
part 'chat_examples.dart';
part 'chat_history.dart';
part 'chat_sidebar.dart';
part 'chat_settings.dart';
part 'model_library.dart';
part 'sharing_status.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _restoreAppearance();
  runApp(const UCloud());
}

void notice(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
Future<bool> confirm(
  BuildContext c,
  String title,
  String description, {
  Widget? options,
}) async =>
    await showDialog<bool>(
      context: c,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(description), ?options],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;
Widget _filterChip(
  String label,
  int count,
  bool selected,
  VoidCallback choose,
) => ChoiceChip(
  showCheckmark: false,
  selected: selected,
  selectedColor: blue,
  labelStyle: small.copyWith(
    fontWeight: FontWeight.w600,
    color: selected ? mist : blue,
  ),
  label: Text('$label  $count'),
  onSelected: (_) => choose(),
);

Widget heading(String text) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 12),
  child: Text(
    text,
    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 19, color: navy),
  ),
);
Widget panel(Widget child) => Container(
  decoration: BoxDecoration(
    color: surfaceCard,
    border: Border.all(color: line),
    borderRadius: BorderRadius.circular(12),
  ),
  clipBehavior: Clip.antiAlias,
  child: Material(color: Colors.transparent, child: child),
);

class UCloud extends StatelessWidget {
  const UCloud({
    super.key,
    this.home = const StartupGate(child: Entry(automaticGuides: true)),
  });
  final Widget home;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _displaySettings,
    builder: (context, _) {
      final brightness = _brightness(MediaQuery.platformBrightnessOf(context));
      return MaterialApp(
        title: 'UCloud',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: brightness,
          focusColor: blue.withValues(alpha: .28),
          colorScheme: ColorScheme.fromSeed(
            brightness: brightness,
            seedColor: blue,
            primary: blue,
            surface: surfaceCard,
          ),
          scaffoldBackgroundColor: mist,
          appBarTheme: AppBarTheme(
            backgroundColor: surfaceCard,
            foregroundColor: ink,
            centerTitle: false,
            scrolledUnderElevation: 0,
            titleTextStyle: TextStyle(
              color: ink,
              fontWeight: FontWeight.w600,
              fontSize: 18,
            ),
          ),
          dividerColor: line,
          visualDensity: VisualDensity.adaptivePlatformDensity,
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(44, 42),
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              side: BorderSide(color: blue.withValues(alpha: .32)),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              backgroundColor: selectionTint,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
          ),
          listTileTheme: ListTileThemeData(
            titleTextStyle: strong,
            subtitleTextStyle: TextStyle(color: muted, fontSize: 13),
          ),

          inputDecorationTheme: InputDecorationTheme(
            isDense: true,
            border: OutlineInputBorder(),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: line),
            ),
            filled: true,
            fillColor: surfaceCard,
          ),
        ),
        home: home,
      );
    },
  );
}

class Entry extends StatefulWidget {
  final bool automaticGuides;
  const Entry({super.key, this.automaticGuides = false});
  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  Cloud? cloud;
  bool prompted = false;
  final deviceBook = GuideBook(null);
  InterfaceDetail? firstDetail;
  void exploreDemo() => setState(() => cloud = Preview());
  bool waiting = false, cancelled = false;
  String? error;
  bool keep = false, restoring = false, stored = false, readFailed = false;
  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> forget() async {
    try {
      await CredentialStore.session.delete();
      stored = readFailed = false;
    } catch (_) {
      error =
          'Could not remove the saved session from secure storage. Try again.';
    }
  }

  Future<void> restore() async {
    restoring = true;
    error = null;
    Cloud? next;
    try {
      final token = await CredentialStore.session.read();
      readFailed = false;
      stored = token != null;
      if (token == null || !mounted) return;
      next = Cloud(token)..remembered = true;
      await next.authorize();
      if (mounted) cloud = next;
    } on MissingPluginException {
      return;
    } on ExpiredSession catch (e) {
      error = e.text;
      await forget();
    } catch (_) {
      readFailed = !stored;
      error = stored
          ? 'Could not restore the session. Retry or forget the saved login.'
          : 'Secure storage unavailable. Unlock your device or sign in for this session.';
    } finally {
      if (next != cloud) next?.close();
      if (mounted) setState(() => restoring = false);
    }
  }

  Future<void> signOut({bool explicitRemoval = false}) async {
    prompted = true;
    firstDetail = null;
    final tokenSession = cloud is PlatformCloud;
    final forgetTokens = tokenSession && cloud!.remembered;
    cloud?.close();
    setState(() {
      cloud = null;
      keep = false;
      restoring = true;
      error = null;
    });
    if (forgetTokens) {
      try {
        await CredentialStore.workspaces.delete();
      } catch (_) {
        error = 'Could not clear secure storage. Review workspaces and use Storage options to forget saved tokens.';
      }
    }
    if (stored || explicitRemoval) await forget();
    if (mounted) setState(() => restoring = false);
  }

  int accessRevision = 0;
  Future<void> connectTokens({
    PlatformCloud? preview,
    bool scan = false,
    bool add = false,
    bool direct = false,
  }) async {
    final previous = cloud;
    final wasSaved = preview?.remembered ?? false;
    final session = direct
        ? preview!.draft()
        : await Navigator.push<PlatformCloud>(
            context,
            MaterialPageRoute(
              builder: (_) => TokenLogin(
                current: previous is PlatformCloud ? previous : preview,
                switching: previous != null,
                scan: scan,
                add: add,
              ),
            ),
          );
    if (session == null) {
      if (mounted && wasSaved) {
        setState(() => accessRevision++);
      }
      return;
    }
    await activateTokens(previous, session);
  }

  Future<void> activateTokens(Cloud? previous, PlatformCloud session) async {
    if (!mounted || previous != cloud) {
      session.close();
      return;
    }
    if (stored) {
      await forget();
      if (!mounted || stored) {
        session.close();
        if (mounted) setState(() {});
        return;
      }
    }
    previous?.close();
    setState(() {
      error = null;
      cloud = session;
    });
  }

  BrowserLogin? browser;
  final registration = BrowserRegistration.configured();
  Future<void> cancelLogin() async {
    cancelled = true;
    if (browser != null) {
      await browser!.cancel();
    } else {
      await loginChannel.invokeMethod<void>('cancel');
    }
  }

  Future<void> start({bool external = false, bool edge = false}) async {
    if (waiting) return;
    cancelled = false;
    if (external) {
      final mobile = Platform.isIOS || Platform.isAndroid;
      browser = BrowserLogin(
        registration!,
        mobileLogin: mobile
            ? (url) => loginChannel.invokeMethod<String>(
                edge ? 'edge' : 'browser',
                url.toString(),
              )
            : null,
        mobileCancel: mobile
            ? () async {
                await loginChannel.invokeMethod<void>('cancel');
              }
            : null,
      );
    }
    setState(() {
      waiting = true;
      error = null;
    });
    Cloud? next;
    try {
      if (external) {
        final tokens = await browser!.start(
          launch: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
        );
        if (tokens == null || !mounted) return;
        next = Cloud.browser(registration!, tokens);
      } else {
        final token = await login();
        if (token == null || !mounted) return;
        next = Cloud(token);
      }
      await next.authorize();
      if (cancelled ||
          !mounted ||
          !await confirm(
            context,
            'Continue as ${next.user}?',
            'Verify that this is your own cloud.sdu.dk account.',
          )) {
        return;
      }
      if (keep && !external) {
        try {
          await next.remember();
          stored = true;
        } catch (_) {
          if (mounted) {
            notice(
              context,
              'Secure storage unavailable. Signed in for this session only.',
            );
          }
        }
      }
      if (mounted) cloud = next;
    } catch (e) {
      if (!cancelled) {
        error = edge && e is PlatformException && e.code == 'edge_unavailable'
            ? 'Could not open Microsoft Edge. Check that Edge is installed and allowed by your institution.'
            : external && e is FormatException
            ? 'Browser sign-in failed validation. Check the registration or try again.'
            : message(e);
      }
    } finally {
      if (cloud != next) next?.close();
      browser = null;
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild the custom palette on appearance changes without resetting the session.
    Theme.brightnessOf(context);
    if (cloud != null) {
      final sessionOwner = cloud;
      if (cloud!.needsAgreement || cloud!.needsSecurity) {
        return AccountSetup(
          cloud!,
          () {
            if (mounted && cloud == sessionOwner) setState(() {});
          },
          signOut,
          key: ObjectKey(cloud),
        );
      }
      return Home(
        cloud!,
        signOut,
        key: ObjectKey(cloud),
        automaticGuides: widget.automaticGuides,
        firstDetail: firstDetail,
        useTokens: (session) => activateTokens(sessionOwner, session),
      );
    }
    if (restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 432),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.all(Radius.circular(13)),
                        child: Image(
                          image: AssetImage(
                            'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@3x.png',
                          ),
                          width: 54,
                          height: 54,
                        ),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'UCloud',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                color: navy,
                              ),
                            ),
                            Text(
                              'SDU · Research computing',
                              style: TextStyle(color: sea),
                            ),
                          ],
                        ),
                      ),
                      const _AppearancePicker(compact: true),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (waiting) ...[
                    const LinearProgressIndicator(),
                    const Text('Waiting for UCloud…'),
                    if (browser == null &&
                        (Platform.isMacOS ||
                            Platform.isLinux ||
                            Platform.isWindows))
                      TextButton(
                        onPressed: () =>
                            loginChannel.invokeMethod<void>('raise'),
                        child: const Text('Show login window'),
                      ),
                    TextButton(
                      onPressed: cancelLogin,
                      child: const Text('Cancel sign-in'),
                    ),
                  ] else ...[
                    if (error != null) _accessError(error!),
                    if (stored || readFailed) ...[
                      FilledButton(
                        onPressed: () {
                          setState(() => restoring = true);
                          restore();
                        },
                        child: const Text('Retry saved login'),
                      ),
                      TextButton(
                        onPressed: () => signOut(explicitRemoval: true),
                        child: const Text('Forget saved login'),
                      ),
                    ],
                    _AccessStart(
                      key: ValueKey(accessRevision),
                      connect: connectTokens,
                      onChecked: checkWelcome,
                      institution: stored ? null : _institution(),
                      canResume: !stored && !readFailed,
                    ),
                    if (!stored)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: TextButton(
                          onPressed: exploreDemo,
                          child: const Text('Explore offline demo'),
                        ),
                      ),
                    TextButton.icon(
                      icon: const Icon(Icons.help_outline),
                      label: const Text('Help & guides'),
                      onPressed: () => welcome(manual: true),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _institution({VoidCallback? beforeStart, VoidCallback? refresh}) =>
      _accessPanel([
        Row(
          children: [
            const Expanded(
              child: Text('Use your institutional account at cloud.sdu.dk.'),
            ),
            IconButton(
              tooltip: 'Registration and verification help',
              icon: const Icon(Icons.help_outline),
              onPressed: () => _details(
                context,
                'Registration and verification',
                {
                  'New account': 'Choose Sign in to UCloud and complete registration in the sign-in window. Your institution supplies the registration session.',
                  'Verify email': 'Open the verification link in your inbox. After UCloud confirms the address, return here and sign in again.',
                  'Link expired': 'Restart sign-in and request a new email on the registration page. Do not paste a verification link into this app.',
                },
                actions: [
                  _action('UCloud documentation', Icons.open_in_new, () async {
                    try {
                      await openWeb('https://docs.cloud.sdu.dk/');
                    } catch (_) {
                      if (mounted) {
                        notice(
                          context,
                          'Open docs.cloud.sdu.dk in your browser.',
                        );
                      }
                    }
                  }),
                ],
              ),
            ),
          ],
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Keep me signed in'),
          subtitle: keep
              ? const Text('Save this session until sign-out or expiry.')
              : null,
          value: keep,
          onChanged: readFailed
              ? null
              : (v) {
                  setState(() => keep = v ?? false);
                  refresh?.call();
                },
        ),
        FilledButton.icon(
          onPressed: () {
            beforeStart?.call();
            start();
          },
          label: const Text('Sign in to UCloud'),
          icon: const Icon(Icons.arrow_forward),
        ),
        const SizedBox(height: 8),
        Text(
          'WAYF opens in the app. Your password and verification codes are never saved.',
          style: small,
        ),
        if (registration != null) ...[
          const Divider(),
          if (Platform.isIOS)
            OutlinedButton(
              onPressed: () {
                beforeStart?.call();
                start(external: true, edge: true);
              },
              child: const Text('Sign in with Microsoft Edge'),
            ),
          OutlinedButton(
            onPressed: () {
              beforeStart?.call();
              start(external: true);
            },
            child: const Text('Sign in with system browser'),
          ),
          Text(
            'External browser sign-in lasts for this app session.',
            style: small,
          ),
        ],
      ]);
}

class Home extends StatefulWidget {
  final Cloud api;
  final VoidCallback logout;
  final ValueChanged<PlatformCloud>? useTokens;
  final bool automaticGuides;
  final InterfaceDetail? firstDetail;
  const Home(
    this.api,
    this.logout, {
    super.key,
    this.firstDetail,
    this.useTokens,
    this.automaticGuides = false,
  });
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late InterfaceDetail detail = widget.firstDetail ?? InterfaceDetail.expert;
  bool detailEdited = false;
  final expandedPages = <(String?, int)>{};
  late final guideBook = GuideBook(api.demo ? "demo" : api.user);
  final guideScaffold = GlobalKey<ScaffoldState>();
  final navigation = WorkspaceNavigation<_WorkspaceView>();
  List<PageLocation> get priorPages => navigation.previous;
  List<PageLocation> get laterPages => navigation.next;
  bool traversing = false;
  _Hub? hub;
  int accessTab = 0, settingsTab = 0;
  int modelPage = 0;
  bool panelBusy = false;
  final accessPages = [0, 0, 0, 0];
  int notificationsPage = 0;
  _Transfer? transfer;
  String? selectedFingerprint;

  Cloud get api => widget.api;
  late final alerts = DeviceAlerts(api)
    ..alerts.onTask = liveTask
    ..alerts.onProjects = liveProjects
    ..alerts.onNotification = liveNotification;
  LiveChanges changes = LiveChanges();
  Timer? changeTimer;
  String? project;
  String _title = 'My workspace';
  String get title => workspaceNames[project] ?? _title;
  set title(String value) => _title = value;
  late Map<String?, String> workspaceNames;
  late List<Json> _projects;
  List<Json> get projects => _projects;
  set projects(List<Json> value) {
    workspaceNames = _workspaceNames(value, api.personalAvailable);
    _projects = value;
  }

  List<Json> jobs = [];
  List<Allocation> balances = [];
  String? providerFilter;
  _BalanceFilter balanceFilter = _BalanceFilter.all;
  Json status = {};
  int get workspaceCount => projects.length + (api.personalAvailable ? 1 : 0);
  DateTime? workspaceUpdated;
  Map<String?, _WorkspaceView> get _views => navigation.views;
  _WorkspaceView get viewMemory =>
      _views.putIfAbsent(project, _WorkspaceView.new);
  Set<String> get expandedJobs => viewMemory.expanded;
  void rememberView() {
    if (tab == 3) return;
    final v = viewMemory;
    v.search[tab] = localSearch.text;
    v.jobs = jobFilter;
    v.members = memberFilter;
    v.balance = balanceFilter;
    v.provider = providerFilter;
    v.tab = tab;
  }

  void restoreView() {
    final v = viewMemory;
    localSearch.text = v.search[tab] ?? '';
    jobSelection = _initialSelection;
    jobFilter = v.jobs;
    memberFilter = v.members;
    balanceFilter = v.balance;
    providerFilter = v.provider;
  }

  bool locationChecked = false;
  int generation = 0;
  int get tab => navigation.page.index;
  set tab(int value) => navigation.page = WorkspacePage.values[value];
  bool loading = false, busy = false;
  List<String> errors = [];
  AgentServer? agent;
  bool dashboardReady = false;
  bool starting = false;
  void revoke() {
    agent?.stop();
    agent = null;
  }

  SavedSharing? saved;
  bool restoreFailed = false;
  bool get paused => agent == null && (saved != null || restoreFailed);
  bool get canSave => Platform.isMacOS && !api.demo && api is! PlatformCloud;
  String get agentLabel => agent == null
      ? (paused ? 'MCP paused' : 'MCP off')
      : 'MCP ${agent!.port}';
  Future<String?> sharingStore(String method, [SavedSharing? grant]) =>
      loginChannel.invokeMethod<String>('${method}Sharing', {
        'account': api.user,
        if (grant != null) 'value': grant.encode(),
      });

  Future<void> initializeSharing() async {
    if (canSave) {
      starting = true;
      try {
        final raw = await sharingStore('restore');
        if (!mounted) return;
        if (raw != null) {
          saved = SavedSharing.decode(raw);
        }
      } catch (_) {
        restoreFailed = true;
      } finally {
        starting = false;
      }
    }
    if (mounted) await load();
  }

  Future<void> stopSharing() async {
    if (starting) return;
    starting = true;
    final remove = canSave && (saved != null || restoreFailed);
    setState(() {
      revoke();
      saved = null;
      restoreFailed = false;
    });
    try {
      if (remove) await sharingStore('forget');
    } catch (_) {
      if (mounted) {
        setState(() => restoreFailed = true);
        notice(
          context,
          'Access stopped. Could not delete the saved key. Retry Stop access.',
        );
      }
    } finally {
      starting = false;
    }
  }

  Future<void> resumeSharing() async {
    final grant = saved;
    if (grant == null || agent != null || starting || !dashboardReady) return;
    final selected = {
      for (final e in grant.selection.entries)
        if (e.key == personalId || projects.any((p) => p['id'] == e.key))
          e.key: e.value,
    };
    if (selected.isNotEmpty) {
      await startSharing(
        grant.details,
        grant.launches,
        null,
        selected,
        resume: grant,
        stops: grant.stops,
        runtime: grant.runtime,
        grants: grant.grants,
        waived: grant.waived,
      );
    }
  }

  void submitted(String? scope, JobRequest request, String id) {
    if (!mounted) return;
    board.checked = null;
    notice(
      context,
      '${AgentJobs.actions[request.tool] ?? 'Resource application'} · Submitted #$id',
    );
    if (project == scope || tab == 3) load();
  }

  Future<void> startSharing(
    bool details,
    bool launches,
    Duration? lifetime,
    Map<String, String> selected, {
    required bool stops,
    bool runtime = false,
    bool grants = false,
    Set<String> waived = const {},
    SavedSharing? resume,
  }) async {
    final initial = selected.keys.first;
    starting = true;
    try {
      late final AgentServer server;
      final router = buildMcpRouter(
        context,
        api,
        selected,
        details: details,
        launches: launches,
        stops: stops,
        runtime: runtime,
        grants: grants,
        waived: waived,
        live: () =>
            mounted && agent == server && server.active && !loading && !busy,
        onSubmitted: submitted,
      );
      server = await AgentServer.start(
        () => null,
        () {
          if (mounted && agent == server) setState(() => agent = null);
        },
        lifetime: lifetime,
        resume: resume,
        projects: router,
      );
      if (!mounted) {
        server.stop();
        return;
      }
      if (lifetime == null && resume == null) {
        final grant = SavedSharing(
          projectScope(initial),
          selected[initial]!,
          server.port,
          server.token,
          details,
          launches,
          workspaces: selected,
          stops: stops,
          runtime: runtime,
          grants: grants,
          waived: waived,
        );
        try {
          if (canSave) await sharingStore('remember', grant);
        } catch (_) {
          server.stop();
          if (mounted) {
            notice(
              context,
              'Keychain could not save MCP access. Sharing is off.',
            );
          }
          return;
        }
        if (!mounted) {
          server.stop();
          return;
        }
        saved = grant;
      }
      setState(() => agent = server);
    } catch (_) {
      if (mounted) {
        notice(
          context,
          resume == null
              ? 'Could not start local MCP.'
              : 'MCP paused. Could not reopen its saved port.',
        );
      }
      return;
    } finally {
      starting = false;
    }
  }

  late final refreshPolicy = RefreshPolicy(automaticRefresh, demo: api.demo);
  _DrivesState? drivePanel;
  @override
  void initState() {
    super.initState();
    final preferences = restoreDetail();
    final notifications = api.demo ? Future<void>.value() : alerts.restore();
    project = api.initialProject;
    projects = api.tokenProjects ?? [];
    if (project != null) title = projects.first['specification']['title'];
    final startup = initializeSharing();
    if (widget.automaticGuides) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.wait([startup, notifications, preferences]);
        if (mounted) await onboard();
      });
    }
    unawaited(refreshPolicy.restore(syncAutomatic));
  }

  @override
  void dispose() {
    changeTimer?.cancel();
    alerts.dispose();
    board.dispose();
    localSearch.dispose();
    localFocus.dispose();
    revoke();
    refreshPolicy.dispose();
    super.dispose();
  }

  Object? activeScope;
  Future<void>? pendingLoad;
  Future<void> load({bool quiet = false}) {
    final scope = (api, api.user, project, tab, section, globalJobs);
    if (quiet && loading && activeScope == scope && pendingLoad != null) {
      return pendingLoad!;
    }
    activeScope = scope;
    return pendingLoad = _loadWorkspace(quiet: quiet);
  }

  Future<void> _loadWorkspace({required bool quiet, Set<Feed>? only}) async {
    board.data.invalidate();
    final feeds = only ?? workspaceFeeds(tab, section);
    final ticket = ++generation, p = project, user = api.user;
    bool current() =>
        mounted && ticket == generation && api.user == user && !api.closed;
    setState(() {
      loading = true;
      if (tab == 3 || globalJobs) board.done = 0;
      if (only == null) {
        errors = [];
      } else {
        errors.removeWhere(
          (error) => switch (error.split(' •').first) {
            'Jobs' || 'Queue' || 'Public IPs' => only.contains(Feed.activity),
            'Allocations' => only.contains(Feed.allocations),
            _ => false,
          },
        );
      }
      if (!quiet) {
        dashboardReady = false;
        workspaceUpdated = null;
        queue = [];
        ips = [];
        jobs = [];
        balances = [];
        status = {};
      }
    });
    if (tab == 3 || globalJobs) {
      await gather(ticket);
      return;
    }
    Future<void> run(
      String section,
      Future<dynamic> source,
      void Function(dynamic) save,
    ) async {
      try {
        final data = await source;
        if (current()) setState(() => save(data));
      } catch (e) {
        if (current()) {
          setState(() {
            errors.add('$section • ${message(e)}');
            dashboardReady = false;
            switch (section) {
              case 'Members':
                status = {};
              case 'Allocations':
                balances = [];
              case 'Jobs':
                jobs = [];
              case 'Queue':
                queue = [];
              case 'Public IPs':
                ips = [];
            }
          });
        }
      }
    }

    await Future.wait([
      if (only == null)
        run('Projects', api.workspaceProjects(), (v) => projects = v),
      if (feeds.contains(Feed.activity))
        run(
          'Jobs',
          api.list(
            'jobs/browse',
            project: p,
            query: {
              'filterState': 'RUNNING',
              'includeApplication': 'true',
              'includeProduct': 'true',
              'includeUpdates': 'true',
            },
          ),
          (v) => jobs = (v as List<Json>)
              .where((j) => j['status']['state'] == 'RUNNING')
              .toList(),
        ).then((_) async {
          if (!current()) return;
          if (jobs.isEmpty) {
            ips = [];
            return;
          }
          await run(
            'Public IPs',
            api.list('networkips/browse', project: p),
            (v) => ips = v,
          );
        }),
      if (feeds.contains(Feed.activity))
        run(
          'Queue',
          api.list(
            'jobs/browse',
            project: p,
            query: {
              'filterState': 'IN_QUEUE',
              'includeProduct': 'true',
              'includeApplication': 'true',
              'includeUpdates': 'true',
            },
          ),
          (v) => queue = (v as List<Json>)
              .where((j) => j['status']['state'] == 'IN_QUEUE')
              .toList(),
        ),
      if (feeds.contains(Feed.allocations))
        run(
          'Allocations',
          api.list('accounting/v2/browseWallets', project: p),
          (v) {
            Observations.of(api)
                .record(p, rows(v).map(Allocation.from), DateTime.now());
            balances = rows(v).map(Allocation.from).toList()
              ..sort((a, b) => b.priority.compareTo(a.priority));
            if (!balances.any((item) => item.provider == providerFilter)) {
              providerFilter = null;
            }
          },
        ),
      if (p != null && (!quiet || feeds.contains(Feed.members)))
        run(
          'Members',
          api.request(
            'projects/v2/retrieve',
            project: p,
            query: {'id': p, 'includeMembers': 'true'},
          ),
          (v) => status = {...v['status']},
        ),
    ]);
    if (current()) {
      setState(() {
        loading = false;
        if (only == null) workspaceUpdated = DateTime.now();
        dashboardReady = errors.every((e) => e.startsWith('Public IPs •'));
      });
      if (widget.automaticGuides &&
          !api.demo &&
          (jobs.isNotEmpty || queue.isNotEmpty) &&
          guideBook.state(Guide.launch).isEmpty) {
        unawaited(guideBook.markExperienced(Guide.launch));
      }
      await resumeSharing();
    }
  }

  List<Json> queue = [], ips = [];
  _MemberFilter memberFilter = _MemberFilter.all;

  bool failed(String section) => errors.any((e) => e.startsWith('$section •'));
  JobConnections connectionsFor(Json j) => JobConnections(
    j,
    ips,
    unavailable: failed('Public IPs')
        ? 'Lookup failed'
        : loading && ips.isEmpty
        ? 'Checking…'
        : null,
  );

  void resetSearch() {
    jobFilter = null;
    jobSelection = _initialSelection;
    memberFilter = _MemberFilter.all;
    balanceFilter = _BalanceFilter.all;
    providerFilter = null;
    localSearch.clear();
  }

  final fileClipboard = _FileClipboard();
  bool allJobs = false;
  bool get globalJobs => allJobs && tab == 1 && section <= 1;
  final jobCache = _JobCache();
  _JobSelection jobSelection = _initialSelection;
  String? jobFilter;
  int historyRefresh = 0;
  int sectionRevision = 0;
  void refreshWorkspace() {
    if (busy) return;
    if (tab == 5 && drivePanel?.refreshListing() == true) return;
    if (loading) return;
    sectionRevision++;
    if (tab == 1 && section == 1) {
      historyRefresh++;
      for (final view in allJobs ? _views.values : [viewMemory]) {
        view.history = _History()..outcome = view.history.outcome;
      }
    }
    load(quiet: true);
  }

  bool split = false, paneFits = false;
  String? selectedJob, selectedScope;
  Widget dashboardInbox() =>
      _InboxLinks(this, key: ValueKey((api, project, board.checked)));
  String? submittedId;
  void showSubmission(String? scope, String label, String id) {
    if (!mounted) return;
    board.checked = null;
    rememberView();
    setState(() {
      allJobs = false;
      project = scope;
      title = label;
      tab = 1;
      restoreView();
      jobFilter = null;
      viewMemory.sections.remove(1);
      localSearch.clear();
      selectedScope = scope;
      selectedJob = id;
      submittedId = id;
      rememberLocation();
    });
    notice(context, 'Submitted job $id');
    load();
  }

  bool get sideBySide => split && tab == 1 && section == 0 && paneFits;
  Widget detailPane() {
    final space = globalJobs ? board.spaces[selectedScope] : null;
    final scope = globalJobs ? selectedScope : project;
    final label = space?.name ?? title;
    final active = [
      if (globalJobs) ...[
        ...?space?.running,
        ...?space?.waiting,
      ] else ...[
        ...jobs,
        ...queue,
      ],
    ].where((j) => j['id'] == selectedJob).firstOrNull;
    if (active == null) {
      return Center(
        child: Text(
          selectedJob == null
              ? 'Select a job to view details'
              : loading
              ? 'Refreshing job…'
              : 'This job is no longer in the active list.',
        ),
      );
    }
    return JobView(
      api,
      scope,
      active,
      space?.connection(active) ?? connectionsFor(active),
      label,
      detail: workspaceDetail,
      key: ValueKey((scope, selectedJob)),
      ask: (draft) => openChat(draft: draft),
      onSubmitted: (id) => showSubmission(scope, label, id),
      paneClose: (changed) {
        setState(() => selectedJob = null);
        if (changed) {
          board.checked = null;
          load(quiet: true);
        }
      },
    );
  }

  final board = _Board();
  final localSearch = TextEditingController();
  final localFocus = FocusNode();
  void routeNotification(Json item) => unawaited(openNotification(item));

  void updateHome(VoidCallback update) => setState(update);
  Future<void> openRun(
    String? scope,
    String label,
    Json job,
    JobConnections info,
  ) async {
    if (sideBySide && (globalJobs || scope == project)) {
      setState(() {
        selectedScope = scope;
        selectedJob = job['id'];
      });
      return;
    }
    String? submitted;
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => JobView(
          api,
          scope,
          job,
          info,
          label,
          detail: workspaceDetail,
          ask: (draft) => openChat(draft: draft),
          onSubmitted: (id) => submitted = id,
        ),
      ),
    );
    if (submitted != null) {
      showSubmission(scope, label, submitted!);
      return;
    }
    if (created == true) board.checked = null;
    if (mounted &&
        (!loading || created == true) &&
        (tab != 3 ||
            board.checked == null ||
            refreshPolicy.stale(board.checked!))) {
      load(quiet: true);
    }
  }

  void goSpace(String? id, String label, int dest) {
    if (busy || starting || panelBusy) return;
    if (project != id) {
      navigation.resetHistory();
    } else if (tab != dest) {
      rememberPage();
    }
    hub = null;
    final changed = project != id || tab == 3 || allJobs;
    allJobs = false;
    rememberView();
    setState(() {
      submittedId = null;
      if (project != id || selectedScope != id) selectedJob = null;
      project = id;
      title = label;
      tab = dest;
      rememberLocation();
      restoreView();
    });
    if (changed || dest == 2) {
      load();
    } else if (dest != 5) {
      load(quiet: true);
    }
  }

  void navigate(int dest) {
    if (busy || starting || panelBusy) return;
    if (hub != null) closeHub();
    if (dest == tab) return;
    if (dest != 3) {
      goSpace(project, title, dest);
      return;
    }
    rememberPage();
    setState(() {
      rememberView();
      allJobs = false;
      tab = 3;
      rememberLocation();
      resetSearch();
    });
    if (loading ||
        board.directoryError != null ||
        board.spaces.length != workspaceCount ||
        projects.any((p) => !board.spaces.containsKey(p['id'])) ||
        board.checked == null ||
        refreshPolicy.stale(board.checked!) ||
        errors.isNotEmpty) {
      load();
    }
  }

  Widget searchBox(TextEditingController c, FocusNode focus, String hint) =>
      TextField(
        controller: c,
        focusNode: focus,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: small,
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          prefixIcon: const Icon(Icons.search, size: 18),
          prefixIconConstraints: BoxConstraints(
            minWidth: 36,
            minHeight: _hitHeight(context, 0),
          ),
          suffixIcon: c.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.cancel, size: 16),
                  onPressed: () => setState(c.clear),
                ),
          suffixIconConstraints: BoxConstraints(
            maxHeight: _hitHeight(context, 32),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: line),
          ),
        ),
      );
  Future<void> startApp({
    bool guided = false,
    String? application,
    String? folder,
    String? file,
    bool openWith = false,
    String? archiveFormat,
  }) async {
    if (busy) return;
    final pick = !openWith && (tab == 3 || globalJobs);
    final destination = pick ? await chooseDestination() : null;
    if (!mounted || (pick && destination == null)) return;
    var selected = destination == null ? project : destination.id;
    var name = destination?.name ?? title;
    final owner = api.user;
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (c, rebuild) {
            final spaces = accountSpaces;
            return Launch(
              api,
              selected,
              name,
              key: ValueKey(selected),
              initialApp: application,
              detail: workspaceDetail,
              guided: guided || workspaceDetail.basic && !openWith,
              openWith: openWith,
              archiveFormat: archiveFormat,
              initialFolder: folder,
              initialFile: file,
              changeWorkspace:
                  spaces.length < 2 ||
                      file != null ||
                      folder != null ||
                      openWith ||
                      application != null
                  ? null
                  : () async {
                      final choice = await _workspacePicker(
                        c,
                        spaces,
                        selected ?? personalId,
                        'Where should it run?',
                      );
                      if (!mounted ||
                          !c.mounted ||
                          choice == null ||
                          choice == (selected ?? personalId) ||
                          api.closed ||
                          api.user != owner ||
                          !accountSpaces.containsKey(choice)) {
                        return;
                      }
                      rebuild(() {
                        selected = choice == personalId ? null : choice;
                        name = accountSpaces[choice]!;
                        guided = true;
                      });
                    },
            );
          },
        ),
      ),
    );
    if (mounted && id != null) {
      showSubmission(selected, name, id);
    }
  }

  Widget workspacePage(bool wide, bool admin) {
    final q = localSearch.text.trim().toLowerCase();
    if (tab != 0) return sectionContent(wide, q, admin);
    return ListView(
      key: PageStorageKey((project, tab)),
      padding: EdgeInsets.all(wide ? 22 : 12),
      children: [
        for (final e in errors) Text(e, style: TextStyle(color: amber)),
        if (tab == 0) workspaceOverview(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      paneFits = c.maxWidth >= 1200;
      final wide = c.maxWidth >= 760;
      final compact = c.maxWidth - (wide ? 206 : 0) < 650;
      final global = tab == 3;
      final smallHeader =
          c.maxWidth < 360 ||
          (compact && MediaQuery.textScalerOf(context).scale(16) > 20);
      final labelled = !global;
      const tabs = [
        'Overview',
        'Jobs',
        'Project',
        'Dashboard',
        'Resources',
        'Drives',
      ];
      const icons = [
        Icons.home_outlined,
        Icons.terminal,
        Icons.group_outlined,
        Icons.dashboard_outlined,
        Icons.pie_chart_outline,
        Icons.folder_open_outlined,
      ];
      final admin = canManageMembers;
      void closeMenu() {
        if (!wide) Navigator.pop(context);
      }

      Widget navItem(int n) => GuideAnchor(
        tabs[n],
        ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          selected: hub == null && tab == n,
          selectedTileColor: selectionTint,
          selectedColor: blue,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          horizontalTitleGap: 8,
          minLeadingWidth: 20,
          leading: Icon(
            icons[n],
            size: 18,
            color: hub == null && tab == n ? blue : muted,
          ),
          title: Text(
            tabs[n],
            style: TextStyle(
              fontSize: 14,
              color: hub == null && tab == n ? blue : ink,
              fontWeight: hub == null && tab == n
                  ? FontWeight.w600
                  : FontWeight.w400,
            ),
          ),
          onTap: () {
            closeMenu();
            navigate(n);
          },
        ),
      );
      Widget spacePicker() => _WorkspaceHeading(
        null,
        name: title,
        sidebar: true,
        change: busy || starting ? null : () => switchWorkspace(closeMenu),
      );
      final pageTitle = Text(
        tabs[tab],
        style: TextStyle(
          fontSize: wide ? 22 : 17,
          color: ink,
          fontWeight: FontWeight.w700,
          letterSpacing: -.5,
        ),
        overflow: TextOverflow.ellipsis,
      );
      final pinTools = c.maxHeight >= 670;
      final nav = ListTileTheme(
        data: ListTileThemeData(
          minTileHeight: _hitHeight(context, 38),
          dense: true,
          minVerticalPadding: 1,
        ),
        child: Material(
          color: groupTint,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(10, pinTools ? 10 : 4, 10, 6),
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        left: 9,
                        bottom: pinTools ? 10 : 2,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_rounded, size: 29, color: blue),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'UCloud',
                              style: TextStyle(
                                color: ink,
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -.6,
                              ),
                            ),
                          ),
                          if (c.maxWidth < 480 && hub == null)
                            guideButton(close: closeMenu),
                          IconButton(
                            tooltip: 'Quick find',
                            icon: const Icon(Icons.search),
                            onPressed: () {
                              closeMenu();
                              quickFind();
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(left: 8, bottom: 4),
                      child: Text('Across workspaces', style: small),
                    ),
                    navItem(3),
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      horizontalTitleGap: 8,
                      minLeadingWidth: 20,
                      leading: const Icon(Icons.chat_bubble_outline, size: 18),
                      title: const Text('Assistant'),
                      onTap: busy || starting
                          ? null
                          : () {
                              closeMenu();
                              openChat();
                            },
                    ),
                    Divider(height: pinTools ? 14 : 6),
                    Padding(
                      padding: EdgeInsets.only(left: 8),
                      child: Text('Workspace', style: small),
                    ),
                    spacePicker(),
                    for (final n in [0, 1, 5, if (project != null) 2, 4])
                      navItem(n),
                    if (!pinTools) ...hubItems(closeMenu),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (pinTools) ...hubItems(closeMenu),
            ],
          ),
        ),
      );
      final shortcut = Platform.isMacOS;
      return PopScope(
        canPop: hub == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && hub != null) closeHub();
        },
        child: CallbackShortcuts(
          bindings: hub != null
              ? {const SingleActivator(LogicalKeyboardKey.escape): closeHub}
              : {
                  const SingleActivator(
                    LogicalKeyboardKey.arrowLeft,
                    alt: true,
                  ): () =>
                      traverse(false),
                  const SingleActivator(
                    LogicalKeyboardKey.arrowRight,
                    alt: true,
                  ): () =>
                      traverse(true),
                  SingleActivator(
                    LogicalKeyboardKey.keyK,
                    meta: shortcut,
                    control: !shortcut,
                  ): quickFind,
                  if (sideBySide && selectedJob != null)
                    const SingleActivator(LogicalKeyboardKey.escape): () =>
                        setState(() => selectedJob = null),
                  SingleActivator(
                    LogicalKeyboardKey.keyR,
                    meta: shortcut,
                    control: !shortcut,
                  ): () {
                    refreshWorkspace();
                  },
                  SingleActivator(
                    LogicalKeyboardKey.keyF,
                    meta: shortcut,
                    control: !shortcut,
                  ): () {
                    if (tab == 0) navigate(1);
                    (tab == 3 ? board.focus : localFocus).requestFocus();
                  },
                  SingleActivator(
                    LogicalKeyboardKey.digit1,
                    meta: shortcut,
                    control: !shortcut,
                  ): () =>
                      navigate(3),
                  SingleActivator(
                    LogicalKeyboardKey.digit2,
                    meta: shortcut,
                    control: !shortcut,
                  ): () =>
                      navigate(1),
                },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              key: guideScaffold,
              bottomNavigationBar:
                  wide || MediaQuery.sizeOf(context).height < 560
                  ? null
                  : Builder(
                      builder: (c) => NavigationBar(
                        height: 64,
                        selectedIndex: hub != null
                            ? 3
                            : tab == 3
                            ? 0
                            : tab == 1
                            ? 1
                            : 3,
                        onDestinationSelected: busy || starting
                            ? null
                            : (i) {
                                switch (i) {
                                  case 0:
                                    navigate(3);
                                  case 1:
                                    navigate(1);
                                  case 2:
                                    openChat();
                                  case 3:
                                    Scaffold.of(c).openDrawer();
                                }
                              },
                        destinations: const [
                          NavigationDestination(
                            icon: Icon(Icons.dashboard_outlined),
                            label: 'Dashboard',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.terminal),
                            label: 'Jobs',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.chat_bubble_outline),
                            label: 'Assistant',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.more_horiz),
                            label: 'More',
                          ),
                        ],
                      ),
                    ),
              drawer: wide ? null : Drawer(child: SafeArea(child: nav)),
              body: SafeArea(
                child: Row(
                  children: [
                    if (wide) SizedBox(width: 206, child: nav),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Offstage(
                            offstage: hub != null,
                            child: ExcludeFocus(
                              excluding: hub != null,
                              child: Column(
                                children: [
                                  Material(
                                    color: surfaceCard,
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: wide ? 22 : 6,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        children: [
                                          if (!wide)
                                            Builder(
                                              builder: (ctx) => IconButton(
                                                icon: const Icon(Icons.menu),
                                                tooltip: 'Navigation',
                                                onPressed: () =>
                                                    Scaffold.of(ctx)
                                                        .openDrawer(),
                                              ),
                                            ),
                                          Expanded(
                                            child: !global && tab != 1
                                                ? _WorkspaceHeading(
                                                    pageTitle,
                                                    name:
                                                        api.demo &&
                                                            c.maxWidth < 360
                                                        ? 'DEMO · $title'
                                                        : title,
                                                    change: busy || starting
                                                        ? null
                                                        : () => switchWorkspace(
                                                            () {},
                                                          ),
                                                  )
                                                : Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      pageTitle,
                                                      if (tab == 1 &&
                                                          api.demo &&
                                                          c.maxWidth < 360)
                                                        Text(
                                                          'DEMO',
                                                          style: small,
                                                        ),
                                                    ],
                                                  ),
                                          ),
                                          if (api.demo &&
                                              tab != 0 &&
                                              (!labelled || c.maxWidth >= 360))
                                            Padding(
                                              padding: EdgeInsets.only(
                                                right: 6,
                                              ),
                                              child: Text(
                                                'DEMO',
                                                style: TextStyle(
                                                  color: sea,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          if (!wide &&
                                              (c.maxWidth >= 450 ||
                                                  (!labelled &&
                                                      c.maxWidth >= 360)) &&
                                              (Platform.isMacOS ||
                                                  Platform.isLinux ||
                                                  Platform.isWindows))
                                            IconButton(
                                              icon: const Icon(
                                                Icons.hub_outlined,
                                                size: 19,
                                              ),
                                              tooltip:
                                                  'Agent access · $agentLabel',
                                              onPressed: () =>
                                                  openHub(_Hub.access, 3),
                                            ),
                                          if (c.maxWidth >= 1200 &&
                                              tab == 1 &&
                                              section == 0)
                                            IconButton(
                                              tooltip: split
                                                  ? 'Single pane'
                                                  : 'Split view',
                                              isSelected: split,
                                              onPressed: () => setState(
                                                () => split = !split,
                                              ),
                                              icon: const Icon(
                                                Icons.vertical_split_outlined,
                                              ),
                                            ),
                                          if (c.maxWidth >= 480) guideButton(),
                                          if (tab == 0) sectionMenu(),
                                          IconButton(
                                            tooltip: shortcut
                                                ? 'Refresh  ⌘R'
                                                : 'Refresh',
                                            onPressed: loading || busy
                                                ? null
                                                : refreshWorkspace,
                                            icon: const Icon(
                                              Icons.refresh,
                                              size: 20,
                                            ),
                                          ),
                                          if (tab == 2 &&
                                              admin &&
                                              section == 0 &&
                                              !workspaceDetail.basic)
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: c.maxWidth < 360
                                                    ? 128
                                                    : 180,
                                              ),
                                              child: FilledButton.icon(
                                                style: FilledButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                      ),
                                                ),
                                                icon: const Icon(
                                                  Icons.add,
                                                  size: 17,
                                                ),
                                                label: const Text(
                                                  'Invite member',
                                                ),
                                                onPressed: busy || loading
                                                    ? null
                                                    : invite,
                                              ),
                                            ),
                                          if (tab < 4 &&
                                              tab != 2 &&
                                              smallHeader)
                                            IconButton.filled(
                                              tooltip: 'Start app',
                                              onPressed:
                                                  busy || directoryUnavailable
                                                  ? null
                                                  : startApp,
                                              icon: const Icon(Icons.add),
                                            )
                                          else if (tab < 4 && tab != 2)
                                            ConstrainedBox(
                                              constraints: BoxConstraints(
                                                maxWidth: c.maxWidth < 360
                                                    ? 112
                                                    : compact
                                                    ? 150
                                                    : 250,
                                              ),
                                              child: Tooltip(
                                                message: global
                                                    ? 'Choose launch workspace'
                                                    : 'Start app in $title',
                                                child: FilledButton.icon(
                                                  onPressed:
                                                      busy ||
                                                          directoryUnavailable
                                                      ? null
                                                      : startApp,
                                                  icon: const Icon(
                                                    Icons.add,
                                                    size: 18,
                                                  ),
                                                  label: Text(
                                                    'Start app',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (loading || busy)
                                    const LinearProgressIndicator(minHeight: 2)
                                  else
                                    const SizedBox(height: 2),
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Expanded(
                                          flex: 5,
                                          child: directoryUnavailable
                                              ? directoryRecovery()
                                              : global
                                              ? activity(compact)
                                              : workspacePage(
                                                  wide && !sideBySide,
                                                  admin,
                                                ),
                                        ),
                                        if (sideBySide &&
                                            !directoryUnavailable) ...[
                                          const VerticalDivider(width: 1),
                                          Expanded(
                                            flex: 6,
                                            child: detailPane(),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (hub != null) hubPage(wide),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
