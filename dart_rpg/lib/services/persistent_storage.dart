/// Asks the browser not to clear this site's storage (game saves and images
/// in IndexedDB) when the device runs low on space. Does nothing off web.
library;

export 'persistent_storage_stub.dart'
    if (dart.library.js_interop) 'persistent_storage_web.dart';
