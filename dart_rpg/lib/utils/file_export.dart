import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

/// Result of [saveTextFile].
class FileExportResult {
  /// True if the file was written (or, on web, the download was started).
  final bool saved;

  /// Where the file was written. Always null on web, where the browser
  /// handles the download location.
  final String? path;

  const FileExportResult({required this.saved, this.path});

  /// Human-readable description of where the file went.
  String get locationDescription =>
      path ?? (kIsWeb ? 'your downloads folder' : 'the selected location');
}

/// Replaces characters that are invalid in file names on common platforms.
String sanitizeFileName(String name) {
  final cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '_');
  return cleaned.isEmpty ? 'export' : cleaned;
}

/// Saves [content] as a UTF-8 text file on every platform.
///
/// Desktop shows a save dialog, mobile saves via the system picker, and web
/// triggers a browser download.
Future<FileExportResult> saveTextFile({
  required String fileName,
  required String content,
  String dialogTitle = 'Save File',
  List<String>? allowedExtensions,
}) async {
  final path = await FilePicker.platform.saveFile(
    dialogTitle: dialogTitle,
    fileName: sanitizeFileName(fileName),
    type: allowedExtensions != null ? FileType.custom : FileType.any,
    allowedExtensions: allowedExtensions,
    bytes: Uint8List.fromList(utf8.encode(content)),
  );
  return FileExportResult(saved: kIsWeb || path != null, path: path);
}
