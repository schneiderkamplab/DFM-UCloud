part of 'main.dart';

String _durationLabel(int minutes) {
  final m = minutes.abs();
  return [
    if (m >= 60) '${m ~/ 60} h',
    if (m < 60 || m % 60 != 0) '${m % 60} min',
  ].join(' ');
}

extension _RuntimeEditor on _RuntimeState {
  Widget durationControls(RuntimeTarget t) {
    List<int> presets() => shorten ? const [15, 30, 60] : const [60, 480, 1440];
    final typed =
        (int.tryParse(hours.text) ?? 0) * 60 +
        (int.tryParse(minutes.text) ?? 0);
    return SettingsSection(t.reductions ? 'Change duration' : 'Extend by', [
      if (t.reductions) ...[
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Extend')),
            ButtonSegment(value: true, label: Text('Shorten')),
          ],
          selected: {shorten},
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: shorten ? warningTint : selectionTint,
            selectedForegroundColor: shorten ? amber : blue,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onSelectionChanged: (v) => editDuration(() {
            shorten = v.single;
            if (!presets().contains(typed)) {
              custom = true;
            }
          }),
        ),
        const SizedBox(height: 12),
        Text(
          shorten ? 'Remove from remaining time' : 'Add to remaining time',
          style: small,
        ),
      ],
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final n in presets())
            ChoiceChip(
              selectedColor: selectionTint,
              showCheckmark: false,
              selected: !custom && typed == n,
              label: Text('${shorten ? "−" : "+"}${_durationLabel(n)}'),
              onSelected: (_) => editDuration(() {
                hours.text = '${n ~/ 60}';
                minutes.text = '${n % 60}';
                custom = false;
              }),
            ),
          ChoiceChip(
            selectedColor: selectionTint,
            showCheckmark: false,
            selected: custom,
            label: const Text('Custom'),
            onSelected: (_) => editDuration(() => custom = true),
          ),
        ],
      ),
      if (custom) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            for (final c in [hours, minutes]) ...[
              if (c == minutes) const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: c,
                  keyboardType: TextInputType.number,
                  textInputAction: c == hours
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onChanged: (value) => editDuration(() {
                    if (c == hours &&
                        t.reductions &&
                        (value.startsWith('-') || value.startsWith('+'))) {
                      shorten = value.startsWith('-');
                      hours.text = value.substring(1);
                      hours.selection = TextSelection.collapsed(
                        offset: hours.text.length,
                      );
                    }
                  }),
                  decoration: InputDecoration(
                    labelText: c == hours ? 'Hours' : 'Minutes',
                    hintText: '0',
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    ]);
  }

  Widget expiryBlock(
    String label,
    int expiry,
    int now, {
    bool proposed = false,
  }) {
    final date = DateTime.fromMillisecondsSinceEpoch(expiry);
    final locale = MaterialLocalizations.of(context);
    final clock = locale.formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: true,
    );
    final left = expiry - now;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: small),
        const SizedBox(height: 3),
        Text(
          '${date.year == DateTime.now().year ? locale.formatMediumDate(date) : locale.formatShortDate(date)} · $clock ${date.timeZoneName}',
          style: strong.copyWith(
            color: proposed
                ? (shorten || ticket?.tool == AgentJobs.shorten ? amber : blue)
                : ink,
          ),
        ),
        Text(
          left <= 0
              ? 'Expired'
              : '${_durationLabel((left / 60000).ceil())} left',
          style: small,
        ),
      ],
    );
  }

  Widget comparison(RuntimeTarget t, int? proposed, int change, int instant) {
    final current = expiryBlock(
      unknown ? 'Latest expiry' : 'Current expiry',
      t.expiry,
      instant,
    );
    final next = proposed == null
        ? null
        : expiryBlock('New expiry', proposed, instant, proposed: true);
    return SettingsSection(t.name, [
      Text('${widget.workspace} · #${widget.id}', style: small),
      const Divider(height: 20),
      if (next == null)
        current
      else
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 365 ||
                MediaQuery.textScalerOf(context).scale(14) > 16) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [current, const SizedBox(height: 10), next],
              );
            }
            return Row(
              children: [
                Expanded(child: current),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.arrow_forward, size: 18, color: muted),
                ),
                Expanded(child: next),
              ],
            );
          },
        ),
      if (next != null) ...[
        const Divider(height: 20),
        Text(
          '${change < 0 ? "Shorten" : "Extend"} by ${_durationLabel(change)}',
          style: strong,
        ),
        Text(
          t.nodes == null
              ? 'Resource estimate unavailable'
              : '${t.nodes} ${t.nodes == 1 ? "node" : "nodes"} · ${change > 0 ? "+" : ""}${(change * t.nodes! / 60).toStringAsFixed(2)} node-hours',
          style: small,
        ),
      ],
    ]);
  }

  Widget editor() {
    final t = target, instant = now;
    int? proposed;
    int change = 0;
    String? invalid;
    if (t != null && !unknown) {
      try {
        change = delta;
        proposed = t.proposed(change, instant);
      } on Problem catch (e) {
        invalid = e.text;
      }
    }
    final reducing = change < 0;
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: mist,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 510),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  key: ValueKey((review, unknown)),
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        unknown
                            ? 'Outcome unknown'
                            : review
                            ? 'Review time change'
                            : 'Adjust time',
                        style: strong.copyWith(fontSize: 19),
                      ),
                      const SizedBox(height: 12),
                      if (ticket != null) const SettingNotice('Agent request'),
                      if (t != null) ...[
                        comparison(t, proposed, change, instant),
                        if (!review && !unknown) durationControls(t),
                        if (reducing && proposed != null)
                          const SettingNotice(
                            'An earlier expiry can interrupt running work.',
                            warning: true,
                          ),
                      ] else
                        Text(
                          '${widget.workspace} · #${widget.id}',
                          style: small,
                        ),
                      if (busy) const LinearProgressIndicator(),
                      if (error != null || invalid != null)
                        SettingNotice(error ?? invalid!, warning: true),
                    ],
                  ),
                ),
              ),
              if (!busy)
                Container(
                  decoration: BoxDecoration(
                    color: surfaceCard,
                    border: Border(top: BorderSide(color: line)),
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(16),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          unavailable && ticket == null
                              ? 'Back to job'
                              : unknown
                              ? 'Close'
                              : 'Cancel',
                        ),
                      ),
                      if (!unavailable && (unknown || t == null))
                        FilledButton(
                          onPressed: load,
                          child: Text(unknown ? 'Check job' : 'Retry'),
                        )
                      else if (!unavailable) ...[
                        if (review && ticket == null)
                          OutlinedButton(
                            onPressed: () => toggleReview(false),
                            child: const Text('Edit'),
                          ),
                        FilledButton(
                          style: reducing && review
                              ? FilledButton.styleFrom(
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .error,
                                )
                              : null,
                          onPressed: proposed == null
                              ? null
                              : review
                              ? submit
                              : () => toggleReview(true),
                          child: Text(
                            review
                                ? (reducing ? 'Shorten job' : 'Extend job')
                                : (reducing
                                      ? 'Review shortening'
                                      : 'Review extension'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
