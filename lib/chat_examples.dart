part of 'main.dart';

typedef _Example = ({String group, String title, String prompt});

List<_Example> _examples(SharingChoice? access, bool linked) {
  final examples = <_Example>[];
  void add(String group, String title, String prompt) =>
      examples.add((group: group, title: title, prompt: prompt));
  if (access == null) {
    add(
      'Planning',
      'Plan a job',
      'Help me choose CPU, GPU, memory and runtime for a new job. Ask about my workload first.',
    );
    add(
      'Planning',
      'Prepare an application',
      'What information should I gather for a resource application? Ask me one question at a time.',
    );
    return examples;
  }
  final inspect = access.details && !linked;
  add(
    'Jobs',
    'Workspace briefing',
    'Count running and queued jobs in each shared workspace. Show how many are mine and flag workspaces you could not check.',
  );
  add(
    'Jobs',
    'My active jobs',
    'List my running jobs with their IDs and workspaces, grouped by application.',
  );
  add(
    'Jobs',
    'Team update',
    'Write a short handover about running and queued jobs, blockers and next steps. Leave out connection details.',
  );
  add(
    'Resources',
    'Allocation balances',
    'Which allocations are closest to running out? Show remaining amounts and units by workspace.',
  );
  add(
    'Resources',
    'Find GPU machines',
    'Which shared workspaces have a machine with four A100 GPUs on one node? Compare visible queue counts.',
  );
  if (access.details) {
    add(
      'Jobs',
      'Queue delays',
      'Check the position and reported reason for each of my queued jobs. Distinguish missing information from a known delay.',
    );
    add(
      'Jobs',
      'Upcoming expiries',
      'Which of my jobs end within an hour? Include expiry times and identify unknowns.',
    );
  }
  if (inspect) {
    add(
      'Jobs',
      'Recent runs',
      'Find my most recent successful jobs. Show the application and machine for each.',
    );
    add(
      'Jobs',
      'GPU utilization',
      'Compare recorded GPU compute and memory for my running jobs over the last hour. Show gaps in coverage.',
    );
    add(
      'Jobs',
      'Maintenance',
      'Summarize ongoing and upcoming service notices. Which of my jobs might be affected? Separate confirmed effects from possibilities.',
    );
    add(
      'Resources',
      'Usage trends',
      'Compare remaining allocations and observed consumption rates. Only estimate time left if there are enough samples.',
    );
    add(
      'Resources',
      'Compare costs',
      'Estimate six hours on a node with four GPUs and at least 48 GB per GPU. Compare costs with available balances and flag missing specifications.',
    );
    add(
      'Resources',
      'Batch estimate',
      'Estimate eight copies of a two-hour, single-node job. Compare the total with my balances. Do not start anything.',
    );
    add(
      'Resources',
      'Extension cost',
      'What would it cost to extend my jobs expiring before 08:00 tomorrow until then? Only estimate, do not change any jobs.',
    );
  }
  if (access.notifications) {
    add(
      'Alerts',
      'Review alerts',
      'Show my threshold alerts in each shared workspace. Which are paused? Is system delivery enabled?',
    );
    add(
      'Alerts',
      'Storage warning',
      'Help me set an alert when storage drops below 10%. Ask me which workspace first.',
    );
  }
  if (access.grants && !linked) {
    add(
      'Grants',
      'Draft a renewal',
      'Help me draft a resource renewal. Ask which project, review its previous applications and ask clarifying questions before drafting. Do not submit.',
    );
  }
  return examples;
}

class ExamplePrompts extends StatelessWidget {
  final SharingChoice? access;
  final bool linked;
  final ValueChanged<String>? onChoose;
  const ExamplePrompts(
    this.access, {
    required this.linked,
    required this.onChoose,
    super.key,
  });
  @override
  Widget build(BuildContext context) => IconButton.filledTonal(
    tooltip: 'Example prompts',
    icon: const Icon(Icons.lightbulb_outline),
    onPressed: onChoose == null
        ? null
        : () async {
            FocusScope.of(context).unfocus();
            final examples = _examples(access, linked);
            String group = 'All';
            final selected = await showDialog<String>(
              context: context,
              builder: (ctx) => StatefulBuilder(
                builder: (ctx, refresh) => AlertDialog(
                  insetPadding: const EdgeInsets.all(12),
                  title: const Text('Example prompts'),
                  content: SizedBox(
                    width: 510,
                    height: 480,
                    child: ListView(
                      key: ValueKey(group),
                      children: [
                        const Text(
                          'Add an example to your draft, then edit before sending.',
                        ),
                        const SizedBox(height: 8),
                        if (access == null)
                          const SettingNotice(
                            'Configure MCP access to see examples for your jobs and workspaces.',
                          )
                        else
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final label in {
                                'All',
                                ...examples.map((e) => e.group),
                              })
                                ChoiceChip(
                                  label: Text(label),
                                  selected: group == label,
                                  showCheckmark: false,
                                  onSelected: (_) =>
                                      refresh(() => group = label),
                                ),
                            ],
                          ),
                        const Divider(),
                        for (final example in examples)
                          if (group == 'All' || group == example.group)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(example.title, style: strong),
                              subtitle: Text(example.prompt, style: small),
                              trailing: const Icon(Icons.add),
                              onTap: () => Navigator.pop(ctx, example.prompt),
                            ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
            );
            if (selected != null && context.mounted) onChoose?.call(selected);
          },
  );
}
