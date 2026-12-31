part of 'main.dart';

extension _GroupManagement on _HomeState {
  Future<void> editGroup(
    VoidCallback reload, {
    Json? group,
    bool category = false,
  }) async {
    final scope = project, source = api;
    bool valid() => mounted && source == api && !api.closed && scope == project;
    final label = category ? 'category' : 'group';
    if (group != null && group['owner']?['createdBy'] != api.user) return;
    var name = group?['specification']?['title'] as String? ?? '';
    var description = group?['specification']?['description'] as String? ?? '';
    final form = GlobalKey<FormState>();
    final ok = await reviewed(
      '${group == null ? "Create" : "Update"} $label',
      'Application $label',
      () async {
        await _requirePrivateApps(source, scope);
        if (!valid()) throw Problem('Workspace changed.');
        if (group != null) {
          final fresh = await source.request(
            'hpc/apps/retrieveCustomGroup',
            project: scope,
            query: {'id': '${group["id"]}'},
          );
          if (!valid() ||
              fresh['id'] != group['id'] ||
              fresh['owner']?['createdBy'] != source.user ||
              !const DeepCollectionEquality().equals(
                group['specification'],
                fresh['specification'],
              )) {
            throw Problem('The group changed. Refresh first.');
          }
        }
        await source.request(
          'hpc/apps/${group == null
              ? category
                    ? "createCustomCategory"
                    : "createCustomGroup"
              : "updateCustomGroup"}',
          project: scope,
          body: group == null
              ? {
                  'specification': {'title': name, 'description': description},
                }
              : {
                  'id': group['id'],
                  'newTitle': name,
                  'newDescription': description,
                },
        );
      },
      check: () => form.currentState?.validate() == true,
      options: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              autofocus: true,
              initialValue: name,
              decoration: const InputDecoration(labelText: 'Title'),
              onChanged: (v) => name = v.trim(),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Enter a title.' : null,
            ),
            TextFormField(
              initialValue: description,
              decoration: const InputDecoration(labelText: 'Description'),
              minLines: 2,
              maxLines: 4,
              onChanged: (v) => description = v,
            ),
          ],
        ),
      ),
    );
    if (ok && valid()) reload();
  }
}

extension _PrivatePlacement on _PrivateEditorState {
  Future<void> choosePlacement(bool category) async {
    final field = category ? 'categoryId' : 'groupId',
        name = category ? 'category' : 'group';
    try {
      final options = await home.api.list(
        'hpc/apps/${category ? "browseCustomCategories" : "browseCustomGroups"}',
        project: widget.scope,
      );
      if (!mounted || !active || checking) return;
      final choice = await showDialog<(int, String)>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text('Application $name'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, (0, 'Default')),
              child: const Text('Default'),
            ),
            for (final item in options)
              if (item['id'] is int && (!category || _edits(item)))
                SimpleDialogOption(
                  onPressed: () =>
                      Navigator.pop(c, (item['id'] as int, _specName(item))),
                  child: Text(_specName(item)),
                ),
          ],
        ),
      );
      if (choice == null || !active || checking) return;
      chosen[field] = choice;
      reset();
    } catch (_) {
      if (mounted) notice(context, 'Could not load available $name options.');
    }
  }

  Future<void> previewVersion() async {
    try {
      final value = privateApplication(source.text);
      await _details(context, 'Version preview', {
        'Application': value['name'],
        'Version': value['version'],
        'Provider': provider,
        'Visibility': 'Private',
        'Group': placement['groupId'],
        'Category': placement['categoryId'],
        'Flavor': placement['flavorName'],
        'Image': value['software']?['image'],
        'Parameters': (value['parameters'] as Json?)?.keys.join(', '),
        'Invocation template': value['invocation']?.toString(),
        'Validation': validated ? 'Provider checked' : 'Local preview only',
      });
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }

  Future<void> originalAction(bool remove) async {
    if (!active ||
        checking ||
        widget.original == null ||
        source.text != widget.initial) {
      return;
    }
    final before = privateApplication(widget.initial),
        scope = widget.scope,
        original = widget.original!;
    final published = original['publishedToProject'] as bool;
    final target = {
      'name': before['name'] as String,
      'version': before['version'] as String,
      'serviceProvider': provider,
    };
    final action = remove
        ? 'Delete version'
        : published
        ? 'Make private'
        : 'Share with project';
    if (remove &&
        await _input(
              context,
              'Delete existing version',
              'Type ${before["name"]} to continue',
            ) !=
            before['name']) {
      return;
    }
    if (!active) return;
    final success = await home.reviewed(
      action,
      _describe([
        ...target.values,
        remove
            ? 'This removes the existing version.'
            : published
            ? 'Project members will lose access.'
            : 'Project members will be able to use this version.',
      ]),
      () async {
        await _requirePrivateApps(home.api, scope);
        if (!active) throw Problem('Workspace changed.');
        final src = await home.api.request(
          'hpc/apps/retrieveEditorSource',
          project: scope,
          query: {...target, 'kind': 'CUSTOM', 'intent': 'EDIT'},
        );
        if (!active ||
            !const DeepCollectionEquality().equals(src['custom'], original) ||
            privateVersionSource(
                  src['source'],
                  target['name']!,
                  target['version']!,
                ) !=
                widget.initial) {
          throw Problem('The original version changed. Reload first.');
        }
        if (!remove && !published) {
          final access = await home.api.request(
            'hpc/apps/retrieveEditorEligibility',
            project: scope,
          );
          if (!active || access['canPublish'] != true) {
            throw Problem('Project sharing is unavailable.');
          }
        }
        await home.api.request(
          'hpc/apps/${remove ? "deleteCustom" : "updateCustom"}',
          project: scope,
          body: {...target, if (!remove) 'publishedToProject': !published},
        );
      },
    );
    if (success && mounted) Navigator.pop(context, true);
  }
}
