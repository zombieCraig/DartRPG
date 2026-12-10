import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../models/app_image.dart';
import '../utils/logging_service.dart';
import 'app_database.dart';

/// A service for storing and managing images.
///
/// On web there is no file system, so image bytes go to IndexedDB and the
/// image's [AppImage.localPath] is `idb:<id>`.
class ImageStorageService {
  /// [useIndexedDb] defaults to web; tests set it with an in-memory
  /// [database].
  ImageStorageService({AppDatabase? database, bool? useIndexedDb})
      : _database = database,
        _useIdb = useIndexedDb ?? kIsWeb;

  final LoggingService _loggingService = LoggingService();
  final AppDatabase? _database;
  final bool _useIdb;
  AppDatabase get _db => _database ?? AppDatabase.web;

  static const String idbPrefix = 'idb:';

  /// Whether [image]'s bytes are stored in IndexedDB.
  static bool isStoredInIdb(AppImage image) =>
      image.localPath.startsWith(idbPrefix);

  /// Reads the bytes of an image stored in IndexedDB, or null if missing.
  Future<Uint8List?> loadBytes(AppImage image) async {
    if (!isStoredInIdb(image)) return null;
    try {
      final value = await _db.get(AppDatabase.imagesStore, image.id);
      return value is Uint8List ? value : null;
    } catch (e) {
      _loggingService.error('Error reading image ${image.id}: $e',
          tag: 'ImageStorageService', error: e);
      return null;
    }
  }

  /// Saves [bytes] as a new image (web: IndexedDB, elsewhere: a file).
  Future<AppImage?> saveImageBytes(
    Uint8List bytes, {
    ImageSource source = ImageSource.gallery,
    String? originalUrl,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      final id = const Uuid().v4();
      final String localPath;
      if (_useIdb) {
        await _db.put(AppDatabase.imagesStore, id, bytes);
        localPath = '$idbPrefix$id';
      } else {
        final imagesDir = await _imagesDir;
        if (imagesDir == null) return null;
        final file = File('${imagesDir.path}/$id.jpg');
        await file.writeAsBytes(bytes);
        localPath = file.path;
      }
      return AppImage(
        id: id,
        localPath: localPath,
        originalUrl: originalUrl,
        source: source,
        metadata: metadata,
      );
    } catch (e) {
      _loggingService.error('Error saving image bytes: $e',
          tag: 'ImageStorageService', error: e);
      return null;
    }
  }
  
  /// Get the application documents directory
  Future<Directory?> get _appDir async {
    if (kIsWeb) return null;
    
    try {
      return await getApplicationDocumentsDirectory();
    } catch (e) {
      _loggingService.error(
        'Error getting application documents directory: $e',
        tag: 'ImageStorageService',
        error: e,
      );
      return null;
    }
  }
  
  /// Get the images directory
  Future<Directory?> get _imagesDir async {
    if (kIsWeb) return null;
    
    try {
      final appDir = await _appDir;
      if (appDir == null) return null;
      
      final imagesDir = Directory('${appDir.path}/images');
      if (!await imagesDir.exists()) {
        await imagesDir.create(recursive: true);
      }
      return imagesDir;
    } catch (e) {
      _loggingService.error(
        'Error getting images directory: $e',
        tag: 'ImageStorageService',
        error: e,
      );
      return null;
    }
  }
  
  /// Save an image from a URL
  Future<AppImage?> saveImageFromUrl(String url, {Map<String, dynamic>? metadata}) async {
    try {
      // Download the image
      final response = await http.get(Uri.parse(url));
      if (response.statusCode != 200) {
        _loggingService.error(
          'Failed to download image from URL: $url',
          tag: 'ImageStorageService',
        );
        return null;
      }
      
      if (_useIdb) {
        // Keep the bytes: provider URLs (e.g. AI images) expire.
        return await saveImageBytes(
          response.bodyBytes,
          source: ImageSource.url,
          originalUrl: url,
          metadata: metadata,
        );
      } else {
        // Generate a unique ID
        final id = const Uuid().v4();

        // Get the images directory
        final imagesDir = await _imagesDir;
        if (imagesDir == null) return null;
        
        // Generate a unique filename
        final filename = '$id.jpg';
        
        // Save the image to the file system
        final file = File('${imagesDir.path}/$filename');
        await file.writeAsBytes(response.bodyBytes);
        
        // Create and return the AppImage object
        return AppImage(
          id: id,
          localPath: file.path,
          originalUrl: url,
          source: ImageSource.url,
          metadata: metadata,
        );
      }
    } catch (e) {
      _loggingService.error(
        'Error saving image from URL: $e',
        tag: 'ImageStorageService',
        error: e,
      );
      return null;
    }
  }
  
  /// Save an image from a file (e.g., picked from gallery)
  Future<AppImage?> saveImageFromFile(File imageFile, {Map<String, dynamic>? metadata}) async {
    try {
      // Generate a unique ID
      final id = const Uuid().v4();
      
      if (kIsWeb) {
        // No file system on web: callers use saveImageBytes instead.
        _loggingService.error('saveImageFromFile is not supported on web',
            tag: 'ImageStorageService');
        return null;
      } else {
        // Get the images directory
        final imagesDir = await _imagesDir;
        if (imagesDir == null) return null;
        
        // Generate a unique filename
        final filename = '$id.jpg';
        
        // Copy the image to the app's directory
        final file = await imageFile.copy('${imagesDir.path}/$filename');
        
        // Create and return the AppImage object
        return AppImage(
          id: id,
          localPath: file.path,
          source: ImageSource.gallery,
          metadata: metadata,
        );
      }
    } catch (e) {
      _loggingService.error(
        'Error saving image from file: $e',
        tag: 'ImageStorageService',
        error: e,
      );
      return null;
    }
  }
  
  /// Delete an image
  Future<bool> deleteImage(AppImage image) async {
    try {
      if (_useIdb) {
        if (isStoredInIdb(image)) {
          await _db.delete(AppDatabase.imagesStore, image.id);
        }
        return true;
      } else {
        // Delete the image file
        final file = File(image.localPath);
        if (await file.exists()) {
          await file.delete();
        }
        
        // Delete the thumbnail if it exists
        if (image.thumbnailPath != null) {
          final thumbnailFile = File(image.thumbnailPath!);
          if (await thumbnailFile.exists()) {
            await thumbnailFile.delete();
          }
        }
        
        return true;
      }
    } catch (e) {
      _loggingService.error(
        'Error deleting image: $e',
        tag: 'ImageStorageService',
        error: e,
      );
      return false;
    }
  }
}
