import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../utils/logging_service.dart';

/// Without this, browsers treat site storage as "best effort" and may clear
/// it under storage pressure. Browsers can decline; saves still work then.
Future<bool> requestPersistentStorage() async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    final granted = (await storage.persist().toDart).toDart;
    LoggingService().info(
      granted
          ? 'Browser granted persistent storage'
          : 'Browser declined persistent storage; data may be cleared '
              'if the device runs low on space',
      tag: 'PersistentStorage',
    );
    return granted;
  } catch (e) {
    LoggingService().warning('Persistent storage request failed: $e',
        tag: 'PersistentStorage');
    return false;
  }
}
