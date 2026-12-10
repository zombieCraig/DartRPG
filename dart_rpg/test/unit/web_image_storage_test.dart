import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_rpg/models/app_image.dart';
import 'package:dart_rpg/providers/image_manager_provider.dart';
import 'package:dart_rpg/services/app_database.dart';
import 'package:dart_rpg/services/image_storage_service.dart';
import 'package:dart_rpg/widgets/common/app_image_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_shim.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A 1x1 transparent PNG.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

// Web images: bytes go to IndexedDB (here idb_shim's in-memory version)
// instead of blob: links that die on reload or remote links that expire.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late ImageManagerProvider manager;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(newIdbFactoryMemory());
    manager = ImageManagerProvider(
      storageService: ImageStorageService(database: db, useIndexedDb: true),
    );
  });

  test('saved bytes survive a restart', () async {
    final image = await manager.addImageFromBytes(_png);
    expect(image, isNotNull);
    expect(image!.localPath, 'idb:${image.id}');

    // A new provider (as after a page reload) reads the list from prefs and
    // the bytes from IndexedDB.
    final reloaded = ImageManagerProvider(
      storageService: ImageStorageService(database: db, useIndexedDb: true),
    );
    await reloaded.loadImages();
    final again = reloaded.getImageById(image.id)!;
    expect(await reloaded.loadImageBytes(again), _png);
  });

  test('deleting an image removes its bytes', () async {
    final image = (await manager.addImageFromBytes(_png))!;

    expect(await manager.deleteImage(image.id), isTrue);

    expect(await db.get(AppDatabase.imagesStore, image.id), isNull);
    expect(manager.getImageById(image.id), isNull);
  });

  testWidgets('AppImageWidget shows an IndexedDB image', (tester) async {
    late AppImage image;
    // Real async (not the test's fake clock) for IndexedDB; this also
    // caches the bytes the widget will ask for.
    await tester.runAsync(() async {
      image = (await manager.addImageFromBytes(_png))!;
      await manager.loadImageBytes(image);
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: manager,
      child: MaterialApp(
        home: AppImageWidget(imageId: image.id, width: 10, height: 10),
      ),
    ));

    final shown = tester.widget<Image>(find.byType(Image));
    expect((shown.image as ResizeImage).imageProvider, isA<MemoryImage>());
  });

  test('drops old blob: images, which cannot be recovered', () async {
    final dead = AppImage(id: 'old', localPath: 'blob:http://x/123');
    final kept = (await manager.addImageFromBytes(_png))!;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'app_images', jsonEncode([dead.toJson(), kept.toJson()]));

    await manager.loadImages();

    expect(manager.images.map((i) => i.id), [kept.id]);
  });
}
