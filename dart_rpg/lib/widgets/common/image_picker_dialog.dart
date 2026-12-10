import 'dart:io';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:collection/collection.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart' as picker;
import '../../models/app_image.dart';
import '../../models/journal_entry.dart';
import '../../providers/ai_config_provider.dart';
import '../../providers/ai_image_provider.dart';
import '../../providers/game_provider.dart';
import '../../providers/image_manager_provider.dart';
import '../../services/ai_image/image_backend.dart';
import '../../utils/logging_service.dart';
import 'app_image_widget.dart';
import '../../screens/game_settings_screen.dart';
import 'app_snackbar.dart';
import 'dialog_box.dart';

/// A dialog for picking images from different sources.
class ImagePickerDialog extends StatefulWidget {
  /// The initial image URL.
  final String? initialImageUrl;
  
  /// The initial image ID.
  final String? initialImageId;
  
  /// The context object for AI image generation (e.g., Character, Location, JournalEntry).
  final dynamic contextObject;
  
  /// The context type for AI image generation (e.g., "character", "location", "journal").
  final String? contextType;

  /// Creates a new ImagePickerDialog.
  const ImagePickerDialog({
    super.key,
    this.initialImageUrl,
    this.initialImageId,
    this.contextObject,
    this.contextType,
  });

  /// Shows the image picker dialog and returns the selected image info.
  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    String? initialImageUrl,
    String? initialImageId,
    dynamic contextObject,
    String? contextType,
  }) async {
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => ImagePickerDialog(
        initialImageUrl: initialImageUrl,
        initialImageId: initialImageId,
        contextObject: contextObject,
        contextType: contextType,
      ),
    );
  }

  @override
  State<ImagePickerDialog> createState() => _ImagePickerDialogState();
}

