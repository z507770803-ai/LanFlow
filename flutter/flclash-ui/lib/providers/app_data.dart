import 'dart:io';

import 'package:lan_flow/common/common.dart';
import 'package:lan_flow/database/database.dart';
import 'package:lan_flow/database/usage.dart';
import 'package:lan_flow/enum/enum.dart';
import 'package:lan_flow/plugins/service.dart';

Future<void> clearAppData() async {
  await preferences.clearPreferences();
  try {
    await database.close();
  } catch (error) {
    // Drift rethrows a failed open from close; that file still has to go.
    commonPrint.log(
      'close database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  try {
    await usageDatabase.close();
  } catch (error) {
    commonPrint.log(
      'close usage database failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  for (final path in [
    await appPath.databasePath,
    await appPath.usageDatabasePath,
  ]) {
    await File(path).safeDelete(recursive: true);
    await File('$path-wal').safeDelete(recursive: true);
    await File('$path-shm').safeDelete(recursive: true);
  }
  await Directory(await appPath.profilesPath).safeDelete(recursive: true);
  await service?.clearUsage();
}
