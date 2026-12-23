import 'ssh/key_manager.dart';
import 'apple_transport.dart';
import 'status.dart';
import 'alerts.dart';
import 'token_qr.dart';
import 'connect_device.dart';
import 'project_data.dart';
import 'browser_login.dart';

import 'package:url_launcher/url_launcher.dart';

import 'availability.dart';
import 'draft.dart';
import 'connections.dart';
import 'terminal.dart';
import 'allocation.dart';

import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;

import 'cloud.dart';
import 'agent.dart';

import 'package:flutter/services.dart';

part 'token_login.dart';
part 'job.dart';
part 'past_jobs.dart';
part 'telemetry.dart';
part 'stop_job.dart';
part 'dashboard.dart';
part 'configuration.dart';
part 'sharing.dart';

const navy = Color(0xff122841),
    sea = Color(0xff007666),
    mist = Color(0xfff6f7fa);
void main() => runApp(const UCloud());
void notice(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
Future<bool> confirm(BuildContext c, String title, String description) async =>
    await showDialog<bool>(
      context: c,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(description)),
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
Widget heading(String text) => Padding(
  padding: const EdgeInsets.only(top: 22, bottom: 12),
  child: Text(
    text,
    style: const TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 19,
      color: navy,
    ),
  ),
);
Widget panel(Widget child) => Container(
  decoration: BoxDecoration(
    color: Colors.white,
    border: Border.all(color: const Color(0xffdee6ef)),
    borderRadius: BorderRadius.circular(11),
  ),
  clipBehavior: Clip.antiAlias,
  child: Material(color: Colors.transparent, child: child),
);

class UCloud extends StatelessWidget {
  const UCloud({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'UCloud',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: blue,
        primary: blue,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: mist,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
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
      visualDensity: VisualDensity.compact,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          minimumSize: const Size(44, 42),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        titleTextStyle: strong,
        subtitleTextStyle: TextStyle(color: muted, fontSize: 13),
      ),

      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Color(0xffc7d0de)),
        ),
        filled: true,
        fillColor: Colors.white,
      ),
    ),
    home: const Entry(),
  );
}

class Entry extends StatefulWidget {
  const Entry({super.key});
  @override
  State<Entry> createState() => _EntryState();
}

