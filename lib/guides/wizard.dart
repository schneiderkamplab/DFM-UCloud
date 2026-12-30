import 'package:flutter/material.dart';

import 'catalog.dart';
import 'progress.dart';

typedef GuidePage = (IconData, String, String);
const paths = <Guide, List<GuidePage>>{
  Guide.login: [
    (
      Icons.account_balance_outlined,
      'Choose how to sign in',
      'Use your institution for full account access. If your organization requires Edge, choose it in the sign-in options.',
    ),
    (
      Icons.qr_code_scanner,
      'Or connect individual workspaces',
      'Scan a workspace QR code from a signed-in device or paste a token. Check which workspaces are verified before continuing.',
    ),
  ],
  Guide.ssh: [
    (
      Icons.computer,
      'Start on this device',
      'Generate a key pair, import a private key or receive one from another device. An imported private key also provides its public key.',
    ),
    (
      Icons.cloud_outlined,
      'Match the public key',
      'Under On this device, choose Register on UCloud for the key you want to use. Check the fingerprint before confirming. The private key stays local.',
    ),
    (
      Icons.terminal,
      'Use the matching key',
      'Enable SSH when launching a job. Registration may only take effect for new jobs. Choose the saved key when connecting.',
    ),
  ],
  Guide.pair: [
    (
      Icons.devices,
      'Choose a direction',
      'On the source choose Send. On the destination choose Receive. Keep both devices with you and QR codes out of view of others.',
    ),
    (
      Icons.qr_code_2,
      'Choose what to transfer',
      'For workspace access, select the workspaces and check the expiry. For an SSH key, pair the devices first and keep scanning until the transfer finishes.',
    ),
  ],
  Guide.transfer: [
    (
      Icons.check_box_outlined,
      'Select the source',
      'In Drives, open a folder, use Actions → Select on the first item, then select any others. Choose Guided transfer.',
    ),
    (
      Icons.drive_file_move_outline,
      'Choose a destination',
      'Copy or move within a provider. To copy across providers, select folders only. Use Browse folders in to change the destination workspace.',
    ),
    (
      Icons.fact_check_outlined,
      'Review each conflict',
      'Check the destination, permissions and matching names. Review both workspaces and paths before confirming.',
    ),
  ],
  Guide.launch: [
    (
      Icons.workspaces_outline,
      'Check the workspace',
      'Check the project at the top of Jobs. Its allocation pays for the run. Select an application and version.',
    ),
    (
      Icons.memory,
      'Size the job',
      'Choose a provider, machine and runtime. Attach the folders you need and enable SSH if you plan to use a terminal.',
    ),
    (
      Icons.fact_check_outlined,
      'Review before submitting',
      'Check the workspace, cost, duration and folder permissions. You can leave the editor without starting a job.',
    ),
  ],
  Guide.connect: [
    (
      Icons.dns_outlined,
      'Find a running job',
      'In Jobs, select Running and open Details. Connection options depend on what was enabled at launch.',
    ),
    (
      Icons.terminal,
      'Choose SSH or Web',
      'Web opens the application interface. For SSH, select a terminal and a matching key. Enable tmux to reconnect to a persistent session.',
    ),
    (
      Icons.verified_user_outlined,
      'Check the destination',
      'Verify the host fingerprint independently before accepting it. Choose an existing tmux session or enter a name to start a new one.',
    ),
  ],
  Guide.notifications: [
    (
      Icons.notifications_active_outlined,
      'Allow system alerts',
      'Enable system alerts in Preferences and accept the device permission prompt. If blocked, allow notifications in system settings.',
    ),
    (
      Icons.inbox_outlined,
      'Choose events',
      'Review event preferences. Keep UCloud open for live alerts. Check Inbox for earlier notices and Rules for your own thresholds.',
    ),
  ],
  Guide.alerts: [
    (
      Icons.monitor_heart_outlined,
      'Choose a signal',
      'Open Rules and add a rule. Choose a workspace and metric, such as remaining job time or storage.',
    ),
    (
      Icons.tune,
      'Set the threshold',
      'Pick a percentage or an absolute amount and check the units. Save the rule. Enable system alerts under Preferences for desktop or phone notifications while the app runs.',
    ),
  ],
  Guide.apply: [
    (
      Icons.domain_outlined,
      'Choose a recipient',
      'Check the active workspace. For an existing project you need the appropriate project role. Choose a grant provider and request period.',
    ),
    (
      Icons.edit_note,
      'Explain the request',
      'Choose resource types and amounts. Answer the provider’s questions and explain how you estimated the amounts.',
    ),
    (
      Icons.fact_check_outlined,
      'Review the application',
      'Confirm the recipient, dates and units. Review every field before submitting. Track progress under Grant applications.',
    ),
  ],
  Guide.renew: [
    (
      Icons.history,
      'Review previous usage',
      'Select the project with the expiring allocation. Check Usage and the original grant before preparing a renewal.',
    ),
    (
      Icons.date_range,
      'Plan the next period',
      'Choose the original application, then select its funding periods. Pick a suggested start date or choose your own. Review the amounts and update your answers in the draft before sending.',
    ),
  ],
  Guide.model: [
    (
      Icons.devices,
      'Choose where to run',
      'Download a model for on-device use, choose a supported system model or configure an OpenAI-compatible endpoint. Check storage before downloading.',
    ),
    (
      Icons.security,
      'Review what is shared',
      'For remote models, messages and tool results go to the configured endpoint. Check its address and model, save the configuration and open Assistant. Configure MCP separately for tools.',
    ),
  ],
  Guide.agent: [
    (
      Icons.workspaces_outline,
      'Limit access',
      'Choose only the workspaces and tools you need. Start with read-only permissions. Review the expiry before enabling access.',
    ),
    (
      Icons.policy_outlined,
      'Keep confirmations on',
      'Keep approval prompts for changes and check the workspace before approving. Never share the access key in chat. Check Activity and turn access off when finished.',
    ),
  ],
};
const destinations = {
  Guide.login: 'Workspace tokens',
  Guide.ssh: 'Open SSH keys',
  Guide.pair: 'Send',
  Guide.transfer: 'Open Drives',
  Guide.launch: 'Start app',
  Guide.connect: 'Open Jobs',
  Guide.notifications: 'Open preferences',
  Guide.alerts: 'Open rules',
  Guide.apply: 'Apply for resources',
  Guide.renew: 'Prepare renewal',
  Guide.model: 'Model settings',
  Guide.agent: 'Open Agent access',
};

