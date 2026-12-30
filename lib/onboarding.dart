part of 'main.dart';

extension _SignInHelp on _EntryState {
  Future<void> checkWelcome(PlatformCloud credentials) async {
    if (!widget.automaticGuides ||
        prompted ||
        stored ||
        readFailed ||
        credentials.storageUnavailable ||
        credentials.connected.isNotEmpty ||
        credentials.issues.contains(TokenIssue.offline)) {
      return;
    }
    prompted = true;
    await welcome();
  }

  Future<void> welcome({bool manual = false}) async {
    await deviceBook.load();
    if (!mounted ||
        waiting ||
        cloud != null ||
        ModalRoute.of(context)?.isCurrent != true ||
        (!manual && !deviceBook.due(Guide.setup))) {
      return;
    }
    final first = !manual && deviceBook.state(Guide.setup).isEmpty;
    if (first) firstDetail = InterfaceDetail.beginner;
    if (!manual) await deviceBook.save(Guide.setup, 'offered');
    if (!mounted) return;
    final choice = await guideCard(
      context,
      Guide.setup,
      (
        Icons.cloud_outlined,
        'Welcome to DFM UCloud',
        'Connect this device, set up optional SSH access and choose notifications. Or explore the guided tour with sample data.',
      ),
      {'start': 'Get started', if (!stored) 'demo': 'Explore offline demo'},
      extra: first ? _FirstDetail((value) => firstDetail = value) : null,
    );
    if (first && firstDetail != null) {
      // Keep the welcome choice across external sign-in or a restart.
      try {
        final prefs = await SharedPreferences.getInstance();
        if (mounted && cloud == null) {
          await prefs.setString(_pendingDetail, firstDetail!.name);
        }
      } catch (_) {
        // The current entry can still pass the selection directly.
      }
    }
    if (!mounted || cloud != null) return;
    if (choice == 'demo') {
      exploreDemo();
      return;
    }
    if (choice == 'later') {
      await deviceBook.later(Guide.setup, 0);
      return;
    }
    if (choice == 'dismissed') {
      await deviceBook.save(Guide.setup, 'dismissed');
      return;
    }
    if (choice != 'start') return;
    final action = await walkThrough(
      context,
      deviceBook,
      Guide.login,
      finish: {
        'browser': stored ? 'Retry saved login' : 'Review browser options',
        if (_canScan) 'scan': 'Scan workspace QR code',
        'token': 'Enter a token',
      },
    );
    if (!mounted || cloud != null) return;
    if (action == null) {
      final state = deviceBook.state(Guide.login);
      if (state == 'dismissed' ||
          state.contains('/') && !state.startsWith('progress/')) {
        await deviceBook.save(Guide.setup, state);
      }
      return;
    }
    if (action == 'browser') {
      if (stored) {
        await restore();
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, rebuild) => AlertDialog(
            scrollable: true,
            title: const Text('Browser sign-in'),
            content: SizedBox(
              width: 400,
              child: _institution(
                beforeStart: () => Navigator.pop(c),
                refresh: () => rebuild(() {}),
              ),
            ),
          ),
        ),
      );
    } else if (action == 'scan' || action == 'token') {
      await connectTokens(scan: action == 'scan', add: true);
    }
  }
}

