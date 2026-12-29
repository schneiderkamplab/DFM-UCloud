part of 'main.dart';

const _contact = {
  'firstNames': 'First names',
  'lastName': 'Last name',
  'email': 'Email',
};
const _affiliation = {
  'organizationFullName': 'Organization',
  'department': 'Department',
  'unit': 'Unit',
  'position': 'Position',
  'researchField': 'Research field',
  'gender': 'Gender',
};

extension _Profile on _HomeState {
  Widget profilePage(bool research) {
    final account = api;
    final fields = research ? _affiliation : _contact;
    Future<Json> read() => account.accountInfo(research: research);
    return _Directory(
      'profile fields',
      () async => [await read()],
      (_) => '',
      (source, reload) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(account.user, style: strong),
          for (final e in fields.entries)
            SettingDetail(e.value, source[e.key] ?? 'Not supplied'),
          _action('Edit details', Icons.edit, () async {
            final values = {
              for (final key in fields.keys) key: source[key]?.toString() ?? '',
            };
            final form = GlobalKey<FormState>();
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(
                  research ? 'Research profile' : 'Contact information',
                ),
                scrollable: true,
                content: SizedBox(
                  width: 470,
                  child: Form(
                    key: form,
                    child: Column(
                      children: [
                        for (final e in fields.entries)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _profileOptions.containsKey(e.key)
                                ? DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: e.value,
                                    ),
                                    initialValue: values[e.key]!.isEmpty
                                        ? null
                                        : values[e.key],
                                    items: [
                                      for (final v in {
                                        ..._profileOptions[e.key]!,
                                        if (values[e.key]!.isNotEmpty)
                                          values[e.key]!,
                                      })
                                        DropdownMenuItem(
                                          value: v,
                                          child: Text(
                                            v,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: (v) => values[e.key] = v ?? '',
                                    validator: (v) =>
                                        v == null ? 'Select a value' : null,
                                  )
                                : TextFormField(
                                    initialValue: values[e.key],
                                    decoration: InputDecoration(
                                      labelText: e.value,
                                    ),
                                    onChanged: (v) => values[e.key] = v.trim(),
                                    validator: (v) {
                                      final value = v?.trim() ?? '';
                                      if (value.isEmpty &&
                                          (research || source[e.key] != null)) {
                                        return 'Enter a value';
                                      }
                                      if (e.key == 'email' &&
                                          value.isNotEmpty &&
                                          !RegExp(r'^[^@\s]+@[^@\s]+$')
                                              .hasMatch(value)) {
                                        return 'Enter an email address';
                                      }
                                      return null;
                                    },
                                  ),
                          ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate()) Navigator.pop(c, true);
                    },
                    child: const Text('Review'),
                  ),
                ],
              ),
            );
            if (confirmed != true || !mounted || account != api || api.closed) {
              return;
            }
            final changed = {
              for (final e in values.entries)
                if ((source[e.key] ?? '') != e.value) e.key: e.value,
            };
            if (changed.isEmpty) return;
            final ok = await reviewed(
              'Update profile',
              [
                for (final e in changed.entries)
                  '${fields[e.key]} · ${e.value}',
                if (!research)
                  'Check your email for verification instructions.',
              ].join('\n'),
              () async {
                final fresh = await read();
                if (!mounted ||
                    account != api ||
                    account.closed ||
                    fields.keys.any((key) => source[key] != fresh[key])) {
                  throw Problem('Profile changed. Refresh first.');
                }
                await account.accountInfo(
                  research: research,
                  changes: research ? values : changed,
                );
              },
              scopeLabel: '${account.user} · Account-wide',
            );
            if (ok && mounted && api == account) reload();
          }),
        ],
      ),
    );
  }
}