Future<String?> guideCard(
  BuildContext context,
  Guide g,
  GuidePage page,
  Map<String, String> actions, {
  int? step,
  int? total,
  String? heading,
  Widget? extra,
}) => showDialog<String>(
  context: context,
  builder: (c) {
    final scheme = Theme.of(c).colorScheme;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      content: SizedBox(
        width: 390,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading ?? g.title,
              style: Theme.of(c).textTheme.labelLarge
                  ?.copyWith(color: scheme.primary),
            ),
            if (step != null && total != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (step + 1) / total,
                semanticsLabel: 'Step ${step + 1} of $total',
              ),
            ],
            Container(
              margin: const EdgeInsets.symmetric(vertical: 16),
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  colors: [scheme.primaryContainer, scheme.tertiaryContainer],
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: scheme.surface,
                      child: Icon(g.icon, color: scheme.primary),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Icon(
                        Icons.trending_flat,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: scheme.surface,
                      child: Icon(page.$1, size: 34, color: scheme.tertiary),
                    ),
                  ],
                ),
              ),
            ),
            Text(page.$2, style: Theme.of(c).textTheme.headlineSmall),
            const SizedBox(height: 10),
            Text(page.$3, style: const TextStyle(height: 1.45)),
            const SizedBox(height: 18),
            ?extra,
            for (final entry in actions.entries)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: entry.key == actions.keys.first
                    ? FilledButton(
                        onPressed: () => Navigator.pop(c, entry.key),
                        child: Text(entry.value),
                      )
                    : OutlinedButton(
                        onPressed: () => Navigator.pop(c, entry.key),
                        child: Text(entry.value),
                      ),
              ),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(c, 'later'),
                  child: const Text('Remind me later'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, 'dismissed'),
                  child: const Text("Don't show again"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  },
);

Future<String?> walkThrough(
  BuildContext context,
  GuideBook book,
  Guide g, {
  Map<String, String>? finish,
}) async {
  await book.load();
  final pages = paths[g]!;
  var i = book.step(g).clamp(0, pages.length - 1);
  while (context.mounted) {
    await book.save(g, 'progress/$i');
    if (!context.mounted) return null;
    final last = i == pages.length - 1;
    final choice = await guideCard(
      context,
      g,
      pages[i],
      {
        if (last)
          ...(finish ??
              {
                'open': destinations[g]!,
                if (g == Guide.pair) 'receive': 'Receive',
              })
        else
          'next': 'Next',
        if (i > 0) 'back': 'Back',
      },
      step: i,
      total: pages.length,
      heading: '${g.title} · ${i + 1} of ${pages.length}',
    );
    if (choice == 'next') {
      i++;
      continue;
    }
    if (choice == 'back') {
      i--;
      continue;
    }
    if (choice == null) return null;
    if (choice == 'later') {
      await book.later(g, i);
      return null;
    }
    if (choice == 'dismissed') {
      await book.save(g, choice);
      return null;
    }
    await book.save(g, 'done');
    return choice;
  }
  return null;
}