extension _Setup on _HomeState {
  Future<KeyReadiness> keyStatus() =>
      _keyReadiness(api, project, () => mounted);
  bool get canGuide =>
      mounted &&
      ModalRoute.of(context)?.isCurrent == true &&
      !busy &&
      !starting &&
      !panelBusy;
  bool get needsTokens =>
      api is PlatformCloud && (api as PlatformCloud).issues.isNotEmpty;
  Future<void> onboard({bool manual = false}) async {
    final device = GuideBook(null);
    await Future.wait([guideBook.load(), device.load()]);
    if (!mounted || !canGuide) return;
    if (!manual &&
        !guideBook.due(Guide.setup) &&
        guideBook.state(Guide.setup).contains('/')) {
      return;
    }
    if (!api.demo && (manual || guideBook.due(Guide.setup))) {
      if (!manual &&
          (device.state(Guide.setup) == 'dismissed' ||
              device.state(Guide.setup).contains('/')) &&
          !device.due(Guide.setup)) {
        if (device.state(Guide.setup) == 'dismissed') {
          await guideBook.save(Guide.setup, 'dismissed');
        } else {
          return;
        }
      } else {
        final keys = await keyStatus();
        if (!mounted || !canGuide) return;
        final tasks = guideBook.setupTasks(
          reviewTokens: needsTokens,
          matchingKey: keys == KeyReadiness.ready,
          notifications: alerts.enabled && !alerts.permissionBlocked,
          manual: manual,
        );
        if (tasks.isNotEmpty) {
          await guideBook.save(Guide.setup, 'offered');
          if (!mounted || !canGuide) return;
          final choice = await guideCard(
            context,
            Guide.setup,
            (
              Icons.checklist_rounded,
              'Finish setting up this device',
              '${tasks.map((g) => '•  ${g.title}').join('\n')}\n\nYou can skip any step and return in Help & guides.',
            ),
            {'go': 'Continue', 'skip': 'Skip setup'},
          );
          if (choice == 'go') {
            for (final task in tasks) {
              if (!mounted || !canGuide || !await setupStep(task, keys)) return;
            }
          } else if (choice == 'later') {
            await guideBook.later(Guide.setup, 0);
            return;
          } else if (choice == 'dismissed') {
            await guideBook.save(Guide.setup, 'dismissed');
          } else if (choice == null) {
            return;
          }
        }
        if (guideBook.state(Guide.setup) != 'dismissed') {
          await guideBook.save(Guide.setup, 'done');
        }
        if (mounted && manual && tasks.isEmpty && canGuide) {
          notice(context, 'This device is set up.');
        }
      }
    }
    if (!mounted || !canGuide) return;
    if (!guideBook.due(Guide.discover)) {
      // Only an explicit reminder can resurface a secondary guide at startup.
      final reminder = guideBook.reminder;
      if (!manual && reminder != null) {
        unawaited(
          guideBook.save(reminder, 'progress/${guideBook.step(reminder)}'),
        );
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Continue ${reminder.title}?'),
            action: SnackBarAction(
              label: 'Resume',
              onPressed: () {
                if (mounted) runGuide(reminder);
              },
            ),
          ),
        );
      }
      return;
    }
    final resume = guideBook.step(Guide.discover);
    await guideBook.save(
      Guide.discover,
      resume == 0 ? 'offered' : 'progress/$resume',
    );
    if (!mounted || !canGuide) return;
    final choice = await guideCard(
      context,
      Guide.discover,
      (
        Icons.touch_app_outlined,
        'Take a quick tour?',
        'Follow the spotlight to explore workspaces, Jobs, Drives and more. You can pause and return from Help & guides.',
      ),
      {'go': resume == 0 ? 'Start tour' : 'Resume tour'},
    );
    if (choice == 'later') {
      await guideBook.later(Guide.discover, guideBook.step(Guide.discover));
    } else if (choice == 'dismissed') {
      await guideBook.save(Guide.discover, 'dismissed');
    } else if (choice == 'go' && canGuide) {
      await runGuide(Guide.discover);
    }
  }

  Future<bool> setupStep(Guide g, KeyReadiness keys) async {
    while (mounted && canGuide) {
      final unknown = keys == KeyReadiness.unknown;
      final page = switch (g) {
        Guide.login => (
          Icons.cloud_sync_outlined,
          'Some workspaces need attention',
          'Review expired or unverified access in API tokens. Other verified workspaces are still available.',
        ),
        Guide.ssh => (
          Icons.key_outlined,
          keys.label,
          switch (keys) {
            KeyReadiness.unknown => 'Check connectivity and secure storage, then retry. Existing keys may still be available.',
            KeyReadiness.remote => 'Select your device key and register its public key. Check the fingerprint before confirming.',
            KeyReadiness.local => 'Import or receive the matching private key, or generate a new pair and register its public key.',
            KeyReadiness.mismatch => 'Compare fingerprints. Register this device’s public key or import a key matching an existing registration.',
            _ => 'Generate, import or receive a key under On this device. Register its public key on UCloud. Return here to check the match.',
          },
        ),
        _ => (
          Icons.notifications_outlined,
          'Get notified while UCloud is open',
          alerts.permissionBlocked
              ? 'Allow notifications in system settings and retry.'
              : 'Receive job and account events on this device. Customize your preferences later in Settings.',
        ),
      };
      if (!mounted) return false;
      final choice = await guideCard(context, g, page, {
        if (g == Guide.ssh && unknown) 'retry': 'Check again',
        'do': switch (g) {
          Guide.ssh => 'Open SSH keys',
          Guide.login => 'Review access',
          _ => 'Enable system alerts',
        },
        'skip': 'Skip this step',
      }, heading: 'Getting started · ${g.title}');
      if (!mounted || !canGuide || choice == null) return false;
      if (choice == 'later') {
        await guideBook.later(Guide.setup, 0);
        return false;
      }
      if (choice != 'do' && choice != 'retry') {
        await guideBook.save(g, choice == 'skip' ? 'skipped' : 'dismissed');
        return true;
      }
      if (g == Guide.ssh) {
        if (choice == 'do') {
          await Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => KeyManager(api, project, title)),
          );
        }
        if (!mounted) return false;
        keys = await keyStatus();
        if (keys != KeyReadiness.ready) continue;
      } else if (g == Guide.login) {
        localTokens();
        await guideBook.save(g, 'offered');
        await guideBook.save(Guide.setup, '');
        return false;
      } else {
        if (!alerts.busy) await alerts.toggle(true);
        if (!alerts.enabled || alerts.permissionBlocked) {
          if (mounted && canGuide) notice(context, alerts.status);
          continue;
        }
      }
      await guideBook.save(g, 'done');
      return true;
    }
    return false;
  }
}

Future<KeyReadiness> _keyReadiness(
  Cloud api,
  String? project,
  bool Function() active,
) async {
  if (api.demo) return KeyReadiness.unknown;
  try {
    final owner = api.user;
    final local = await KeyRing(owner).list();
    if (!active() || api.user != owner) return KeyReadiness.unknown;
    final cloud = await registeredKeys(
      api,
      project,
    ).timeout(const Duration(seconds: 12));
    return KeyReadiness.compare(
      local.map((k) => k.public),
      cloud.map((e) => e['specification']['key'] as String),
    );
  } catch (_) {
    return KeyReadiness.unknown;
  }
}