class _ImagePickerDialogState extends State<ImagePickerDialog> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _promptController = TextEditingController();
  String? _selectedImageId;
  File? _selectedFile;
  String? _selectedImageUrl; // blob: URL for previewing a web pick
  Uint8List? _selectedBytes; // picked image's bytes on web
  AppImage? _selectedAiImage;
  List<AppImage> _generatedImages = [];
  bool _isGeneratingImages = false;
  String? _generationError;
  final LoggingService _loggingService = LoggingService();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: kIsWeb ? 3 : 4, vsync: this);

    // Initialize with existing values if provided
    if (widget.initialImageUrl != null) {
      _urlController.text = widget.initialImageUrl!;
    }

    if (widget.initialImageId != null) {
      _selectedImageId = widget.initialImageId;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _urlController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  /// Pick image from gallery
  Future<void> _pickImage() async {
    try {
      final imagePicker = picker.ImagePicker();
      final pickedFile = await imagePicker.pickImage(
        source: picker.ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );

      if (pickedFile != null) {
        if (kIsWeb) {
          // The blob: URL only lives until reload, so keep the bytes to save.
          final bytes = await pickedFile.readAsBytes();
          if (!mounted) return;
          setState(() {
            _selectedBytes = bytes;
            _selectedFile = File(''); // Dummy file for web
            _selectedImageUrl = pickedFile.path; // Store the blob URL
            _selectedImageId = null; // Clear selected saved image
          });
        } else {
          // On native platforms, we can use the file directly
          setState(() {
            _selectedFile = File(pickedFile.path);
            _selectedImageUrl = null; // Clear any previous URL
            _selectedImageId = null; // Clear selected saved image
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, 'Error picking image: $e', type: SnackType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select Image'),
      content: DialogBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            // Tabs
            TabBar(
              controller: _tabController,
              tabs: [
                const Tab(text: 'URL'),
                const Tab(text: 'Gallery'),
                const Tab(text: 'Saved'),
                if (!kIsWeb) const Tab(text: 'AI'),
              ],
            ),

            // Tab content
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // URL Tab
                  _buildUrlTab(),

                  // Gallery Tab
                  _buildGalleryTab(),

                  // Saved Tab
                  _buildSavedTab(),

                  // AI Tab (desktop only)
                  if (!kIsWeb) _buildAiTab(),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () async {
            // Return the selected image info based on the active tab
            final activeTab = _tabController.index;

            if (activeTab == 0 && _urlController.text.isNotEmpty) {
              // URL tab
              Navigator.pop(context, {
                'type': 'url',
                'url': _urlController.text,
              });
            } else if (activeTab == 1 && _selectedFile != null) {
              // Gallery tab
              if (kIsWeb && _selectedBytes != null) {
                // Save the bytes now (IndexedDB) and hand back the saved image.
                final imageManagerProvider =
                    Provider.of<ImageManagerProvider>(context, listen: false);
                final saved = await imageManagerProvider
                    .addImageFromBytes(_selectedBytes!);
                if (!context.mounted) return;
                if (saved == null) {
                  showAppSnackBar(context, 'Failed to save image',
                      type: SnackType.error);
                  return;
                }
                Navigator.pop(context, {
                  'type': 'saved',
                  'imageId': saved.id,
                });
              } else {
                // On native platforms, return the file
                Navigator.pop(context, {
                  'type': 'file',
                  'file': _selectedFile,
                });
              }
            } else if (activeTab == 2 && _selectedImageId != null) {
              // Saved tab
              Navigator.pop(context, {
                'type': 'saved',
                'imageId': _selectedImageId,
              });
            } else if (activeTab == 3 && _selectedAiImage != null) {
              // AI tab: generated images are saved as soon as they arrive.
              Navigator.pop(context, {
                'type': 'saved',
                'imageId': _selectedAiImage!.id,
              });
            } else {
              // No valid selection
              showAppSnackBar(context, 'Please select an image', type: SnackType.error);
            }
          },
          child: const Text('Select'),
        ),
      ],
    );
  }

  /// Build the URL tab
  Widget _buildUrlTab() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          TextField(
            controller: _urlController,
            decoration: const InputDecoration(
              labelText: 'Image URL',
              hintText: 'https://example.com/image.jpg',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          if (_urlController.text.isNotEmpty)
            Expanded(
              child: Image.network(
                _urlController.text,
                fit: BoxFit.contain,
                cacheWidth: (400 * MediaQuery.devicePixelRatioOf(context)).toInt(),
                errorBuilder: (context, error, stackTrace) {
                  return const Center(
                    child: Text('Invalid image URL'),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  /// Build the Gallery tab
  Widget _buildGalleryTab() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        children: [
          ElevatedButton.icon(
            icon: const Icon(Icons.photo_library),
            label: const Text('Pick from Gallery'),
            onPressed: _pickImage,
          ),
          const SizedBox(height: 16),
          if (_selectedFile != null)
            Expanded(
              child: _buildImagePreview(_selectedFile),
            ),
        ],
      ),
    );
  }

  /// Build the Saved tab
  Widget _buildSavedTab() {
    return Consumer<ImageManagerProvider>(
      builder: (context, imageManager, _) {
        if (imageManager.images.isEmpty) {
          return const Center(
            child: Text('No saved images'),
          );
        }

        return GridView.builder(
          padding: const EdgeInsets.all(8.0),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8.0,
            mainAxisSpacing: 8.0,
          ),
          itemCount: imageManager.images.length,
          itemBuilder: (context, index) {
            final image = imageManager.images[index];
            final isSelected = image.id == _selectedImageId;

            return GestureDetector(
              onTap: () {
                setState(() {
                  _selectedImageId = image.id;
                });
              },
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                    width: 3.0,
                  ),
                ),
                child: _buildAppImagePreview(image, isSelected),
              ),
            );
          },
        );
      },
    );
  }
  
  /// Build the AI tab
  Widget _buildAiTab() {
    // Get providers for AI image generation
    final aiConfigProvider = Provider.of<AiConfigProvider>(context, listen: false);
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final aiImageProvider = Provider.of<AiImageProvider>(context, listen: false);

    // Check if AI image generation is available
    final isAiAvailable = aiConfigProvider.isAiImageGenerationAvailable();
    
    if (!isAiAvailable) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.image_not_supported,
                size: 64,
                color: Colors.grey,
              ),
              const SizedBox(height: 16),
              const Text(
                'AI Image Generation is not available',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Turn on AI Image Generation in Game Settings and connect '
                'an image provider, such as an OpenRouter account.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.settings),
                label: const Text('Go to Settings'),
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const GameSettingsScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }
    
    // Generate a context-aware prompt if contextObject and contextType are provided
    if (_promptController.text.isEmpty && widget.contextObject != null && widget.contextType != null) {
      _promptController.text = aiImageProvider.generateContextAwarePrompt(
        widget.contextObject,
        widget.contextType!,
        gameProvider.currentGame,
      );
    }
    
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Prompt input
          TextField(
            controller: _promptController,
            decoration: const InputDecoration(
              labelText: 'Prompt',
              hintText: 'Describe the image you want to generate',
              border: OutlineInputBorder(),
            ),
            maxLines: 2, // Reduced from 3 to 2 to save space
          ),
          
          const SizedBox(height: 8), // Reduced from 16 to 8
          
          // Generate button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.auto_awesome),
              label: Text(_generatedImages.isEmpty ? 'Generate Image' : 'Generate Another'),
              onPressed: _isGeneratingImages ? null : () => _generateImages(context),
            ),
          ),
          
          const SizedBox(height: 8), // Reduced from 16 to 8
          
          // Loading indicator or error message
          if (_isGeneratingImages)
            const Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Generating...'),
                ],
              ),
            )
          else if (_generationError != null)
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.red),
              ),
              child: Text(
                _generationError!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          
          // Generated images
          if (_generatedImages.isNotEmpty) ...[
            const SizedBox(height: 8), // Reduced from 16 to 8
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Generated Images',
                  style: TextStyle(
                    fontSize: 14, // Reduced from 16 to 14
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Select an image',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4), // Reduced from 8 to 4
            Expanded(
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 1.0, // Ensure square cells
                ),
                itemCount: _generatedImages.length,
                itemBuilder: (context, index) {
                  final image = _generatedImages[index];
                  final isSelected = _selectedAiImage?.id == image.id;
                  
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedAiImage = image;
                      });
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      child: _buildAppImagePreview(image, isSelected),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
  
  /// Build an image preview for a File
  Widget _buildImagePreview(File? file) {
    if (file == null) return const SizedBox();
    
    if (kIsWeb) {
      // On web, we can't use Image.file directly
      // Instead, we use the URL we stored when picking the image
      if (_selectedImageUrl != null) {
        return Image.network(
          _selectedImageUrl!,
          fit: BoxFit.contain,
          cacheWidth: (400 * MediaQuery.devicePixelRatioOf(context)).toInt(),
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return Center(
              child: CircularProgressIndicator(
                value: loadingProgress.expectedTotalBytes != null
                    ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                    : null,
              ),
            );
          },
          errorBuilder: (context, error, stackTrace) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.broken_image,
                    size: 64,
                    color: Colors.grey,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Error loading image',
                    style: TextStyle(
                      color: Colors.grey[600],
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      } else {
        // No URL available yet
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.image,
                size: 64,
                color: Colors.grey,
              ),
              const SizedBox(height: 8),
              Text(
                'Image selected',
                style: TextStyle(
                  color: Colors.grey[600],
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        );
      }
    } else {
      // On native platforms, we can use Image.file
      return Image.file(
        file,
        fit: BoxFit.contain,
        cacheWidth: (400 * MediaQuery.devicePixelRatioOf(context)).toInt(),
        errorBuilder: (context, error, stackTrace) {
          return const Center(
            child: Icon(Icons.broken_image),
          );
        },
      );
    }
  }
  
  /// Build an image preview for an AppImage
  Widget _buildAppImagePreview(AppImage image, bool isSelected) {
    return AppImageWidget(
      imageId: image.id,
      fit: BoxFit.cover,
      errorWidget: Center(
        child: Icon(
          Icons.broken_image,
          color: isSelected
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outline,
        ),
      ),
    );
  }

  /// The picture of the first character linked to the journal entry being
  /// illustrated, used as a reference by models that accept one.
  Future<Uint8List?> _referenceImageBytes(
      GameProvider gameProvider, ImageManagerProvider images) async {
    final entry = widget.contextObject;
    if (entry is! JournalEntry || entry.linkedCharacterIds.isEmpty) return null;
    final character = gameProvider.currentGame?.characters
        .firstWhereOrNull((c) => c.id == entry.linkedCharacterIds.first);
    final imageId = character?.imageId;
    if (imageId == null || imageId.isEmpty) return null;
    final image = images.getImageById(imageId);
    if (image == null) return null;
    try {
      if (kIsWeb) return await images.loadImageBytes(image);
      return await File(image.localPath).readAsBytes();
    } catch (e) {
      _loggingService.warning('Could not read reference image: $e',
          tag: 'ImagePickerDialog');
      return null;
    }
  }

  /// Generates one image and adds it to the list. Each press makes one
  /// more image, so the player only pays for what they ask for.
  Future<void> _generateImages(BuildContext context) async {
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final aiImageProvider = Provider.of<AiImageProvider>(context, listen: false);
    final imageManagerProvider =
        Provider.of<ImageManagerProvider>(context, listen: false);
    final config = gameProvider.currentGame?.aiConfig;
    final prompt = _promptController.text.trim();

    if (config == null) return;
    if (prompt.isEmpty) {
      setState(() => _generationError = 'Please enter a prompt');
      return;
    }

    setState(() {
      _isGeneratingImages = true;
      _generationError = null;
    });

    try {
      final reference =
          await _referenceImageBytes(gameProvider, imageManagerProvider);
      final result = await aiImageProvider.generate(config, prompt,
          referenceImage: reference);
      final saved = await imageManagerProvider.addImageFromBytes(
        result.image.bytes,
        metadata: {
          'usage': 'ai_generated',
          'prompt': prompt,
          'provider': config.aiImageProvider,
          'model': result.model,
          'source': 'ai',
        },
      );
      if (saved == null) {
        throw const ImageGenerationException(
            'The image was generated but could not be saved.');
      }
      if (!mounted) return;
      setState(() {
        _generatedImages = [saved, ..._generatedImages];
        _selectedAiImage = saved;
        _isGeneratingImages = false;
      });
    } catch (e) {
      _loggingService.error('Image generation failed',
          tag: 'ImagePickerDialog', error: e);
      if (!mounted) return;
      setState(() {
        _isGeneratingImages = false;
        _generationError = e is ImageGenerationException
            ? e.message
            : 'Failed to generate the image: $e';
      });
    }
  }
}
