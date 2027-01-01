part of 'main.dart';

extension _StorageBalances on _HomeState {
  ScanEstimates get storageMeasurements {
    final store = viewMemory.drives.estimates;
    if (!api.demo) unawaited(store.restore(api.origin, api.user, project));
    return store;
  }
}

/// Allocation totals remain independent of the set of readable drive roots.
class _StorageMetrics extends StatelessWidget {
  const _StorageMetrics(this.wallet, this.store, this.review);
  final VoidCallback review;
  final Allocation wallet;
  final ScanEstimates store;

  String amount(num? n) =>
      n == null ? 'Unavailable' : '${Allocation.format(n)} ${wallet.unit}';
  String bytes(int n) {
    final unit = wallet.bytesPerUnit;
    if (unit == null || n > 0 && n / unit < 0.01) return _driveSize(n);
    return amount(n / unit);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final result = store.coverage(wallet.provider, wallet.name);
      String stamp(DateTime time) => _dateLabel(time.millisecondsSinceEpoch);
      final coverage = '${result.measured} of ${result.known} listed drives';
      final reported = wallet.reportedUsage;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingDetail('Reported usage', amount(reported)),
          if (wallet.totalUsage == null)
            Text(
              wallet.localUsage != null
                  ? 'This workspace only'
                  : 'No total reported by UCloud.',
              style: small,
            ),
          if (wallet.usage != null && reported != wallet.usage)
            SettingDetail('Counted against quota', amount(wallet.usage)),
          SettingDetail(
            'Scanned usage',
            result.measured > 0
                ? bytes(result.bytes)
                : 'No complete drive scan',
          ),
          if (result.estimated > 0)
            Text('Includes cached estimates', style: small),
          if (result.oldest case final at?)
            Text(
              '$coverage · ${at == result.newest ? "Measured" : "Oldest scan"} ${stamp(at)}',
              style: small,
            )
          else if (result.incomplete == 0)
            Text(
              'No measurements for this storage provider yet.',
              style: small,
            ),
          if (result.partialAt case final partialAt?) ...[
            SettingDetail('Partial scan', bytes(result.partialBytes)),
            Text(
              '${result.incomplete} incomplete · ${stamp(partialAt)} · Excluded from the complete total',
              style: small,
            ),
          ],
          OutlinedButton.icon(
            onPressed: review,
            icon: const Icon(Icons.manage_search),
            label: const Text('Review drive scan'),
          ),
          const Divider(height: 14),
          SettingDetail(
            'Quota',
            wallet.quota == null || wallet.quota! < 0
                ? 'Unknown'
                : amount(wallet.quota),
          ),
          if (wallet.maxUsable != null && wallet.maxUsable! >= 0)
            SettingDetail('Maximum usable', amount(wallet.maxUsable)),
        ],
      );
    },
  );
}
