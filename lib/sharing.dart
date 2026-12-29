part of 'main.dart';

class SharingOptions extends StatefulWidget {
  final String title;
  final bool canSave, internal, canManageAlerts;
  final Map<String, String> choices;
  final String current;
  final SharingChoice? previous;
  final int? page;
  final ValueChanged<SharingChoice>? onEnable;
  const SharingOptions(
    this.title,
    this.canSave, {
    this.choices = const {},
    this.previous,
    this.page,
    this.onEnable,
    this.internal = false,
    this.canManageAlerts = false,
    this.current = personalId,
    super.key,
  });
  @override
  State<SharingOptions> createState() => _SharingOptionsState();
}

typedef SharingChoice = ({
  Duration? lifetime,
  bool notifications,
  bool details,
  bool launches,
  bool stops,
  bool grants,
  bool runtime,
  Set<String> waived,
  Map<String, String> workspaces,
});

class _SharingOptionsState extends State<SharingOptions> {
  late final permitted =
      widget.previous?.workspaces.keys.where(options.containsKey).toSet() ??
      <String>{widget.current};
  Map<String, String> get options => {
    widget.current: widget.title,
    ...widget.choices,
  };
  late bool runtime = widget.previous?.runtime ?? true;
  late bool grants = widget.previous?.grants ?? true;
  final waived = <String>{};
  Future<void> changeReview(String tool, bool review) async {
    if (!review &&
        !await confirm(
          context,
          'Allow without review?',
          '${AgentJobs.actions[tool]} can run immediately in every selected workspace. A mistaken request or instructions hidden in tool data could spend allocation, interrupt work or submit an application. This applies to every client using this access.',
        )) {
      return;
    }
    if (mounted) {
      setState(() {
        if (review) {
          waived.remove(tool);
        } else {
          waived.add(tool);
        }
      });
    }
  }

  void enable(SharingChoice choice) {
    if (widget.onEnable == null) {
      Navigator.pop(context, choice);
    } else {
      widget.onEnable!(choice);
    }
  }

