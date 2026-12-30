import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'key_backup.dart';
import 'key_import.dart';

Future<String?> readIdentity(BuildContext context, String input) =>
    importIdentity(
      input,
      () => askPassphrase(context, restore: true, importing: true),
    );

Future<String?> askPassphrase(
  BuildContext context, {
  required bool restore,
  bool importing = false,
  String? fingerprint,
}) {
  var phrase = '', repeat = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final ready = restore
            ? phrase.isNotEmpty
            : validPassphrase(phrase) && phrase == repeat;
        void accept() {
          if (ready) Navigator.pop(context, phrase);
        }

        return AlertDialog(
          scrollable: true,
          title: Text(
            importing
                ? 'Unlock private key'
                : restore
                ? 'Unlock key backup'
                : 'Export private key',
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fingerprint != null) ...[
                  Text(fingerprint),
                  const SizedBox(height: 12),
                ],
                Text(
                  importing
                      ? 'Enter the key passphrase once. If you save the key, this device stores an unlocked copy in secure storage. The passphrase is never saved.'
                      : restore
                      ? 'Enter the backup passphrase to restore this key pair on this device.'
                      : 'Save an encrypted .ucssh backup. Anyone with the file and passphrase can use this key. Keep the passphrase separately. It cannot be reset.',
                ),
                const SizedBox(height: 16),
                TextField(
                  autofocus: true,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  textInputAction: restore
                      ? TextInputAction.done
                      : TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: importing
                        ? 'Key passphrase'
                        : 'Backup passphrase',
                    helperText: restore ? null : 'Use at least 12 characters.',
                    errorText: !restore && utf8.encode(phrase).length > 1024
                        ? 'Passphrase too long'
                        : null,
                  ),
                  onChanged: (value) => update(() => phrase = value),
                  onSubmitted: restore ? (_) => accept() : null,
                ),
                if (!restore)
                  TextField(
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    enableIMEPersonalizedLearning: false,
                    decoration: InputDecoration(
                      labelText: 'Confirm passphrase',
                      errorText: repeat.isNotEmpty && phrase != repeat
                          ? 'Passphrases do not match'
                          : null,
                    ),
                    onChanged: (value) => update(() => repeat = value),
                    onSubmitted: (_) => accept(),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: ready ? accept : null,
              child: Text(restore ? 'Unlock' : 'Verify and export'),
            ),
          ],
        );
      },
    ),
  );
}

/// Only ciphertext can reach the file picker or the mobile share sheet.
Future<String?> saveKeyBackup(BuildContext context, String backup) async {
  if (!backup.startsWith(backupPrefix)) throw const FormatException();
  const name = 'UCloud-SSH.ucssh';
  if (!Platform.isAndroid && !Platform.isIOS) {
    final where = await getSaveLocation(suggestedName: name);
    if (where == null || !context.mounted) return null;
    final target = File(where.path);
    // Never truncate an existing private key or follow a destination symlink.
    try {
      await target.create(exclusive: true);
    } on FileSystemException {
      return 'Choose a new file name in a writable folder. Existing files are never replaced.';
    }
    await target.writeAsString(backup, flush: true);
    return 'Encrypted backup saved.';
  }
  final box = context.findRenderObject() as RenderBox;
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [
        XFile.fromData(
          utf8.encode(backup),
          mimeType: 'application/octet-stream',
        ),
      ],
      fileNameOverrides: [name],
      sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
    ),
  );
  return result.status == ShareResultStatus.success
      ? 'Encrypted backup shared.'
      : null;
}
