import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../providers/image_manager_provider.dart';
import '../../services/image_storage_service.dart';

/// A widget for displaying images from either a URL or local storage.
class AppImageWidget extends StatelessWidget {
  /// The URL of the image to display.
  final String? imageUrl;
  
  /// The ID of the locally stored image to display.
  final String? imageId;
  
  /// The width of the image.
  final double? width;
  
  /// The height of the image.
  final double? height;
  
  /// How to fit the image within its bounds.
  final BoxFit fit;
  
  /// A widget to display while the image is loading.
  final Widget? placeholder;
  
  /// A widget to display if the image fails to load.
  final Widget? errorWidget;

  /// Creates a new AppImageWidget.
  const AppImageWidget({
    super.key,
    this.imageUrl,
    this.imageId,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.errorWidget,
  });

  static int? _cacheSize(double? logical, double dpr) {
    if (logical == null || !logical.isFinite || logical <= 0) return null;
    return (logical * dpr).round();
  }

  @override
  Widget build(BuildContext context) {
    // Compute cache dimensions for memory-efficient image decoding
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Only a finite size can set the decode size; callers often pass
    // double.infinity to fill the available width.
    final int? cw = _cacheSize(width, dpr);
    final int? ch = _cacheSize(height, dpr);

    // Default placeholder and error widgets
    final defaultPlaceholder = Container(
      color: Colors.grey[300],
      child: const Center(
        child: CircularProgressIndicator(),
      ),
    );

    final defaultErrorWidget = Container(
      color: Colors.grey[300],
      child: const Center(
        child: Icon(
          Icons.broken_image,
          size: 48,
          color: Colors.grey,
        ),
      ),
    );

    // If we have an imageId, try to load from local storage
    if (imageId != null) {
      return Consumer<ImageManagerProvider>(
        builder: (context, imageManager, _) {
          final image = imageManager.getImageById(imageId!);

          if (image != null) {
            // Web images kept in IndexedDB (see ImageStorageService).
            if (ImageStorageService.isStoredInIdb(image)) {
              return FutureBuilder<Uint8List?>(
                future: imageManager.loadImageBytes(image),
                initialData: imageManager.loadedImageBytes(image),
                builder: (context, snapshot) {
                  final bytes = snapshot.data;
                  if (bytes == null &&
                      snapshot.connectionState != ConnectionState.done) {
                    return placeholder ?? defaultPlaceholder;
                  }
                  if (bytes != null) {
                    return Image.memory(
                      bytes,
                      width: width,
                      height: height,
                      fit: fit,
                      cacheWidth: cw,
                      cacheHeight: ch,
                      gaplessPlayback: true,
                      errorBuilder: (context, error, stackTrace) =>
                          errorWidget ?? defaultErrorWidget,
                    );
                  }
                  // Bytes missing: the original link may still work.
                  final url = image.originalUrl;
                  if (url != null && url.isNotEmpty) {
                    return Image.network(
                      url,
                      width: width,
                      height: height,
                      fit: fit,
                      cacheWidth: cw,
                      cacheHeight: ch,
                      errorBuilder: (context, error, stackTrace) =>
                          errorWidget ?? defaultErrorWidget,
                    );
                  }
                  return errorWidget ?? defaultErrorWidget;
                },
              );
            }

            // On web, we can't use Image.file
            if (kIsWeb) {
              // If the image has an original URL, use that
              if (image.originalUrl != null && image.originalUrl!.isNotEmpty) {
                return Image.network(
                  image.originalUrl!,
                  width: width,
                  height: height,
                  fit: fit,
                  cacheWidth: cw,
                  cacheHeight: ch,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return placeholder ?? defaultPlaceholder;
                  },
                  errorBuilder: (context, error, stackTrace) {
                    return errorWidget ?? defaultErrorWidget;
                  },
                );
              } else if (image.localPath.startsWith('http') || image.localPath.startsWith('blob:')) {
                // If the localPath is actually a URL (which happens on web), use that
                return Image.network(
                  image.localPath,
                  width: width,
                  height: height,
                  fit: fit,
                  cacheWidth: cw,
                  cacheHeight: ch,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return placeholder ?? defaultPlaceholder;
                  },
                  errorBuilder: (context, error, stackTrace) {
                    return errorWidget ?? defaultErrorWidget;
                  },
                );
              } else {
                // No valid URL available
                return errorWidget ?? defaultErrorWidget;
              }
            } else {
              // On native platforms, we can use Image.file
              return Image.file(
                File(image.localPath),
                width: width,
                height: height,
                fit: fit,
                cacheWidth: cw,
                cacheHeight: ch,
                errorBuilder: (context, error, stackTrace) {
                  return errorWidget ?? defaultErrorWidget;
                },
              );
            }
          }

          // Fallback to URL if available
          if (imageUrl != null) {
            return Image.network(
              imageUrl!,
              width: width,
              height: height,
              fit: fit,
              cacheWidth: cw,
              cacheHeight: ch,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                return placeholder ?? defaultPlaceholder;
              },
              errorBuilder: (context, error, stackTrace) {
                return errorWidget ?? defaultErrorWidget;
              },
            );
          }

          // No image available
          return errorWidget ?? defaultErrorWidget;
        },
      );
    }

    // If we only have a URL, load from network
    if (imageUrl != null) {
      return Image.network(
        imageUrl!,
        width: width,
        height: height,
        fit: fit,
        cacheWidth: cw,
        cacheHeight: ch,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return placeholder ?? defaultPlaceholder;
        },
        errorBuilder: (context, error, stackTrace) {
          return errorWidget ?? defaultErrorWidget;
        },
      );
    }

    // No image source provided
    return errorWidget ?? defaultErrorWidget;
  }
}