  Widget section(String title, List<Widget> children, {String? trailing}) {
    if (widget.onEnable == null) {
      return _accessCard(title, children, trailing: trailing);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: panel(
        ExpansionTile(
          key: ValueKey(title),
          title: Text(title, style: strong),
          subtitle: trailing == null ? null : Text(trailing),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  int choice = 1440;
  String custom = '90', filter = '';
  late bool notifications =
      widget.internal &&
      widget.canManageAlerts &&
      (widget.previous?.notifications ?? true);
  late bool details = widget.previous?.details ?? true;
  late bool launches = widget.previous?.launches ?? true;
  late bool stops = widget.previous?.stops ?? false;
  @override
  void initState() {
    super.initState();
    final previous = widget.previous;
    if (previous != null) {
      final minutes = previous.lifetime?.inMinutes ?? 0;
      choice = choices.containsKey(minutes) ? minutes : -1;
      if (choice == -1) custom = minutes.toString();
    }
  }

  static const choices = {
    15: '15 minutes',
    30: '30 minutes',
    60: '1 hour',
    240: '4 hours',
    480: '8 hours',
    1440: '24 hours',
    -1: 'Custom duration',
    0: 'Until I turn it off',
  };
  @override
  Widget build(BuildContext context) {
    final minutes = choice == -1 ? int.tryParse(custom) : choice;
    final valid =
        choice == 0 || minutes != null && minutes > 0 && minutes <= 525600;
    final actions = {
      if (launches) ...[AgentJobs.start, AgentJobs.clone],
      if (stops) AgentJobs.stop,
      if (grants && !widget.internal) AgentJobs.apply,
      if (runtime) ...[AgentJobs.extend, AgentJobs.shorten],
    };
    final automatic = waived.intersection(actions);
    final scope = permitted.length;
    final visible = options.entries
        .where(
          (e) =>
              e.value.toLowerCase().contains(filter) ||
              e.key.toLowerCase().contains(filter),
        )
        .toList();
    final ids = visible.map((e) => e.key);
    final selected = ids.where(permitted.contains).length;
    final duration = choice == 0
        ? (widget.canSave ? 'Until stopped' : 'This session')
        : valid
        ? choice == -1
              ? '$minutes min'
              : choices[choice]!
        : 'Invalid duration';
    return _accessDialog(
      widget.internal ? 'Chat' : 'Off',
      [
        if (widget.page == 2)
          const SettingsSection('Recent requests', [
            Text(
              'No active session. Requests appear here while agent access is active.',
            ),
          ])
        else ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$duration · ${automatic.isNotEmpty ? "Automatic actions" : _accessMode(launches || grants || runtime || notifications, stops)}',
                  style: strong,
                ),
                if (widget.internal && (grants || details))
                  Text(
                    'The model can read ${[if (details) "job and connection details", if (grants) "previous applications"].join(" and ")} in the selected workspaces.',
                    style: small,
                  ),
              ],
            ),
          ),
          if (widget.page == 0) ...[
            SettingsSection('Selected access', [
              Text('$scope of ${options.length} workspaces selected'),
              Text(
                [
                  if (details) 'Job details',
                  if (launches) 'Start and clone',
                  if (runtime) 'Adjust runtime',
                  if (stops) 'Stop and cancel',
                  if (grants) 'Resource applications',
                  if (notifications) 'Alerts',
                  if (!details &&
                      !launches &&
                      !runtime &&
                      !stops &&
                      !grants &&
                      !notifications)
                    'Basic read only',
                ].join(' · '),
              ),
              if (automatic.isNotEmpty)
                SettingNotice(
                  'Without confirmation · ${automatic.map((k) => AgentJobs.actions[k]).join(", ")}',
                  warning: true,
                ),
            ]),
          ],
          if (widget.page != 0) ...[
            section('Workspaces', [
              if (options.length > 5) ...[
                const SizedBox(height: 8),
                TextField(
                  decoration: const InputDecoration(
                    hintText: 'Find workspace',
                    prefixIcon: Icon(Icons.search, size: 18),
                  ),
                  onChanged: (v) =>
                      setState(() => filter = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 6),
              ],
              if (options.length > 1)
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: selected == visible.length
                          ? null
                          : () => setState(() => permitted.addAll(ids)),
                      child: Text(
                        filter.isEmpty ? 'Select all' : 'Select matches',
                      ),
                    ),
                    TextButton(
                      onPressed: selected == 0
                          ? null
                          : () => setState(() => permitted.removeAll(ids)),
                      child: Text(
                        filter.isEmpty ? 'Clear all' : 'Clear matches',
                      ),
                    ),
                  ],
                ),
              if (visible.isEmpty) const Text('No matching workspaces.'),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 180),
                child: ListView(
                  shrinkWrap: true,
                  primary: false,
                  children: [
                    for (final entry in visible)
                      CheckboxListTile(
                        controlAffinity: ListTileControlAffinity.leading,
                        key: ValueKey('share-${entry.key}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(entry.value),
                        subtitle: Text(
                          entry.key == widget.current
                              ? 'Current · ${entry.key}'
                              : entry.key,
                        ),
                        value: permitted.contains(entry.key),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            permitted.add(entry.key);
                          } else {
                            permitted.remove(entry.key);
                          }
                        }),
                      ),
                  ],
                ),
              ),
              if (permitted.isEmpty)
                Text(
                  'Choose at least one workspace.',
                  style: TextStyle(color: amber),
                ),
              if (filter.isNotEmpty && scope > selected)
                Text(
                  '${scope - selected} selected outside this search',
                  style: small,
                ),
            ], trailing: '$scope selected'),
            section(
              'Permissions',
              [
                Text(
                  widget.internal
                      ? 'All chats in Assistant share these permissions. No server starts. Tool results, including job creator usernames, go to the model endpoint.'
                      : _basicRead,
                  style: small,
                ),
                const Divider(),
                if (widget.internal && widget.canManageAlerts)
                  _permission(
                    'Threshold alerts',
                    'Inspect local rules and propose changes for your approval.',
                    notifications,
                    (v) => notifications = v,
                  ),
                _permission(
                  'Job details and connections',
                  'Includes names, hardware, times, ports, SSH endpoints, public IPs and firewall rules.${widget.internal ? ' Also recent jobs, sampled GPU and allocation trends, estimates and service notices.' : ''}',
                  details,
                  (v) => details = v,
                ),
                _permission(
                  'Start and clone requests',
                  'May spend allocation or write to mounted files.${widget.internal ? ' With job details, allows checking supplied paths across selected workspaces.' : ''}',
                  launches,
                  (v) => launches = v,
                ),
                _permission(
                  'Adjust runtime',
                  'Extensions can spend allocation. Shortening can interrupt work.',
                  runtime,
                  (v) => runtime = v,
                ),
                _permission(
                  'Stop and cancel requests',
                  'Can end running jobs and cancel queued jobs.',
                  stops,
                  (v) => stops = v,
                ),
              ],
              trailing: widget.onEnable == null
                  ? null
                  : [
                      if (details) 'Job details',
                      if (launches) 'Start and clone',
                      if (runtime) 'Adjust runtime',
                      if (stops) 'Stop and cancel',
                      if (notifications) 'Alerts',
                      if (!details &&
                          !launches &&
                          !runtime &&
                          !stops &&
                          !notifications)
                        'Basic read only',
                    ].join(' · '),
            ),
            section(
              'Resource applications',
              [
                _permission(
                  widget.internal
                      ? 'Draft resource applications'
                      : 'Grant forms and submission',
                  widget.internal
                      ? 'Share previous outgoing application answers and current forms with the model in selected workspaces. Submission always requires your review and confirmation.'
                      : 'Read application forms and request resources.',
                  grants,
                  (v) => grants = v,
                ),
              ],
              trailing: widget.onEnable == null
                  ? null
                  : !grants
                  ? 'Off'
                  : widget.internal
                  ? 'Draft and review'
                  : 'Forms and submission',
            ),
            if (actions.isNotEmpty)
              section(
                'Require confirmation',
                [
                  for (final tool in actions)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(AgentJobs.actions[tool]!),
                      value: !automatic.contains(tool),
                      onChanged: (v) => changeReview(tool, v),
                    ),
                  if (automatic.isNotEmpty)
                    const SettingNotice(
                      'Review is waived for the unchecked actions. They can run immediately.',
                      warning: true,
                    ),
                ],
                trailing: widget.onEnable == null
                    ? null
                    : '${actions.length - automatic.length} of ${actions.length} require review',
              ),
          ],
          if (widget.page != 1)
            section('Duration', [
              DropdownButtonFormField<int>(
                initialValue: choice,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true),
                items: [
                  for (final option in choices.entries)
                    DropdownMenuItem(
                      value: option.key,
                      child: Text(option.value),
                    ),
                ],
                onChanged: (v) => setState(() => choice = v!),
              ),
              if (choice == -1) ...[
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: custom,
                  keyboardType: TextInputType.number,
                  onChanged: (v) => setState(() => custom = v),
                  decoration: InputDecoration(
                    labelText: 'Minutes',
                    errorText: valid ? null : 'Enter 1 to 525600 minutes.',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                choice != 0
                    ? widget.internal
                          ? 'Access also ends when you close Assistant or sign out.'
                          : 'Access also ends when you sign out or quit.'
                    : !widget.canSave
                    ? 'No timer. This session ends when you sign out or quit.'
                    : 'No expiry. Keychain saves the key, port and permissions. Sharing resumes on reopen for this account and the checked workspaces. Signing out pauses access. Stop access deletes the saved key.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ], trailing: widget.onEnable == null ? null : duration),
        ],
      ],
      [
        if (widget.onEnable == null)
          Flexible(
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ),
        if (widget.page != 2)
          Flexible(
            flex: 2,
            child: FilledButton(
              onPressed: valid && permitted.isNotEmpty
                  ? () => enable((
                      lifetime: choice == 0
                          ? null
                          : Duration(minutes: minutes!),
                      notifications: notifications,
                      details: details,
                      launches: launches,
                      stops: stops,
                      runtime: runtime,
                      grants: grants,
                      waived: automatic,
                      workspaces: {
                        for (final e in options.entries)
                          if (permitted.contains(e.key)) e.key: e.value,
                      },
                    ))
                  : null,
              child: Text(
                widget.internal && widget.onEnable != null
                    ? 'Enable and open Assistant'
                    : 'Enable access',
              ),
            ),
          ),
      ],
      inline: widget.onEnable != null,
    );
  }

  Widget _permission(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> change,
  ) => CheckboxListTile(
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(title, style: strong),
    subtitle: Text(subtitle, style: small),
    value: value,
    onChanged: (v) => setState(() => change(v!)),
  );
}

