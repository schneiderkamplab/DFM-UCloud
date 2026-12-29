part of 'main.dart';

// Unsaved, manually entered values live only for this form route. Never keep
// credentials, resource references, code, handoff data or action payloads.
typedef _FormEdit = ({String id, String kind, String title, Object value});

bool _privateField(UcxNode field, String title, Object? value) =>
    field.props['sensitive'] == true ||
    field.props['secret'] == true ||
    field.props['obscureText'] == true ||
    field.props['type'] == 'password' ||
    sensitiveSetting.hasMatch('${field.id} ${field.path} $title $value');

extension _ProviderEdits on _ProviderFormState {
  String reviewInput(UcxNode field) {
    final title = label(field);
    final value = bound(field.path, null);
    if (_privateField(field, title, value)) return '$title · Hidden';
    return '$title · ${value ?? "—"}';
  }

  void rememberField(UcxNode field, Object value) {
    final title = label(field);
    pendingEdits.remove(field.path);
    if (!const {
          'input_text',
          'textarea',
          'input_number',
          'input_slider',
          'toggle',
          'checkbox',
        }.contains(field.kind) ||
        field.path.startsWith('./') ||
        value.toString().length > 4096 ||
        _privateField(field, title, value)) {
      edits.remove(field.path);
      return;
    }
    edits[field.path] = (
      id: field.id,
      kind: field.kind,
      title: title,
      value: value,
    );
  }

  void checkEdits() {
    final fields = session.root!.tree
        .where((n) => _ProviderFormState.inputs.contains(n.kind))
        .toList();
    // A provider can replace the schema or normalize a value in a later frame.
    edits.removeWhere((path, edit) {
      final field = fields.where((n) => n.path == path).singleOrNull;
      return field == null ||
          field.id != edit.id ||
          field.kind != edit.kind ||
          label(field) != edit.title ||
          bound(path, null) != edit.value;
    });
    pendingEdits.removeWhere((path, edit) => bound(path, null) == edit.value);
  }

  UcxNode? compatibleField(String path, _FormEdit edit) {
    final field = session.root!.tree
        .where(
          (n) => n.path == path && _ProviderFormState.inputs.contains(n.kind),
        )
        .singleOrNull;
    if (field == null ||
        field.id != edit.id ||
        field.kind != edit.kind ||
        label(field) != edit.title ||
        disabled(field) ||
        _privateField(field, edit.title, bound(path, null))) {
      return null;
    }
    final value = edit.value, props = field.props;
    if (value is num &&
        (props['min'] is num && value < props['min'] ||
            props['max'] is num && value > props['max'])) {
      return null;
    }
    if (value is String &&
        (props['required'] == true && value.isEmpty ||
            props['maxLength'] is int && value.length > props['maxLength'])) {
      return null;
    }
    return field;
  }

  Future<void> restoreEdit(String path, _FormEdit edit) async {
    if (!active || reviewing || awaiting || !session.ready) return;
    final field = compatibleField(path, edit);
    if (field == null) return;
    final epoch = generation, revision = session.revision;
    reviewEdit(true);
    final accepted = await confirm(
      context,
      'Restore ${edit.title}?',
      '${widget.workspace} · ${widget.name} ${widget.version}\n'
          'Current · ${bound(path, null) ?? "—"}\nPrevious · ${edit.value}\n\n'
          'Send only this field to the connected provider. No launch or other action will be repeated.',
    );
    if (!mounted || !active || generation != epoch) return;
    reviewEdit(false);
    if (!accepted) return;
    if (session.revision != revision ||
        compatibleField(path, edit) != field ||
        pendingEdits[path] != edit) {
      notice(context, 'The form changed. Review the field again.');
      return;
    }
    controllers[path]?.text = edit.value.toString();
    update(field, edit.value);
  }

  Widget editRecovery() => SettingsSection('Before the disconnect', [
    const Text(
      'Review each field before sending it again. Other values come from the new form.',
    ),
    for (final entry in pendingEdits.entries)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(entry.value.title),
        subtitle: compatibleField(entry.key, entry.value) == null
            ? const Text('No matching editable field')
            : null,
        trailing: OutlinedButton(
          onPressed:
              reviewing ||
                  awaiting ||
                  compatibleField(entry.key, entry.value) == null
              ? null
              : () => restoreEdit(entry.key, entry.value),
          child: const Text('Review'),
        ),
      ),
    Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: reviewing || awaiting ? null : discardEdits,
        child: const Text('Discard previous edits'),
      ),
    ),
  ]);
}
