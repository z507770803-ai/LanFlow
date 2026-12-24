import 'dart:typed_data';

import 'package:lan_flow/enum/enum.dart';
import 'package:lan_flow/models/models.dart';
import 'package:lan_flow/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads the open connections into the log, after its last poll's samples.
void pollConnections(WidgetRef ref) {
  final open = ref.read(coreStatusProvider) == CoreStatus.connected
      ? ref.read(connectionBookProvider).read()
      : (trackers: const <TrackerInfo>[], details: Int64List(0));
  ref
      .read(requestsProvider.notifier)
      .poll(open.trackers, open.details, DateTime.now());
}
