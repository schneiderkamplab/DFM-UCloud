import 'transcript_store.dart';
import 'delivery_journal.dart';
import 'workspace_controller.dart';
import 'workspace_directory.dart';
import 'workspace_loader.dart';
import 'active_jobs_controller.dart';
import 'job_search.dart';
import 'live_changes.dart';
import 'live_refresh_controller.dart';
import 'workspace_snapshot.dart';
import 'refresh_policy.dart';
import 'workspace_routes.dart';

import 'package:flutter/gestures.dart' show PointerScrollEvent;

import 'ucx.dart';
import 'upload_receipts.dart';
import 'initialization.dart';
import 'interactive.dart';
import 'job_index.dart';
import 'index_cache.dart';
import 'index_manifest.dart';
import 'scan_automation.dart';
import 'temporary_scan.dart';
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
import 'scan_journal.dart';
import 'scan_settings.dart';
import 'scan_plan.dart';
import 'scan_discovery.dart';
import 'scan_queue.dart';
import 'storage_activity.dart';
import 'storage_entries.dart';
import 'scan_issue_groups.dart';
import 'drive_scan_options.dart';
import 'storage_scan.dart';
import 'storage_rescans.dart';
import 'scan_estimates.dart';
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
import 'sharing_controller.dart';

import 'package:flutter/services.dart';

