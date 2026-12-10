/// Off web, app storage is never evicted, so there is nothing to request.
Future<bool> requestPersistentStorage() async => true;