class _EntryState extends State<Entry> {
  Cloud? cloud;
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
        error = 'Could not clear secure storage. Open Connect workspaces and forget saved tokens.';
      }
    }
    if (stored || explicitRemoval) await forget();
    if (mounted) setState(() => restoring = false);
  }

  bool useEdge = false;

  Future<void> connectTokens({bool openEdge = false}) async {
    final previous = cloud;
    final session = await Navigator.push<PlatformCloud>(
      context,
      MaterialPageRoute(
        builder: (_) => TokenLogin(
          current: previous is PlatformCloud ? previous : null,
          switching: previous != null,
          openEdge: openEdge,
        ),
      ),
    );
    if (session == null) return;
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
    if (cloud != null) {
      return Home(
        cloud!,
        signOut,
        key: ObjectKey(cloud),
        connectTokens: connectTokens,
      );
    }
    if (restoring) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      backgroundColor: mist,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 432),
            child: panel(
              Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(Icons.cloud_rounded, size: 52, color: blue),
                    ),
                    const Text(
                      'UCloud',
                      style: TextStyle(
                        fontSize: 40,
                        letterSpacing: -1.6,
                        fontWeight: FontWeight.bold,
                        color: navy,
                      ),
                    ),
                    const Text(
                      'SDU  ·  Research computing',
                      style: TextStyle(fontSize: 16, color: sea),
                    ),
                    const SizedBox(height: 32),
                    const Text(
                      'Use your institutional account at cloud.sdu.dk. Complete WAYF and verification in the sign-in window.',
                    ),
                    const SizedBox(height: 20),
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
                      OutlinedButton.icon(
                        icon: const Icon(Icons.key),
                        label: const Text('Connect with API tokens'),
                        onPressed: connectTokens,
                      ),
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
                      if (!stored) ...[
                        if (registration != null) ...[
                          if (Platform.isIOS)
                            FilledButton.icon(
                              onPressed: () =>
                                  start(external: true, edge: true),
                              icon: const Icon(Icons.open_in_new),
                              label: const Text('Sign in with Microsoft Edge'),
                            ),
                          FilledButton.icon(
                            onPressed: () => start(external: true),
                            icon: const Icon(Icons.open_in_browser),
                            label: const Text('Sign in with system browser'),
                          ),
                          const Text(
                            'Browser sign-in lasts for this app session.',
                            style: small,
                          ),
                          const Divider(),
                        ],
                        if (registration == null &&
                            defaultTargetPlatform == TargetPlatform.iOS)
                          DropdownButtonFormField<bool>(
                            initialValue: useEdge,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Sign-in browser',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: false,
                                child: Text('In-app browser'),
                              ),
                              DropdownMenuItem(
                                value: true,
                                child: Text('Microsoft Edge'),
                              ),
                            ],
                            onChanged: (v) =>
                                setState(() => useEdge = v ?? false),
                          ),
                        if (useEdge)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'Sign in to UCloud in Edge, create a workspace API token, then return here to enter it. Edge cannot share your browser session with this app.',
                              style: small,
                            ),
                          )
                        else
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Keep me signed in'),
                            subtitle: const Text(
                              'Store the session on this device until sign-out or expiry.',
                            ),
                            value: keep,
                            onChanged: readFailed
                                ? null
                                : (v) => setState(() => keep = v ?? false),
                          ),
                        FilledButton.icon(
                          onPressed: useEdge
                              ? () => connectTokens(openEdge: true)
                              : () => start(),
                          icon: const Icon(Icons.arrow_forward),
                          label: Text(
                            registration == null
                                ? 'Sign in to UCloud'
                                : 'Use in-app sign-in',
                          ),
                        ),
                      ],
                      if (error != null)
                        Text(error!, style: const TextStyle(color: Colors.red)),
                      const Divider(height: 32),
                      OutlinedButton(
                        onPressed: stored
                            ? null
                            : () => setState(() => cloud = Preview()),
                        child: const Text('Explore offline demo'),
                      ),
                    ],
                    const SizedBox(height: 12),
                    const Text(
                      'Your institutional password and MFA codes are never saved by the client.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Home extends StatefulWidget {
  final Cloud api;
  final VoidCallback logout;
  final VoidCallback? connectTokens;
  const Home(this.api, this.logout, {super.key, this.connectTokens});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Cloud get api => widget.api;
  late final alerts = DeviceAlerts(api);
  String? project;
  String title = 'My workspace';
  List<Json> projects = [], jobs = [], wallets = [];
  Json status = {};
  int get workspaceCount => projects.length + (api.personalAvailable ? 1 : 0);
  int generation = 0, tab = 3;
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
      );
    }
  }

  Future<void> startSharing(
    bool details,
    bool launches,
    Duration? lifetime,
    Map<String, String> selected, {
    required bool stops,
    SavedSharing? resume,
  }) async {
    final initial = selected.keys.first;
    final data = ProjectData(api, selected, details);
    starting = true;
    try {
      late final AgentServer server;
      final router = AgentProjects(
        selected,
        read: data.read,
        availability: data.availability,
        machines: data.machines,
        create: (id) {
          final scope = projectScope(id);
          bool active() =>
              mounted &&
              agent == server &&
              server.active &&
              selected.containsKey(id);
          Future<String?>? open(JobRequest request) {
            if (!active() ||
                loading ||
                busy ||
                ModalRoute.of(context)?.isCurrent != true) {
              return null;
            }
            final stopping = request.tool == AgentJobs.stop;
            final review = stopping
                ? reviewStop(
                    context,
                    api,
                    scope,
                    '${selected[id]} · $id',
                    request.arguments['jobId'],
                    authorized: active,
                    request: request,
                  )
                : Navigator.push<String>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Launch(
                        api,
                        scope,
                        '${selected[id]} · $id',
                        sourceId: request.arguments['jobId'],
                        proposal: request,
                        authorized: active,
                      ),
                    ),
                  );
            return review.then((jobId) {
              if (mounted && jobId != null) {
                board.checked = null;
                notice(
                  context,
                  stopping
                      ? 'Stop submitted for job $jobId in ${selected[id]}'
                      : 'Submitted job $jobId in ${selected[id]}',
                );
                if (project == scope || tab == 3) load();
              }
              return jobId;
            });
          }

          return AgentJobs(
            details: details,
            open: launches ? open : null,
            stopReview: stops ? open : null,
            catalogVisible: true,
          );
        },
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

  Future<void> agentSettings() async {
    if (starting) return;
    if (paused) {
      final stop = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('MCP paused'),
          content: Text(
            restoreFailed
                ? 'Keychain could not be read. You can remove the saved grant.'
                : 'Sharing is saved for ${saved!.selection.values.join(", ")}. Check access or retry. Stop access to delete the saved key.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Stop access'),
            ),
            if (saved != null)
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Retry'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Done'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (stop == true) {
        await stopSharing();
      } else if (stop == false) {
        await load();
      }
      return;
    }
    if (agent == null) {
      final scope = project;
      final choice = await showDialog<SharingChoice>(
        context: context,
        builder: (_) => SharingOptions(
          title,
          api.demo,
          current: scope ?? personalId,
          choices: {
            if (api.personalAvailable) personalId: 'My workspace',
            for (final p in projects) p['id']: p['specification']['title'],
          },
        ),
      );
      if (choice == null || !mounted || scope != project) return;
      await startSharing(
        choice.details,
        choice.launches,
        choice.lifetime,
        choice.workspaces,
        stops: choice.stops,
      );
    }
    if (!mounted || agent == null) return;
    final server = agent!;
    final end = server.expires;
    final shared = server.projects!.allowed.values.join(', ');

    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          server.access?.open == null && server.access?.stopReview == null
              ? 'Local MCP • Read only'
              : 'Local MCP • Job review',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                end == null
                    ? '$shared • Until you turn it off'
                    : '$shared • Expires ${MaterialLocalizations.of(c).formatShortDate(end)} at ${TimeOfDay.fromDateTime(end).format(c)}',
              ),
              const SizedBox(height: 12),
              if (server.access?.details == true)
                const Text('Job details and connections shared'),
              if (server.access?.stopReview != null)
                const Text('Stop requests require your confirmation'),
              if (server.access?.open != null)
                const Text(
                  'Start and clone requests require your confirmation',
                ),
              Text('MCP port ${server.port} • Streamable HTTP'),
              SelectableText(server.url),
              const SizedBox(height: 12),
              const Text(
                'Use the MCP key as a bearer token in a trusted local client. Keep it out of chat and configuration files. Copying places it on your system clipboard.',
              ),
              TextButton.icon(
                icon: const Icon(Icons.copy),
                label: const Text('Copy MCP key'),
                onPressed: () async {
                  if (!server.active) {
                    Navigator.pop(c);
                    return;
                  }
                  await Clipboard.setData(ClipboardData(text: server.token));
                  if (c.mounted && mounted) {
                    Navigator.pop(c);
                    notice(context, 'MCP key copied');
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              unawaited(stopSharing());
              Navigator.pop(c);
            },
            child: const Text('Stop access'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Timer? timer;
  @override
  void initState() {
    super.initState();
    if (!api.demo) unawaited(alerts.restore());
    project = api.initialProject;
    projects = api.tokenProjects ?? [];
    if (project != null) title = projects.first['specification']['title'];
    initializeSharing();
    timer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (!loading && !busy && ModalRoute.of(context)?.isCurrent == true) {
        if (tab != 3 ||
            board.checked == null ||
            DateTime.now().difference(board.checked!).inSeconds >= 120) {
          load(quiet: true);
        }
      }
    });
  }

  @override
  void dispose() {
    if (!api.demo) alerts.dispose();
    board.dispose();
    localSearch.dispose();
    localFocus.dispose();
    revoke();
    timer?.cancel();
    super.dispose();
  }

  Future<void> load({bool quiet = false}) async {
    final ticket = ++generation, p = project;
    setState(() {
      loading = true;
      if (tab == 3) board.done = 0;
      errors = [];
      if (!quiet) {
        dashboardReady = false;
        queue = [];
        ips = [];
        jobs = [];
        wallets = [];
        status = {};
      }
    });
    if (tab == 3) {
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
        if (mounted && ticket == generation) setState(() => save(data));
      } catch (e) {
        if (mounted && ticket == generation) {
          setState(() {
            errors.add('$section • ${message(e)}');
            dashboardReady = false;
            switch (section) {
              case 'Projects':
                projects = [];
              case 'Members':
                status = {};
              case 'Allocations':
                wallets = [];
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
      run(
        'Public IPs',
        api.list('networkips/browse', project: p),
        (v) => ips = v,
      ),
      run('Projects', api.workspaceProjects(), (v) => projects = v),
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
      ),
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
      run(
        'Allocations',
        api.list('accounting/v2/browseWallets', project: p),
        (v) => wallets = v,
      ),
      if (p != null)
        run(
          'Members',
          api.request(
            'projects/v2/retrieve',
            project: p,
            query: {'id': p, 'includeMembers': 'true'},
          ),
          (v) => status = v['status'],
        ),
    ]);
    if (mounted && ticket == generation) {
      setState(() {
        loading = false;
        dashboardReady = errors.every((e) => e.startsWith('Public IPs •'));
      });
      await resumeSharing();
    }
  }

  List<Json> queue = [], ips = [];
  Future<void> member(String action, String name) async {
    if (busy || project == null || name.isEmpty) return;
    final invite = action == 'Invite', remove = action == 'Remove';
    if (!await confirm(
      context,
      '$action • $name',
      'Apply this membership change in $title?',
    )) {
      return;
    }
    setState(() => busy = true);
    try {
      await api.bulk(
        'projects/v2/${invite
            ? 'invites'
            : remove
            ? 'deleteMember'
            : 'changeRole'}',
        project,
        invite
            ? {'recipient': name}
            : {'username': name, if (!remove) 'role': action},
      );
      if (mounted) {
        notice(context, invite ? 'Invitation submitted' : 'Membership updated');
        await load();
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> invite() async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Invite member'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(labelText: 'UCloud username'),
          onChanged: (v) => name = v.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, name),
            child: const Text('Review'),
          ),
        ],
      ),
    );
    if (result != null && mounted) member('Invite', result);
  }

  Widget allocationTile(Json wallet) {
    final a = Allocation.from(wallet);
    final ratio = a.fraction;
    final color = ratio != null && ratio >= 1 ? Colors.deepOrange : sea;
    final category = wallet['paysFor'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                "${category['name']}  ·  ${category['provider']}",
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text(a.description),
            ],
          ),
          if (ratio != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(6),
                    color: color,
                    value: ratio.clamp(0, 1),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${Allocation.format(ratio * 100)}% used',
                  style: TextStyle(color: color, fontSize: 12),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool failed(String section) => errors.any((e) => e.startsWith('$section •'));
  String count(String section, int n) => failed(section)
      ? '—'
      : loading && !dashboardReady
      ? '…'
      : '$n';

  Widget jobTile(Json j) {
    final spec = j['specification'],
        running = j['status']['state'] == 'RUNNING';

    final depth = running
        ? null
        : QueueDepth.count(
            queue,
            queuedMachine(j),
            spec['replicas'],
            current: j,
          );
    final info = JobConnections(
      j,
      ips,
      unavailable: failed('Public IPs')
          ? 'Lookup failed'
          : loading && ips.isEmpty
          ? 'Checking…'
          : null,
    );
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: running ? const Color(0xffdcf6ec) : mist,
        child: Icon(
          running ? Icons.play_arrow : Icons.schedule,
          color: running ? sea : navy,
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              jobName(j),
              style: strong,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text("#${j['id']}", style: small),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "${spec['application']['name']}  ·  ${spec['product']?['id'] ?? ''}  ·  ${running ? 'Running' : 'Queued'}",
          ),
          if (!running) Text(queuedHardware(j)),
          if (depth != null)
            Text(
              'Visible in this workspace · ${depth.summary(spec['replicas'], existing: true)}',
            ),
          if (running && remaining(j).isNotEmpty)
            Text(remaining(j), style: small),
          if (running) ...[
            const SizedBox(height: 5),
            Wrap(
              spacing: 16,
              runSpacing: 3,
              children: [
                for (final f in info.fields.entries.where(
                  (e) =>
                      e.value != 'None reported' &&
                      e.value != 'Not reported' &&
                      !e.key.startsWith('Firewall'),
                ))
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${f.key}  ',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: navy,
                          ),
                        ),
                        TextSpan(text: f.value),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      trailing: running && MediaQuery.sizeOf(context).width >= 660
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.copy_all_outlined, size: 18),
                  label: const Text('Clone'),
                  onPressed: () async {
                    final result = await cloneJob(
                      context,
                      api,
                      project,
                      title,
                      j,
                    );
                    if (mounted && result != null) {
                      board.checked = null;
                      load();
                    }
                  },
                ),
                const Icon(Icons.chevron_right, size: 18),
              ],
            )
          : running
          ? IconButton(
              tooltip: 'Clone',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () async {
                final result = await cloneJob(context, api, project, title, j);
                if (mounted && result != null) {
                  board.checked = null;
                  load();
                }
              },
            )
          : const Icon(Icons.chevron_right),
      onTap: () => openRun(project, title, j, info),
    );
  }

  String? jobFilter;
  int historyRefresh = 0;
  void refreshWorkspace() {
    if (loading || busy) return;
    if (jobFilter == 'Past') historyRefresh++;
    load(quiet: true);
  }

  final board = _Board();
  final localSearch = TextEditingController();
  final localFocus = FocusNode();
  void updateHome(VoidCallback update) => setState(update);
  Future<void> openRun(
    String? scope,
    String label,
    Json job,
    JobConnections info,
  ) async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => JobView(api, scope, job, info, label)),
    );
    if (created == true) board.checked = null;
    if (mounted &&
        (!loading || created == true) &&
        (tab != 3 ||
            board.checked == null ||
            DateTime.now().difference(board.checked!).inSeconds > 45)) {
      load(quiet: true);
    }
  }

  void goSpace(String? id, String label, int dest) {
    if (busy || starting) return;
    final changed = project != id || tab == 3;
    setState(() {
      project = id;
      title = label;
      tab = dest;
      jobFilter = null;
      localSearch.clear();
    });
    if (changed) load();
  }

  void navigate(int dest) {
    if (busy || starting || dest == tab) return;
    if (dest != 3) {
      goSpace(project, title, dest);
      return;
    }
    setState(() {
      tab = 3;
      jobFilter = null;
      localSearch.clear();
    });
    if (loading ||
        board.spaces.length != workspaceCount ||
        projects.any((p) => !board.spaces.containsKey(p['id'])) ||
        board.checked == null ||
        DateTime.now().difference(board.checked!).inSeconds > 45 ||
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
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          suffixIcon: c.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.cancel, size: 16),
                  onPressed: () => setState(c.clear),
                ),
          suffixIconConstraints: const BoxConstraints(maxHeight: 32),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: line),
          ),
        ),
      );
  Future<void> startApp() async {
    if (busy) return;
    final id = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => Launch(api, project, title)),
    );
    if (mounted && id != null) {
      board.checked = null;
      notice(context, 'Submitted job $id');
      setState(() {
        tab = 1;
        jobFilter = null;
        localSearch.clear();
      });
      load();
    }
  }

  Widget workspacePage(bool wide, bool admin) {
    final q = localSearch.text.trim().toLowerCase();
    final past = tab == 1 && jobFilter == 'Past';
    final filtered = [
      if (!past && jobFilter != 'Queued') ...jobs,
      if (!past && jobFilter != 'Running') ...queue,
    ].where((job) => _jobMatches(job, q)).toList();
    final people = rows(status['members'])
        .where((p) => "${p['username']} ${p['role']}".toLowerCase().contains(q))
        .toList();
    final balances =
        wallets
            .where(
              (w) => "${w['paysFor']['name']} ${w['paysFor']['provider']}"
                  .toLowerCase()
                  .contains(q),
            )
            .toList()
          ..sort(
            (a, b) => (Allocation.from(b).fraction ?? -1).compareTo(
              Allocation.from(a).fraction ?? -1,
            ),
          );
    return ListView(
      key: PageStorageKey((project, tab)),
      padding: EdgeInsets.all(wide ? 22 : 12),
      children: [
        for (final e in errors) Text(e, style: const TextStyle(color: amber)),
        if (tab != 0) ...[
          searchBox(localSearch, localFocus, switch (tab) {
            1 => 'Find job, application, machine or ID',
            2 => 'Find member or role',
            _ => 'Find resource or provider',
          }),
          const SizedBox(height: 14),
        ],
        if (tab == 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 6,
              children: [
                for (final f in ['All', 'Running', 'Queued', 'Past'])
                  ChoiceChip(
                    label: Text(f),
                    selected: (jobFilter ?? 'All') == f,
                    showCheckmark: false,
                    onSelected: (_) =>
                        setState(() => jobFilter = f == 'All' ? null : f),
                  ),
              ],
            ),
          ),
        if (tab == 0)
          panel(
            Row(
              children: [
                for (final item in [
                  ('Running', 'Jobs', jobs.length, 1),
                  ('Queued', 'Queue', queue.length, 1),
                  ('Allocations', 'Allocations', wallets.length, 4),
                ])
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        navigate(item.$4);
                        if (item.$4 == 1) {
                          setState(() => jobFilter = item.$1);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Column(
                          children: [
                            Text(
                              count(item.$2, item.$3),
                              style: const TextStyle(
                                fontSize: 22,
                                color: blue,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(item.$1, style: small),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (past)
          panel(
            _PastJobs(api, project, title, q, () {
              board.checked = null;
              jobFilter = null;
              localSearch.clear();
              load();
            }, key: ValueKey((project, historyRefresh))),
          )
        else if (tab == 0 || tab == 1) ...[
          if (tab == 0) heading('Active jobs'),
          panel(
            Column(
              children: [
                for (final j in (tab == 0 ? filtered.take(5) : filtered))
                  jobTile(j),
                if (tab == 0 && filtered.length > 5)
                  TextButton(
                    onPressed: () => navigate(1),
                    child: Text('Show all ${filtered.length} jobs'),
                  ),
                if (!loading &&
                    filtered.isEmpty &&
                    !failed('Jobs') &&
                    !failed('Queue'))
                  ListTile(
                    title: Text(
                      q.isEmpty && jobFilter == null
                          ? 'No active jobs to display'
                          : 'No matching jobs',
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (tab == 0 || tab == 4) ...[
          if (tab == 0) heading('Allocation usage'),
          panel(
            Column(
              children: [
                for (final w in (tab == 0 ? balances.take(3) : balances))
                  allocationTile(w),
                if (tab == 0 && balances.length > 3)
                  TextButton(
                    onPressed: () => navigate(4),
                    child: Text('Show all ${balances.length} allocations'),
                  ),
                if (balances.isEmpty && !loading && !failed('Allocations'))
                  const ListTile(title: Text('No allocations to display')),
              ],
            ),
          ),
        ],
        if (tab == 2) ...[
          Text(
            "Your role · ${status['myRole'] ?? '—'}    ${people.length} members",
            style: strong,
          ),
          const SizedBox(height: 12),
          panel(
            Column(
              children: [
                if (people.isEmpty && !loading)
                  const ListTile(title: Text('No members to display')),
                for (final p in people)
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(p['username']),
                    subtitle: Text(p['role']),
                    trailing:
                        admin && p['role'] != 'PI' && p['username'] != api.user
                        ? PopupMenuButton<String>(
                            enabled: !busy,
                            onSelected: (v) => member(v, p['username']),
                            itemBuilder: (_) => [
                              if (p['role'] == 'USER')
                                const PopupMenuItem(
                                  value: 'ADMIN',
                                  child: Text('Make admin'),
                                )
                              else
                                const PopupMenuItem(
                                  value: 'USER',
                                  child: Text('Make member'),
                                ),
                              const PopupMenuItem(
                                value: 'Remove',
                                child: Text(
                                  'Remove',
                                  style: TextStyle(color: Colors.red),
                                ),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final wide = c.maxWidth >= 760;
      final compact = c.maxWidth - (wide ? 206 : 0) < 650;
      final global = tab == 3;
      const tabs = ['Overview', 'Jobs', 'Members', 'Dashboard', 'Allocations'];
      const icons = [
        Icons.home_outlined,
        Icons.terminal,
        Icons.group_outlined,
        Icons.dashboard_outlined,
        Icons.pie_chart_outline,
      ];
      final admin = ['PI', 'ADMIN'].contains(status['myRole']);
      void closeMenu() {
        if (!wide) Navigator.pop(context);
      }

      Widget navItem(int n) => ListTile(
        dense: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        selected: tab == n,
        selectedTileColor: const Color(0xffd7e6fb),
        selectedColor: blue,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        horizontalTitleGap: 8,
        minLeadingWidth: 20,
        leading: Icon(icons[n], size: 18, color: tab == n ? blue : muted),
        title: Text(
          tabs[n],
          style: TextStyle(
            fontSize: 14,
            color: tab == n ? blue : ink,
            fontWeight: tab == n ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        onTap: () {
          closeMenu();
          navigate(n);
        },
      );
      Widget spacePicker() => PopupMenuButton<String>(
        enabled: !busy && !starting,
        tooltip: 'Switch workspace',
        position: PopupMenuPosition.under,
        onSelected: (id) {
          final label = id.isEmpty
              ? 'My workspace'
              : projects
                    .where((p) => p['id'] == id)
                    .firstOrNull?['specification']['title'];
          if (label != null) {
            closeMenu();
            goSpace(
              id.isEmpty ? null : id,
              label,
              global ? 0 : (id.isEmpty && tab == 2 ? 0 : tab),
            );
          }
        },
        itemBuilder: (_) => [
          for (final entry in <String, String>{
            if (api.personalAvailable) '': 'My workspace',
            for (final p in projects) p['id']: p['specification']['title'],
          }.entries)
            CheckedPopupMenuItem(
              value: entry.key,
              checked: entry.key == (project ?? ''),
              child: Text(entry.value),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: strong,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.unfold_more, size: 17, color: muted),
            ],
          ),
        ),
      );
      final nav = Material(
        color: const Color(0xffebeff5),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(10, 18, 10, 12),
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 9, bottom: 22),
              child: Row(
                children: [
                  Icon(Icons.cloud_rounded, size: 29, color: blue),
                  SizedBox(width: 8),
                  Text(
                    'UCloud',
                    style: TextStyle(
                      color: ink,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                    ),
                  ),
                ],
              ),
            ),
            navItem(3),
            const Divider(height: 24),
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Text('Workspace', style: small),
            ),
            spacePicker(),
            for (final n in [0, 1, 4, if (project != null) 2]) navItem(n),
            const Divider(height: 26),
            if (Platform.isMacOS || Platform.isLinux || Platform.isWindows)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: Icon(
                  Icons.hub_outlined,
                  color: agent == null ? muted : sea,
                  size: 18,
                ),
                horizontalTitleGap: 8,
                minLeadingWidth: 20,
                title: const Text('Agent access'),
                subtitle: Text(agentLabel, style: small),
                onTap: () {
                  closeMenu();
                  agentSettings();
                },
              ),
            if (!api.demo) alerts.tile(),
            if (!api.demo && (Platform.isIOS || Platform.isMacOS))
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(
                  Icons.vpn_key_outlined,
                  size: 18,
                  color: muted,
                ),
                horizontalTitleGap: 8,
                minLeadingWidth: 20,
                title: const Text('SSH keys'),
                onTap: busy || starting
                    ? null
                    : () {
                        closeMenu();
                        Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => KeyManager(api, project, title),
                          ),
                        );
                      },
              ),
            if (api.canProvision)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(Icons.qr_code_2, size: 18, color: muted),
                horizontalTitleGap: 8,
                minLeadingWidth: 20,
                title: const Text('Connect another device'),
                onTap: busy || starting
                    ? null
                    : () {
                        closeMenu();
                        Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                ConnectDevice(api: api, initial: project),
                          ),
                        );
                      },
              ),
            if (!api.demo && widget.connectTokens != null)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: const Icon(Icons.key, size: 18, color: muted),
                horizontalTitleGap: 8,
                minLeadingWidth: 20,
                title: const Text('API tokens'),
                onTap: busy || starting
                    ? null
                    : () {
                        closeMenu();
                        widget.connectTokens!();
                      },
              ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
              leading: const Icon(Icons.logout, size: 18, color: muted),
              horizontalTitleGap: 8,
              minLeadingWidth: 20,
              title: const Text('Sign out'),
              subtitle: Text(
                api.user,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
              onTap: busy
                  ? null
                  : () {
                      closeMenu();
                      revoke();
                      widget.logout();
                    },
            ),
          ],
        ),
      );
      final shortcut = Platform.isMacOS;
      return CallbackShortcuts(
        bindings: {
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
            drawer: wide ? null : Drawer(child: SafeArea(child: nav)),
            body: SafeArea(
              child: Row(
                children: [
                  if (wide) SizedBox(width: 206, child: nav),
                  Expanded(
                    child: Column(
                      children: [
                        Material(
                          color: Colors.white,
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
                                          Scaffold.of(ctx).openDrawer(),
                                    ),
                                  ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tabs[tab],
                                        style: TextStyle(
                                          fontSize: wide ? 22 : 17,
                                          color: ink,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -.5,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (!global)
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: small,
                                        ),
                                    ],
                                  ),
                                ),
                                if (api.demo)
                                  const Padding(
                                    padding: EdgeInsets.only(right: 6),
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
                                    (Platform.isMacOS ||
                                        Platform.isLinux ||
                                        Platform.isWindows))
                                  IconButton(
                                    icon: const Icon(
                                      Icons.hub_outlined,
                                      size: 19,
                                    ),
                                    tooltip: 'Agent access · $agentLabel',
                                    onPressed: agentSettings,
                                  ),
                                IconButton(
                                  tooltip: shortcut ? 'Refresh  ⌘R' : 'Refresh',
                                  onPressed: loading || busy
                                      ? null
                                      : refreshWorkspace,
                                  icon: const Icon(Icons.refresh, size: 20),
                                ),
                                if (tab == 2 && admin)
                                  if (c.maxWidth < 520)
                                    IconButton(
                                      icon: const Icon(
                                        Icons.person_add_outlined,
                                      ),
                                      tooltip: 'Invite member',
                                      onPressed: busy ? null : invite,
                                    )
                                  else
                                    FilledButton(
                                      onPressed: busy ? null : invite,
                                      child: const Text('Invite member'),
                                    ),
                                if (tab != 2)
                                  if (c.maxWidth < 520)
                                    IconButton.filled(
                                      icon: const Icon(Icons.add),
                                      tooltip: 'Start app in $title',
                                      onPressed: busy ? null : startApp,
                                    )
                                  else
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: compact ? 150 : 250,
                                      ),
                                      child: Tooltip(
                                        message: 'Start app in $title',
                                        child: FilledButton.icon(
                                          onPressed: busy ? null : startApp,
                                          icon: const Icon(Icons.add, size: 18),
                                          label: Text(
                                            !compact && global
                                                ? 'Start app · $title'
                                                : 'Start app',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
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
                          child: global
                              ? activity(compact)
                              : workspacePage(wide, admin),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
