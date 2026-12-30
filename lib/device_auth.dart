import 'dart:io';

import 'package:local_auth/local_auth.dart';

import 'cloud.dart';

typedef DeviceAuthentication = Future<bool> Function(String reason);

Future<bool> authenticateKeyCopy(String reason) =>
    _verify(reason, 'copy-private-key');
Future<bool> authenticateStartup(String reason) => _verify(reason, 'unlock');

Future<bool> _verify(String reason, String action) async {
  try {
    if (Platform.isLinux) {
      // Identify this process to polkit without relying on a reusable PID.
      final stat = await File('/proc/self/stat').readAsString();
      final start = stat.substring(stat.lastIndexOf(')') + 2).split(' ')[19];
      final status = await File('/proc/self/status').readAsString();
      final uid = RegExp(
        r'^Uid:\s+(\d+)',
        multiLine: true,
      ).firstMatch(status)![1]!;
      final result = await Process.run('/usr/bin/pkcheck', [
        '--action-id',
        'dk.sdu.ucloud.$action',
        '--process',
        '$pid,$start,$uid',
        '--allow-user-interaction',
      ]);
      if (result.exitCode == 0) return true;
      if (result.exitCode == 3) return false;
      throw const FormatException();
    }
    return await LocalAuthentication().authenticate(localizedReason: reason);
  } on LocalAuthException catch (error) {
    if (error.code == LocalAuthExceptionCode.userCanceled ||
        error.code == LocalAuthExceptionCode.systemCanceled) {
      return false;
    }
  } catch (_) {
    // No password collection or fallback if the platform is unavailable.
  }
  throw Problem(
    Platform.isLinux
        ? 'Device verification unavailable. Install the UCloud package with its polkit policy and use an active desktop session.'
        : 'Device verification unavailable. Check your device sign-in settings and try again.',
  );
}