const _basicRead =
    'Clients with the key can read active job IDs, creator usernames, app names, states, allocations and machine availability in selected workspaces.';
String _accessMode(bool launches, bool stops) =>
    launches || stops ? 'Requests require review' : 'Read only';

Widget _accessCard(String title, List<Widget> children, {String? trailing}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: panel(
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: strong.copyWith(fontSize: 16)),
                  ),
                  if (trailing != null)
                    Text(trailing, style: strong.copyWith(color: sea)),
                ],
              ),
              const SizedBox(height: 6),
              ...children,
            ],
          ),
        ),
      ),
    );

Widget _accessDialog(
  String status,
  List<Widget> content,
  List<Widget> actions, {
  bool inline = false,
}) {
  final color = status == 'Active'
      ? sea
      : status == 'Paused'
      ? amber
      : muted;
  if (inline) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingDetail(
                status == 'Chat'
                    ? 'In-app MCP · All chats'
                    : 'Local MCP · This computer',
                status == 'Chat' ? 'Off' : status,
              ),
              const SizedBox(height: 10),
              ...content,
              Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
            ],
          ),
        ),
      ),
    );
  }
  return Dialog(
    backgroundColor: surfaceCard,
    clipBehavior: Clip.antiAlias,
    insetPadding: const EdgeInsets.all(12),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Agent access',
                        style: strong.copyWith(fontSize: 21),
                      ),
                      Text(
                        status == 'Chat'
                            ? 'In-app MCP · All chats'
                            : 'Local MCP · This computer only',
                        style: small,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(status, style: strong.copyWith(color: color)),
                ),
              ],
            ),
          ),
          Flexible(
            child: ColoredBox(
              color: mist,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: content,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: actions,
            ),
          ),
        ],
      ),
    ),
  );
}