export 'job_search.dart' show jobName, machineLabel;
export 'live_refresh_controller.dart' show taskReference;
export 'sharing_controller.dart' show SharingChoice;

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
part 'storage_panel.dart';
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
part 'home_data.dart';
part 'home_sharing.dart';
part 'home_navigation.dart';
part 'home_jobs.dart';
part 'home_layout.dart';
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
part 'drive_index_ui.dart';
part 'drive_cache_ui.dart';
part 'drive_automation_ui.dart';
part 'drive_treemap.dart';
part 'drive_rescans.dart';
part 'drive_scan_issues.dart';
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
      // ListTile uses the supplied style as a complete replacement. Preserve
      // platform font families, fallbacks and text metrics.
      final type = ThemeData(brightness: brightness).textTheme;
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
            titleTextStyle: type.titleSmall?.merge(strong),
            subtitleTextStyle: type.bodySmall?.copyWith(
              color: muted,
              fontSize: 13,
            ),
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

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late InterfaceDetail detail = widget.firstDetail ?? InterfaceDetail.expert;
  bool detailEdited = false, pinDrives = false, pinManagement = false;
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
    ..alerts.onProjects = liveRefresh.projects
    ..alerts.onNotification = liveRefresh.notification;
  late final liveRefresh = LiveRefreshController(
    enabled: () => !api.closed && refreshPolicy.seconds > 0,
    blocked: () => refreshBlocked,
    apply: applyChanges,
  );
  late final directoryController = WorkspaceDirectory(
    api.tokenProjects ?? [],
    personal: api.personalAvailable,
    initial: api.initialProject,
  );
  String? get project => directoryController.selected;
  String get title => directoryController.title;
  Map<String?, String> get workspaceNames => directoryController.names;
  Map<String, String> get accountSpaces => directoryController.accountSpaces;
  List<Json> get projects => directoryController.projects;

  List<Json> jobs = [];
  List<Allocation> balances = [];
  String? providerFilter;
  _BalanceFilter balanceFilter = _BalanceFilter.all;
  Json status = {};
  int get workspaceCount => workspaceNames.length;
  DateTime? workspaceUpdated;
  Map<String?, _WorkspaceView> get _views => navigation.views;
  _WorkspaceView get viewMemory =>
      _views.putIfAbsent(project, _WorkspaceView.new);
  Set<String> get expandedJobs => viewMemory.expanded;
  bool locationChecked = false;
  final coordinator = WorkspaceController();
  int get generation => coordinator.generation;
  set generation(int value) => coordinator.generation = value;
  int get tab => navigation.page.index;
  bool loading = false, busy = false;
  List<String> get errors => coordinator.messages;
  bool dashboardReady = false;
  late final sharing = SharingController(
    open: openAgent,
    store: Platform.isMacOS && !api.demo && api is! PlatformCloud
        ? _DeviceSharingStore(api.user)
        : null,
    changed: () => updateHome(() {}),
  );
  AgentServer? get agent => sharing.server;
  bool get starting => sharing.busy;
  String get agentLabel => agent == null
      ? (sharing.paused ? 'MCP paused' : 'MCP off')
      : 'MCP ${agent!.port}';
  late final refreshPolicy = RefreshPolicy(automaticRefresh, demo: api.demo);
  final indexer = JobIndexer();
  late final IndexTransfers transfers;
  late final ScanAutomation automation;
  late final rescans = StorageRescans(demo: api.demo);
  _DrivesState? drivePanel;
  @override
  void initState() {
    super.initState();
    transfers = IndexTransfers(
      api,
      (id) => mounted && workspaceNames.containsKey(id),
    );
    transfers.activated = (id, drive) {
      final panel = drivePanel;
      if (panel != null &&
          panel.active &&
          panel.scope == id &&
          panel.mode == 0 &&
          (panel.path == drive || panel.path.startsWith('$drive/'))) {
        unawaited(panel.updateFromCache(panel.path));
      }
    };
    indexer.onPublication = (id, drive, data) {
      _views[id]?.drives.incompatible.remove(drive);
      unawaited(transfers.drive(id, drive).observe(data));
    };
    automation = ScanAutomation(
      api,
      (id) => mounted && workspaceNames.containsKey(id),
      () => indexer.running || rescans.running,
      runScheduled,
    );
    final preferences = restoreDetail();
    final notifications = api.demo ? Future<void>.value() : alerts.restore();
    final startup = initializeSharing();
    if (widget.automaticGuides) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.wait([startup, notifications, preferences]);
        if (mounted) await onboard();
      });
    }
    unawaited(refreshPolicy.restore(syncAutomatic));
    api.onStorageChange = storageChanged;
    unawaited(rescans.settings.ready);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && rescans.running) {
      unawaited(rescans.checkpoint());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    api.onStorageChange = null;
    automation.dispose();
    transfers.dispose();
    indexer.dispose();
    rescans.dispose();
    liveRefresh.dispose();
    alerts.dispose();
    board.dispose();
    localSearch.dispose();
    localFocus.dispose();
    sharing.dispose();
    refreshPolicy.dispose();
    super.dispose();
  }

  Future<void> load({bool quiet = false, Set<Feed>? only}) => coordinator.run(
    (
      api: api,
      user: api.user,
      project: project,
      page: navigation.page,
      section: section,
      global: globalJobs,
    ),
    quiet: quiet,
    loading: loading,
    fetch: () => _loadWorkspace(quiet: quiet, only: only),
  );

  List<Json> queue = [], ips = [];
  _MemberFilter memberFilter = _MemberFilter.all;

  bool failed(WorkspaceSource source) =>
      coordinator.failures.containsKey(source);
  JobConnections connectionsFor(Json j) => JobConnections(
    j,
    ips,
    unavailable: failed(WorkspaceSource.addresses)
        ? 'Lookup failed'
        : loading && ips.isEmpty
        ? 'Checking…'
        : null,
  );

  final fileClipboard = _FileClipboard();
  bool allJobs = false;
  bool get globalJobs => allJobs && tab == 1 && section <= 1;
  final activeJobs = ActiveJobsController();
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
  Widget dashboardInbox() =>
      _InboxLinks(this, key: ValueKey((api, project, board.checked)));
  final board = _Board();
  final localSearch = TextEditingController();
  final localFocus = FocusNode();
  void routeNotification(Json item) => unawaited(openNotification(item));

  void updateHome(VoidCallback update) => setState(update);
  void goSpace(String? id, String label, int dest) =>
      selectWorkspace(id, label, WorkspacePage.values[dest]);
  void navigate(int dest) => selectPage(WorkspacePage.values[dest]);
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
  Widget workspacePage(bool wide, bool admin) {
    final q = localSearch.text.trim().toLowerCase();
    if (tab != 0) return sectionContent(wide, q, admin);
    return ListView(
      key: PageStorageKey((project, tab)),
      padding: EdgeInsets.all(wide ? 22 : 12),
      children: [
        if (errors.isNotEmpty) feedNotice(),
        if (tab == 0) workspaceOverview(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => homeLayout();
}
