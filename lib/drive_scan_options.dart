import 'package:flutter/material.dart';

import 'job_index.dart' show IndexMount;
import 'scan_plan.dart';
import 'storage_scan.dart' show ScanMode;

class DriveScanOptions extends StatelessWidget {
  const DriveScanOptions({
    super.key,
    required this.plan,
    required this.cpus,
    required this.minutes,
    required this.workers,
    required this.driveName,
    required this.update,
  });

  final ScanPlan plan;
  final Map<String, int> cpus;
  final int minutes;
  final int workers;
  final String driveName;
  final StateSetter update;

  @override
  Widget build(BuildContext context) {
    final mount = plan.selected;
    final colors = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScanLocationPicker(
          plan.mounts,
          cpus,
          plan.choice,
          (v) => update(() => plan.select(v)),
        ),
        const SizedBox(height: 8),
        if (mount != null) Text('#${mount.job} · ${mount.path}', style: small),
        if (!plan.root && plan.mayScanWholeDrive)
          Card(
            color: colors.tertiaryContainer,
            margin: const EdgeInsets.symmetric(vertical: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'This job can scan the whole drive ($driveName). Choose This device to scan only this folder and its subfolders.',
                style: TextStyle(color: colors.onTertiaryContainer),
              ),
            ),
          ),
        Text(
          mount == null
              ? plan.root
                    ? 'Scan this drive through UCloud.'
                    : 'Scan only this folder and its subfolders.'
              : plan.readOnly
              ? 'Read-only mount. Only saved sizes are available.'
              : 'A job scan uses up to $workers threads and writes an index to the drive.',
          style: small,
        ),
        if (plan.incompatible)
          Text(
            plan.readOnly
                ? 'Incompatible index. Choose This device or a writable job.'
                : mount == null
                ? 'This drive has an older index. A device scan leaves it unchanged.'
                : 'A full job scan is required to replace the incompatible index.',
          ),
        if (!plan.hasWriter && mount == null)
          Text(
            plan.lookupFailed
                ? 'Could not check running jobs. Reopen to retry.'
                : plan.busy
                ? 'Another job scan is in progress.'
                : plan.mounts.isNotEmpty
                ? 'Only read-only mounts found. Select a job to read saved sizes.'
                : 'Job scan unavailable. A running job needs write access to the whole drive.',
            style: small,
          ),
        if (!plan.readOnly)
          FullRescanOption(
            full: plan.full,
            minutes: minutes,
            job: mount != null,
            onChanged: plan.requiresFull
                ? null
                : (v) => update(() => plan.requestFull(v ?? false)),
          ),
      ],
    );
  }
}

class FullRescanOption extends StatelessWidget {
  const FullRescanOption({
    super.key,
    required this.full,
    required this.minutes,
    required this.onChanged,
    this.job = false,
  });

  final bool full, job;
  final int minutes;
  final ValueChanged<bool?>? onChanged;

  String get description {
    if (full) {
      if (job) {
        return 'Replace unfinished work and rebuild the entire drive index.';
      }
      return ScanMode.full.description;
    }
    if (job) {
      return 'Refresh uses an index up to $minutes min old. Otherwise it resumes or starts a drive scan.';
    }
    return 'Reuse results up to $minutes min old. Resume saved work and scan missing or expired folders.';
  }

  @override
  Widget build(BuildContext context) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    title: Text(ScanMode.full.label),
    subtitle: Text(description),
    value: full,
    onChanged: onChanged,
  );
}

class ScanLocationPicker extends StatelessWidget {
  const ScanLocationPicker(
    this.mounts,
    this.cpus,
    this.choice,
    this.select, {
    super.key,
  });
  final List<IndexMount> mounts;
  final Map<String, int> cpus;
  final int choice;
  final ValueChanged<int> select;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    initialValue: choice,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Scan location'),
    items: [
      for (final (i, option) in mounts.indexed)
        DropdownMenuItem(
          value: i,
          child: Text(
            'Job · ${option.name} · ${cpus[option.job] == 0 ? "CPU unknown" : "${cpus[option.job]} CPUs"}${option.readOnly ? " · read only" : ""}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      const DropdownMenuItem(value: -1, child: Text('This device')),
    ],
    onChanged: mounts.isEmpty ? null : (v) => select(v ?? -1),
  );
}
