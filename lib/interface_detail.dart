part of 'main.dart';

const _pendingDetail = 'interface.firstChoice';

enum InterfaceDetail {
  beginner('Beginner', 'Start with the essentials', Icons.school_outlined),
  advanced('Advanced', 'I use UCloud regularly', Icons.tune),
  expert('Expert', 'Show every tool', Icons.dashboard_customize_outlined);

  const InterfaceDetail(this.label, this.description, this.icon);
  final String label, description;
  final IconData icon;
  bool get basic => this == beginner;
  bool get full => this == expert;
  String get toolLabel => switch (this) {
    beginner => 'Essentials',
    advanced => 'More tools',
    expert => 'Expert tools',
  };
}

// Presentation only. Never use these lists to authorize operations or
// discard a value. Direct navigation always retains the selected destination.
bool _visibleAt(String name, InterfaceDetail level) =>
    _toolTier(name).index <= level.index;

InterfaceDetail _toolTier(String name) => switch (name) {
  'Stacks' ||
  'Virtual machines' ||
  'Networking' ||
  'Licenses' ||
  'Products & pricing' ||
  'Project settings' ||
  'Agent access' ||
  'Sensitivity' ||
  'Group access' ||
  'Provider terminal' => InterfaceDetail.expert,
  'Providers' ||
  'Background tasks' ||
  'Job reports' ||
  'Select' ||
  'Open in new tab' ||
  'Start job' ||
  'Compress folder' ||
  'Extract archive' ||
  'Invitation links' ||
  'Storage breakdown' ||
  'Transfer to provider' ||
  'Applications' ||
  'Groups' ||
  'Subprojects' ||
  'Usage' ||
  'AI' ||
  'Synchronization' ||
  'Rules' ||
  'Pending invitations' => InterfaceDetail.advanced,
  _ => InterfaceDetail.beginner,
};

class _DetailOptions extends StatelessWidget {
  const _DetailOptions(this.selected, this.change);
  final InterfaceDetail selected;
  final ValueChanged<InterfaceDetail> change;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final option in InterfaceDetail.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: option == selected
                ? Theme.of(context).colorScheme.primaryContainer
                : Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              selected: option == selected,
              selectedColor: Theme.of(context).colorScheme.onPrimaryContainer,
              leading: Icon(option.icon),
              title: Text(option.label),
              subtitle: Text(option.description),
              trailing: Icon(
                option == selected
                    ? Icons.check_circle
                    : Icons.radio_button_unchecked,
              ),
              onTap: () => change(option),
            ),
          ),
        ),
    ],
  );
}

class _FirstDetail extends StatefulWidget {
  const _FirstDetail(this.change);
  final ValueChanged<InterfaceDetail> change;
  @override
  State<_FirstDetail> createState() => _FirstDetailState();
}

class _FirstDetailState extends State<_FirstDetail> {
  InterfaceDetail selection = InterfaceDetail.beginner;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Interface detail'),
      const SizedBox(height: 8),
      _DetailOptions(selection, (v) {
        setState(() => selection = v);
        widget.change(v);
      }),
      const Text('You can change this later in Settings → Appearance.'),
    ],
  );
}

class _MoreTools extends StatelessWidget {
  const _MoreTools(
    this.level,
    this.expanded,
    this.toggle,
    this.more,
    this.expert,
  );
  final InterfaceDetail level;
  final bool expanded;
  final VoidCallback toggle;
  final String more, expert;
  @override
  Widget build(BuildContext context) {
    final groups = <InterfaceDetail, String>{
      if (level.basic && more.isNotEmpty) InterfaceDetail.advanced: more,
      if (expert.isNotEmpty) InterfaceDetail.expert: expert,
    };
    final preview = groups.values.join(' · ');
    if (level.full || preview.isEmpty) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Expanded(
              child: expanded
                  ? LayoutBuilder(
                      builder: (context, c) {
                        final compact =
                            c.maxWidth <
                            MediaQuery.textScalerOf(context).scale(350);
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final group in groups.entries)
                              Tooltip(
                                message: group.value,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(group.key.icon, size: 16),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        flex: compact ? 1 : 0,
                                        child: Text(
                                          group.key.toolLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelMedium,
                                        ),
                                      ),
                                      if (!compact) ...[
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            group.value,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    )
                  : Tooltip(
                      message: preview,
                      child: Text(
                        preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
            ),
            TextButton.icon(
              onPressed: toggle,
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
              label: Text(expanded ? 'Show less' : 'Show more'),
            ),
          ],
        ),
      ),
    );
  }
}

extension _Interface on _HomeState {
  String get detailKey =>
      'interface.detail.${api.demo ? 'demo' : sha256.convert(utf8.encode(api.user))}';
  Future<void> restoreDetail() async {
    final key = detailKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || key != detailKey || detailEdited) return;
      final saved = prefs.getString(key);
      final pending = widget.automaticGuides && !api.demo
          ? prefs.getString(_pendingDetail)
          : null;
      final initial =
          widget.firstDetail ??
          InterfaceDetail.values.where((v) => v.name == pending).firstOrNull;
      final value =
          InterfaceDetail.values.where((v) => v.name == saved).firstOrNull ??
          initial ??
          InterfaceDetail.expert;
      if (value != detail) updateHome(() => detail = value);
      if (saved == null && initial != null) await saveDetail(value);
      if (pending != null && prefs.containsKey(key)) {
        await prefs.remove(_pendingDetail);
      }
    } catch (_) {
      /* Keep full access when preferences are unavailable. */
    }
  }

  Future<void> saveDetail(InterfaceDetail value) async {
    final key = detailKey;
    detailEdited = true;
    if (detail != value) {
      updateHome(() {
        detail = value;
        expandedPages.clear();
      });
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || detail != value || key != detailKey) return;
      if (!await prefs.setString(key, value.name)) {
        throw StateError('Preference unavailable');
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Interface detail changed for this session only.');
      }
    }
  }

  Future<void> chooseDetail() async {
    final choice = await showDialog<InterfaceDetail>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Interface detail'),
        scrollable: true,
        content: SizedBox(
          width: 410,
          child: _DetailOptions(detail, (v) => Navigator.pop(c, v)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (mounted && choice != null) await saveDetail(choice);
  }

  (String?, int) get workspaceKey => (project, tab);
  (String?, int) get hubKey =>
      (project, hub == _Hub.access ? -1 : -2 - settingsTab);
  InterfaceDetail get workspaceDetail =>
      expandedPages.contains(workspaceKey) ? InterfaceDetail.expert : detail;
  InterfaceDetail get hubDetail =>
      expandedPages.contains(hubKey) ? InterfaceDetail.expert : detail;
  Widget moreTools({bool panel = false}) {
    final key = panel ? hubKey : workspaceKey;
    const models = ('On-device models', 'Custom endpoints, models and context');
    final (more, expert) = panel
        ? switch (hub) {
            _Hub.access => (
              'Create API tokens',
              'Service tokens, key export and agent access',
            ),
            _Hub.settings => switch (settingsTab) {
              0 => ('Providers, job reports and background tasks', ''),
              2 => ('Custom alert rules', ''),
              3 => models,
              _ => ('', ''),
            },
            null => ('', ''),
          }
        : switch (tab) {
            0 => ('', 'Expanded job cards'),
            1 => (
              'Select jobs and browse applications',
              'Expanded job cards, stacks, VMs and private apps',
            ),
            2 => ('Invitations, groups and subprojects', 'Project settings'),
            4 => (
              'Usage, AI and application editor',
              'Networking, licenses and pricing',
            ),
            5 => (
              'Sync, archives, sharing links and multi-select',
              'Permissions, sensitivity and sync recovery',
            ),
            _ => ('', ''),
          };
    return _MoreTools(
      detail,
      expandedPages.contains(key),
      () => updateHome(() {
        if (!expandedPages.remove(key)) expandedPages.add(key);
      }),
      more,
      expert,
    );
  }
}
