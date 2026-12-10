import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/game_provider.dart';
import '../models/journal_entry.dart';
import '../models/character.dart';
import '../models/faction.dart';
import '../models/location.dart';
import '../utils/logging_service.dart';
import '../widgets/journal/journal_entry_editor.dart';
import '../widgets/journal/linked_items_summary.dart';
import '../widgets/journal/journal_entry_viewer.dart';
import '../widgets/journal/journal_detail_dialogs.dart';
import '../widgets/journal/quick_add_dialogs.dart';
import '../widgets/journal/quick_roll_panel.dart';
import '../widgets/journal/linked_items_manager.dart';
import '../widgets/journal/autocomplete_system.dart';
import '../widgets/oracles/oracle_dialog.dart';
import '../widgets/character/dialogs/character_edit_dialog.dart';
import 'quests_screen.dart';
import '../widgets/common/app_snackbar.dart';
import '../widgets/journal/journal_insert_target.dart';

// Custom intents for keyboard shortcuts
class QuestsIntent extends Intent {
  const QuestsIntent();
}

class MovesIntent extends Intent {
  const MovesIntent();
}

class NewEntryIntent extends Intent {
  const NewEntryIntent();
}

class CombatIntent extends Intent {
  const CombatIntent();
}

class JournalEntryScreen extends StatefulWidget {
  final String? entryId;
  final String? sourceScreen;
  final bool hideAppBarBackButton;

  const JournalEntryScreen({
    super.key, 
    this.entryId, 
    this.sourceScreen,
    this.hideAppBarBackButton = false,
  });

  @override
  State<JournalEntryScreen> createState() => _JournalEntryScreenState();
}

class _JournalEntryScreenState extends State<JournalEntryScreen> {
  bool _isEditing = false;
  bool _quickRollPanelOpen = false;
  String _content = '';
  String? _richContent;
  List<String> _linkedCharacterIds = [];
  List<String> _linkedLocationIds = [];
  List<String> _linkedFactionIds = [];
  List<MoveRoll> _moveRolls = [];
  List<OracleRoll> _oracleRolls = [];
  List<String> _embeddedImages = [];
  Timer? _autoSaveTimer;
  
  /// Adds an oracle roll to the journal entry.
  void addOracleRoll(OracleRoll oracleRoll) {
    setState(() {
      _oracleRolls.add(oracleRoll);
    });
  }
  
  // Controller for the journal entry editor
  final TextEditingController _editorController = TextEditingController();
  
  // Linked items manager
  late LinkedItemsManager _linkedItemsManager;
  
  // Autocomplete system
  late AutocompleteSystem _autocompleteSystem;

  // Lets dialogs opened from links (outside this widget tree) add to this entry.
  late final JournalInsertTarget _insertTarget = JournalInsertTarget(
    insertText: _insertTextAtCursor,
    addOracleRoll: addOracleRoll,
    isActive: () => mounted && _isEditing,
    currentText: () => _editorController.text,
  );

  /// Inserts text at the cursor and schedules an autosave.
  void _insertTextAtCursor(String text) {
    JournalEntryEditor.insertTextAtCursor(_editorController, text);
    setState(() {
      _content = _editorController.text;
    });
    _startAutoSaveTimer();
  }
  
  @override
  void initState() {
    super.initState();
    _isEditing = widget.entryId == null;
    JournalInsertTarget.register(_insertTarget);
    
    // Initialize the linked items manager
    _linkedItemsManager = LinkedItemsManager(
      linkedCharacterIds: _linkedCharacterIds,
      linkedLocationIds: _linkedLocationIds,
      linkedFactionIds: _linkedFactionIds,
      moveRolls: _moveRolls,
      oracleRolls: _oracleRolls,
      embeddedImages: _embeddedImages,
    );

    // Initialize the autocomplete system
    _autocompleteSystem = AutocompleteSystem();
    
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadEntry();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _gameProvider = Provider.of<GameProvider>(context, listen: false);
  }

  GameProvider? _gameProvider;

  @override
  void dispose() {
    JournalInsertTarget.unregister(_insertTarget);
    _autoSaveTimer?.cancel();
    // Fire-and-forget save for any remaining unsaved content (e.g., system back button)
    _saveBeforeExitSync();
    _editorController.dispose();
    _editorFocusNode.dispose();
    super.dispose();
  }

  /// Synchronous wrapper that kicks off save without awaiting.
  /// Used in dispose() where async isn't available.
  void _saveBeforeExitSync() {
    if (_isSavingBeforeExit || !_isEditing || _content.isEmpty) return;
    _isSavingBeforeExit = true;
    _autoSaveTimer?.cancel();

    try {
      // Cached: context lookups aren't allowed once the screen is disposing.
      final gameProvider = _gameProvider;
      if (gameProvider == null) return;
      final currentSession = gameProvider.currentSession;
      if (currentSession == null) return;

      if (widget.entryId != null) {
        final entry = currentSession.entries.firstWhere(
          (e) => e.id == widget.entryId,
        );
        entry.update(_content);
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        // Fire and forget — the provider persists asynchronously
        gameProvider.updateJournalEntry(widget.entryId!, _content);
      } else if (_createdEntryId != null) {
        final entry = currentSession.entries.firstWhere(
          (e) => e.id == _createdEntryId,
        );
        entry.update(_content);
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        gameProvider.updateJournalEntry(_createdEntryId!, _content);
      } else {
        // Brand new entry — create it (fire and forget)
        gameProvider.createJournalEntry(_content).then((entry) {
          entry.richContent = _richContent;
          entry.linkedCharacterIds = _linkedCharacterIds;
          entry.linkedLocationIds = _linkedLocationIds;
          entry.linkedFactionIds = _linkedFactionIds;
          entry.moveRolls = _moveRolls;
          entry.oracleRolls = _oracleRolls;
          entry.embeddedImages = _embeddedImages;
          gameProvider.saveGame();
        });
      }
    } catch (e) {
      LoggingService().error(
        'Error saving journal entry on dispose',
        tag: 'JournalEntryScreen',
        error: e,
        stackTrace: StackTrace.current,
      );
    }
  }

  bool _isSavingBeforeExit = false;

  /// Save any unsaved content before navigating away.
  Future<void> _saveBeforeExit() async {
    // Prevent concurrent save-on-exit calls
    if (_isSavingBeforeExit) return;
    _isSavingBeforeExit = true;

    // Cancel any pending autosave — we'll save immediately
    _autoSaveTimer?.cancel();

    // Nothing to save if content is empty or already in viewer mode
    if (!_isEditing || _content.isEmpty) return;

    try {
      // Cached: context lookups aren't allowed once the screen is disposing.
      final gameProvider = _gameProvider;
      if (gameProvider == null) return;
      final currentSession = gameProvider.currentSession;
      if (currentSession == null) return;

      if (widget.entryId != null) {
        // Existing entry opened for editing
        final entry = currentSession.entries.firstWhere(
          (e) => e.id == widget.entryId,
        );
        entry.update(_content);
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        await gameProvider.updateJournalEntry(widget.entryId!, _content);
      } else if (_createdEntryId != null) {
        // New entry already created by autosave — update it
        final entry = currentSession.entries.firstWhere(
          (e) => e.id == _createdEntryId,
        );
        entry.update(_content);
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        await gameProvider.updateJournalEntry(_createdEntryId!, _content);
      } else {
        // Brand new entry never saved — create it now
        final entry = await gameProvider.createJournalEntry(_content);
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        await gameProvider.saveGame();
      }
    } catch (e) {
      LoggingService().error(
        'Error saving journal entry on exit',
        tag: 'JournalEntryScreen',
        error: e,
        stackTrace: StackTrace.current,
      );
    }
  }
  
  // Open the Quick Roll panel with combat section visible
  void _openCombatInQuickRoll() {
    if (_isEditing) {
      setState(() {
        _quickRollPanelOpen = true;
      });
    }
  }

  // Show the Quests screen as an overlay so the journal state is preserved
  void _navigateToQuests(BuildContext context) {
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final game = gameProvider.currentGame;
    if (game == null) return;

    showDialog(
      context: context,
      useSafeArea: false,
      builder: (context) => Dialog.fullscreen(
        // QuestsScreen has no AppBar of its own (it's normally a tab), so
        // give the overlay a way out for touch users without a Back button.
        child: Scaffold(
          appBar: AppBar(
            leading: const CloseButton(),
            title: const Text('Quests'),
          ),
          body: QuestsScreen(gameId: game.id),
        ),
      ),
    );
  }


  void _startAutoSaveTimer() {
    // Cancel any existing timer
    _autoSaveTimer?.cancel();
    _editRevision++;
    _setSaveStatus(_SaveStatus.unsaved);
    
    // Start a new timer that will save after 10 seconds of inactivity (increased from 2)
    _autoSaveTimer = Timer(const Duration(seconds: 10), () {
      if (_isEditing) {
        _autoSave();
      }
    });
  }
  
  // Track if we've already created an entry during this editing session
  String? _createdEntryId;
  bool _isAutoSaving = false;

  // Shown in the AppBar while editing so players know their work is safe.
  _SaveStatus _saveStatus = _SaveStatus.idle;

  // Bumped on every edit so a save that finishes after newer edits arrived
  // doesn't report them as saved.
  int _editRevision = 0;

  void _setSaveStatus(_SaveStatus status) {
    if (!mounted || _saveStatus == status) return;
    setState(() => _saveStatus = status);
  }
  
  // Focus node for the editor
  final FocusNode _editorFocusNode = FocusNode();
  
  void _autoSave() async {
    // Skip autosave for very short content
    if (_content.length < 20 && widget.entryId == null && _createdEntryId == null) {
      return;
    }
    
    // Prevent multiple auto-saves from running simultaneously
    if (_isAutoSaving) return;
    
    _isAutoSaving = true;
    final revisionAtStart = _editRevision;
    _setSaveStatus(_SaveStatus.saving);

    final stopwatch = Stopwatch()..start();
    
    try {
      // Auto-save for both new and existing entries
      final gameProvider = Provider.of<GameProvider>(context, listen: false);
      final currentSession = gameProvider.currentSession;
      
      if (currentSession == null) {
        _isAutoSaving = false;
        return;
      }
      
      if (widget.entryId != null) {
        // Update existing entry
        final entry = currentSession.entries.firstWhere(
          (e) => e.id == widget.entryId,
        );
        
        // Update content
        entry.update(_content);
        entry.richContent = _richContent;
        
        // Update linked entities
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;

        // Update rolls
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        
        // Update embedded images
        entry.embeddedImages = _embeddedImages;
        
        // Save the changes
        await gameProvider.updateJournalEntry(widget.entryId!, _content);
        await gameProvider.saveGame();
        
      } else if (_content.isNotEmpty) {
        if (_createdEntryId == null) {
          // Create new entry if there's content and we haven't created one yet
          final entry = await gameProvider.createJournalEntry(_content);
          
          // Update the entry with additional data
          entry.richContent = _richContent;
          entry.linkedCharacterIds = _linkedCharacterIds;
          entry.linkedLocationIds = _linkedLocationIds;
          entry.linkedFactionIds = _linkedFactionIds;
          entry.moveRolls = _moveRolls;
          entry.oracleRolls = _oracleRolls;
          entry.embeddedImages = _embeddedImages;
          
          // Save the changes
          await gameProvider.saveGame();
          
          setState(() {
            _createdEntryId = entry.id; // Store the ID of the created entry
          });
        } else {
          // Update the entry we already created
          final entry = currentSession.entries.firstWhere(
            (e) => e.id == _createdEntryId,
          );
          
          // Update content
          entry.update(_content);
          entry.richContent = _richContent;
          
          // Update linked entities
          entry.linkedCharacterIds = _linkedCharacterIds;
          entry.linkedLocationIds = _linkedLocationIds;
          entry.linkedFactionIds = _linkedFactionIds;

          // Update rolls
          entry.moveRolls = _moveRolls;
          entry.oracleRolls = _oracleRolls;
          
          // Update embedded images
          entry.embeddedImages = _embeddedImages;
          
          // Save the changes
          await gameProvider.updateJournalEntry(_createdEntryId!, _content);
          await gameProvider.saveGame();
        }
      }
      // GameProvider reports storage failures via saveFailure, not exceptions.
      if (gameProvider.saveFailure.value != null) {
        _setSaveStatus(_SaveStatus.failed);
      } else if (_editRevision == revisionAtStart) {
        _setSaveStatus(_SaveStatus.saved);
      } else {
        _setSaveStatus(_SaveStatus.unsaved);
      }
    } catch (e) {
      _setSaveStatus(_SaveStatus.failed);
      // Log errors during auto-save
      LoggingService().error(
        'Error during auto-save',
        tag: 'JournalEntryScreen',
        error: e,
        stackTrace: StackTrace.current
      );
    } finally {
      _isAutoSaving = false;

      // Log performance metrics
      LoggingService().debug(
        'Journal entry autosave completed in ${stopwatch.elapsedMilliseconds}ms',
        tag: 'JournalEntryScreen',
      );
    }
  }

  void _loadEntry() {
    if (widget.entryId != null) {
      final gameProvider = Provider.of<GameProvider>(context, listen: false);
      final currentSession = gameProvider.currentSession;

      if (currentSession != null) {
        try {
          final entry = currentSession.entries.firstWhere(
            (e) => e.id == widget.entryId
          );

          setState(() {
            _content = entry.content;
            _richContent = entry.richContent;
            _linkedCharacterIds = List.from(entry.linkedCharacterIds);
            _linkedLocationIds = List.from(entry.linkedLocationIds);
            _linkedFactionIds = List.from(entry.linkedFactionIds);
            _moveRolls = List.from(entry.moveRolls);
            _oracleRolls = List.from(entry.oracleRolls);
            _embeddedImages = List.from(entry.embeddedImages);
            
            // Update the linked items manager
            _linkedItemsManager = LinkedItemsManager(
              linkedCharacterIds: _linkedCharacterIds,
              linkedLocationIds: _linkedLocationIds,
              linkedFactionIds: _linkedFactionIds,
              moveRolls: _moveRolls,
              oracleRolls: _oracleRolls,
              embeddedImages: _embeddedImages,
            );

            // Update the editor controller with the loaded content
            _editorController.text = entry.content;
          });
        } catch (e) {
          // Entry not found
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Entry not found: ${e.toString()}'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  Future<void> _saveEntry() async {
    if (_content.isEmpty) {
      showAppSnackBar(context, 'Cannot save an empty entry', type: SnackType.error);
      return;
    }

    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    
    try {
      if (widget.entryId != null) {
        // Update existing entry
        await gameProvider.updateJournalEntry(widget.entryId!, _content);
        
        // Update the entry object with additional data
        final entry = gameProvider.currentSession!.entries.firstWhere(
          (e) => e.id == widget.entryId,
        );
        
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        
        // Save the game to persist the changes
        await gameProvider.saveGame();

        setState(() {
          _isEditing = false;
        });

        if (!mounted) return;
        showAppSnackBar(context, 'Journal entry updated', type: SnackType.success);
      } else if (_createdEntryId != null) {
        // Update the entry that was already created by autosave
        final entry = gameProvider.currentSession!.entries.firstWhere(
          (e) => e.id == _createdEntryId,
        );
        
        // Update content
        entry.update(_content);
        entry.richContent = _richContent;
        
        // Update linked entities
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;

        // Update rolls
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        
        // Update embedded images
        entry.embeddedImages = _embeddedImages;
        
        // Save the changes
        await gameProvider.updateJournalEntry(_createdEntryId!, _content);
        await gameProvider.saveGame();
        
        setState(() {
          _isEditing = false;
        });

        // Navigate back to journal screen
        if (!mounted) return;
        Navigator.pop(context);
      } else {
        // Create new entry
        final entry = await gameProvider.createJournalEntry(_content);
        
        // Update the entry object with additional data
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        
        // Save the game to persist the changes
        await gameProvider.saveGame();
        
        setState(() {
          _createdEntryId = entry.id;
          _isEditing = false;
        });

        // Navigate back to journal screen
        if (!mounted) return;
        Navigator.pop(context);
      }
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, 'Error saving journal entry: ${e.toString()}', type: SnackType.error);
    }
  }

  void _showMoveRollDetailsDialog(BuildContext context, MoveRoll moveRoll) =>
      JournalDetailDialogs.showMoveRollDetails(context, moveRoll);

  void _showOracleRollDetailsDialog(BuildContext context, OracleRoll oracleRoll) =>
      JournalDetailDialogs.showOracleRollDetails(context, oracleRoll);

  void _showCharacterDetailsDialog(BuildContext context, Character character) =>
      JournalDetailDialogs.showCharacterDetails(context, character);

  void _showLocationDetailsDialog(BuildContext context, Location location) =>
      JournalDetailDialogs.showLocationDetails(context, location);

  void _showFactionDetailsDialog(BuildContext context, Faction faction) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(faction.name),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(faction.type.icon, size: 16),
                    const SizedBox(width: 4),
                    Text(faction.type.displayName),
                    const SizedBox(width: 16),
                    Text('Influence: ${faction.influence.displayName}'),
                  ],
                ),
                if (faction.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Description:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(faction.description),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
  
  void _showQuickAddCharacterDialog(BuildContext context) {
    QuickAddDialogs.showAddCharacter(
      context,
      onCharacterCreated: (characterId) {
        setState(() {
          _linkedCharacterIds.add(characterId);
        });
      },
    );
  }
  
  void _showQuickAddLocationDialog(BuildContext context) {
    QuickAddDialogs.showAddLocation(
      context,
      onLocationCreated: (location) {
        setState(() {
          _linkedLocationIds.add(location.id);
        });

        if (_isEditing && _editorController.text.isNotEmpty) {
          final result = _autocompleteSystem.insertMention(
            location,
            _editorController.text,
            _editorController.selection.baseOffset,
          );

          _editorController.value = TextEditingValue(
            text: result['text'],
            selection: TextSelection.collapsed(offset: result['cursorPosition']),
          );

          setState(() {
            _content = _editorController.text;
          });

          _startAutoSaveTimer();
        }
      },
    );
  }
  
  // Move-related methods have been moved to the MoveDialog class
  
  void _showRollMoveDialog(BuildContext context) {
    // Only show the dialog if we're in editing mode
    if (!_isEditing) {
      showAppSnackBar(context, 'You must be in edit mode to roll moves', type: SnackType.error);
      return;
    }

    // Toggle Quick Roll Panel
    setState(() {
      _quickRollPanelOpen = !_quickRollPanelOpen;
    });
  }

  
  void _showRollOracleDialog(BuildContext context) {
    // Only show the dialog if we're in editing mode
    if (!_isEditing) {
      showAppSnackBar(context, 'You must be in edit mode to roll oracles', type: SnackType.error);
      return;
    }
    
    // Use the OracleDialog class to show the dialog
    OracleDialog.show(
      context,
      onOracleRollAdded: (oracleRoll) {
        setState(() {
          _oracleRolls.add(oracleRoll);
        });
      },
      onInsertText: (text) {
        JournalEntryEditor.insertTextAtCursor(_editorController, text);
        
        // Update the content
        setState(() {
          _content = _editorController.text;
        });
        
        // Start auto-save timer
        _startAutoSaveTimer();
      },
      isEditing: true, // Always true since we check above
    );
  }
  
  // Show the character edit dialog for the main character
  // Save the current entry and create a new one
  Future<void> _saveAndCreateNew() async {
    // First save the current entry
    if (_content.isEmpty) {
      showAppSnackBar(context, 'Cannot save an empty entry', type: SnackType.error);
      return;
    }

    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    
    try {
      if (widget.entryId != null) {
        // Update existing entry
        await gameProvider.updateJournalEntry(widget.entryId!, _content);
        
        // Update the entry object with additional data
        final entry = gameProvider.currentSession!.entries.firstWhere(
          (e) => e.id == widget.entryId,
        );
        
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        
        // Save the game to persist the changes
        await gameProvider.saveGame();
      } else if (_createdEntryId != null) {
        // Update the entry that was already created by autosave
        final entry = gameProvider.currentSession!.entries.firstWhere(
          (e) => e.id == _createdEntryId,
        );
        
        // Update content
        entry.update(_content);
        entry.richContent = _richContent;
        
        // Update linked entities
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;

        // Update rolls
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        
        // Update embedded images
        entry.embeddedImages = _embeddedImages;
        
        // Save the changes
        await gameProvider.updateJournalEntry(_createdEntryId!, _content);
        await gameProvider.saveGame();
      } else {
        // Create new entry
        final entry = await gameProvider.createJournalEntry(_content);
        
        // Update the entry object with additional data
        entry.richContent = _richContent;
        entry.linkedCharacterIds = _linkedCharacterIds;
        entry.linkedLocationIds = _linkedLocationIds;
        entry.linkedFactionIds = _linkedFactionIds;
        entry.moveRolls = _moveRolls;
        entry.oracleRolls = _oracleRolls;
        entry.embeddedImages = _embeddedImages;
        
        // Save the game to persist the changes
        await gameProvider.saveGame();
        
        setState(() {
          _createdEntryId = entry.id;
        });
      }
      
      // Reset state for new entry
      setState(() {
        _content = '';
        _richContent = null;
        _linkedCharacterIds = [];
        _linkedLocationIds = [];
        _linkedFactionIds = [];
        _moveRolls = [];
        _oracleRolls = [];
        _embeddedImages = [];
        _createdEntryId = null;

        // Reset the editor controller
        _editorController.clear();

        // Update the linked items manager
        _linkedItemsManager = LinkedItemsManager(
          linkedCharacterIds: _linkedCharacterIds,
          linkedLocationIds: _linkedLocationIds,
          linkedFactionIds: _linkedFactionIds,
          moveRolls: _moveRolls,
          oracleRolls: _oracleRolls,
          embeddedImages: _embeddedImages,
        );
      });
      
      // Show confirmation
      if (!mounted) return;
      showAppSnackBar(context, 'Entry saved. Started new entry.', type: SnackType.success);

      // Focus the editor
      _editorFocusNode.requestFocus();

    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, 'Error saving journal entry: ${e.toString()}', type: SnackType.error);
    }
  }
  
  void _showCharacterEditDialog(BuildContext context) {
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final currentGame = gameProvider.currentGame;
    
    if (currentGame == null || currentGame.mainCharacter == null) {
      showAppSnackBar(context, 'No main character found', type: SnackType.error);
      return;
    }
    
    // Show the character edit dialog for the main character
    CharacterEditDialog.show(
      context,
      gameProvider,
      currentGame.mainCharacter!,
    );
  }
  
  @override
  Widget build(BuildContext context) {
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final currentGame = gameProvider.currentGame;

    if (currentGame == null) {
      return const Scaffold(
        body: Center(
          child: Text('No game selected'),
        ),
      );
    }
    
    // Add keyboard shortcuts
    // Intercept every pop (system back, browser back, Esc, swipe) while
    // editing so the entry is saved before the screen closes.
    // Never block the pop: canPop: false would disable the iOS back-swipe
    // (including Flutter web on iOS). Save as the route leaves instead; the
    // edits are applied to the entry synchronously before any await.
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) unawaited(_saveBeforeExit());
      },
      child: FocusableActionDetector(
      autofocus: true,
      shortcuts: {
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyQ): 
            const QuestsIntent(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyM): 
            const MovesIntent(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyN):
            const NewEntryIntent(),
        LogicalKeySet(LogicalKeyboardKey.control, LogicalKeyboardKey.keyB):
            const CombatIntent(),
      },
      actions: {
        QuestsIntent: CallbackAction<QuestsIntent>(
          onInvoke: (QuestsIntent intent) {
            _navigateToQuests(context);
            return null;
          },
        ),
        MovesIntent: CallbackAction<MovesIntent>(
          onInvoke: (MovesIntent intent) {
            if (_isEditing) {
              setState(() {
                _quickRollPanelOpen = !_quickRollPanelOpen;
              });
            }
            return null;
          },
        ),
        NewEntryIntent: CallbackAction<NewEntryIntent>(
          onInvoke: (NewEntryIntent intent) {
            if (_isEditing) {
              _saveAndCreateNew();
            }
            return null;
          },
        ),
        CombatIntent: CallbackAction<CombatIntent>(
          onInvoke: (CombatIntent intent) {
            _openCombatInQuickRoll();
            return null;
          },
        ),
      },
      child: Scaffold(
        floatingActionButton: _isEditing
          ? FloatingActionButton(
              onPressed: _saveAndCreateNew,
              tooltip: 'Save and Create New Entry (Ctrl+N)',
              child: const Icon(Icons.note_add),
            )
          : null,
        appBar: AppBar(
          title: Text(widget.entryId == null ? 'New Journal Entry' : 'Edit Journal Entry'),
          automaticallyImplyLeading: false,
          leading: widget.hideAppBarBackButton ? null : IconButton(
            icon: const Icon(Icons.arrow_back),
            // Popping triggers PopScope, which saves the entry
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          actions: [
            if (_isEditing && _saveStatus != _SaveStatus.idle)
              _SaveStatusIndicator(status: _saveStatus),
            // Character edit icon - only show if there's a main character
            if (currentGame.mainCharacter != null)
              IconButton(
                icon: const Icon(Icons.assignment_ind),
                tooltip: 'Edit Character',
                onPressed: () => _showCharacterEditDialog(context),
              ),
            if (_isEditing)
              IconButton(
                icon: const Icon(Icons.save),
                tooltip: 'Save',
                onPressed: _saveEntry,
              )
            else
              IconButton(
                icon: const Icon(Icons.edit),
                tooltip: 'Edit',
                onPressed: () {
                  setState(() {
                    _isEditing = true;
                  });
                },
              ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 700;
            final showPanelSide = _quickRollPanelOpen && _isEditing && isWide;
            final showPanelBottom = _quickRollPanelOpen && _isEditing && !isWide;

            return Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      // Main content
                      Expanded(
                        child: Column(
                          children: [
                            // Editor or Viewer
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: _isEditing
                                  ? JournalEntryEditor(
                                      initialText: _content,
                                      initialRichText: _richContent,
                                      readOnly: false,
                                      controller: _editorController,
                                      focusNode: _editorFocusNode,
                                      linkedItemsManager: _linkedItemsManager,
                                      onChanged: (plainText, richText) {
                                        setState(() {
                                          _content = plainText;
                                          _richContent = richText;
                                        });
                                        _startAutoSaveTimer();
                                      },
                                      onCharacterLinked: (characterId) {
                                        setState(() {
                                          if (!_linkedCharacterIds.contains(characterId)) {
                                            _linkedCharacterIds.add(characterId);
                                          }
                                        });
                                      },
                                      onLocationLinked: (locationId) {
                                        setState(() {
                                          if (!_linkedLocationIds.contains(locationId)) {
                                            _linkedLocationIds.add(locationId);
                                          }
                                        });
                                      },
                                      onFactionLinked: (factionId) {
                                        setState(() {
                                          if (!_linkedFactionIds.contains(factionId)) {
                                            _linkedFactionIds.add(factionId);
                                          }
                                        });
                                      },
                                      onImageAdded: (imageUrl) {
                                        setState(() {
                                          if (!_embeddedImages.contains(imageUrl)) {
                                            _embeddedImages.add(imageUrl);
                                          }
                                        });
                                      },
                                      onMoveRequested: () {
                                        _showRollMoveDialog(context);
                                      },
                                      onOracleRequested: () {
                                        _showRollOracleDialog(context);
                                      },
                                      // Only show the quest button if we didn't come from the quests screen
                                      onQuestRequested: widget.sourceScreen != 'quests' ? () {
                                        _navigateToQuests(context);
                                      } : null,
                                      onCombatRequested: () {
                                        _openCombatInQuickRoll();
                                      },
                                      onNewEntryRequested: _saveAndCreateNew,
                                      onLinkedItemsPressed: () {
                                        // This is handled internally by the JournalEntryEditor
                                      },
                                    )
                                  : GestureDetector(
                                      onDoubleTap: () {
                                        setState(() { _isEditing = true; });
                                      },
                                      child: JournalEntryViewer(
                                        content: _content,
                                        moveRolls: _moveRolls,
                                        oracleRolls: _oracleRolls,
                                        onCharacterTap: (character) {
                                          _showCharacterDetailsDialog(context, character);
                                        },
                                        onLocationTap: (location) {
                                          _showLocationDetailsDialog(context, location);
                                        },
                                        onFactionTap: (faction) {
                                          _showFactionDetailsDialog(context, faction);
                                        },
                                        onMoveRollTap: (moveRoll) {
                                          _showMoveRollDetailsDialog(context, moveRoll);
                                        },
                                        onOracleRollTap: (oracleRoll) {
                                          _showOracleRollDetailsDialog(context, oracleRoll);
                                        },
                                      ),
                                    ),
                              ),
                            ),

                            // Linked items summary
                            if (!_isEditing && (
                                _linkedCharacterIds.isNotEmpty ||
                                _linkedLocationIds.isNotEmpty ||
                                _linkedFactionIds.isNotEmpty ||
                                _moveRolls.isNotEmpty ||
                                _oracleRolls.isNotEmpty
                              ))
                              Container(
                                constraints: const BoxConstraints(maxHeight: 300),
                                child: SingleChildScrollView(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16.0),
                                    child: LinkedItemsSummary(
                                      journalEntry: JournalEntry(
                                        id: widget.entryId ?? _createdEntryId ?? '',
                                        content: _content,
                                        richContent: _richContent,
                                        linkedCharacterIds: _linkedCharacterIds,
                                        linkedLocationIds: _linkedLocationIds,
                                        linkedFactionIds: _linkedFactionIds,
                                        moveRolls: _moveRolls,
                                        oracleRolls: _oracleRolls,
                                        embeddedImages: _embeddedImages,
                                      ),
                                      onCharacterTap: (characterId) {
                                        final gameProvider = Provider.of<GameProvider>(context, listen: false);
                                        final character = gameProvider.currentGame!.characters
                                            .firstWhere((c) => c.id == characterId);
                                        _showCharacterDetailsDialog(context, character);
                                      },
                                      onLocationTap: (locationId) {
                                        final gameProvider = Provider.of<GameProvider>(context, listen: false);
                                        final location = gameProvider.currentGame!.locations
                                            .firstWhere((l) => l.id == locationId);
                                        _showLocationDetailsDialog(context, location);
                                      },
                                      onFactionTap: (factionId) {
                                        final gameProvider = Provider.of<GameProvider>(context, listen: false);
                                        final faction = gameProvider.currentGame!.factions
                                            .firstWhere((f) => f.id == factionId);
                                        _showFactionDetailsDialog(context, faction);
                                      },
                                      onMoveRollTap: (moveRoll) {
                                        _showMoveRollDetailsDialog(context, moveRoll);
                                      },
                                      onOracleRollTap: (oracleRoll) {
                                        _showOracleRollDetailsDialog(context, oracleRoll);
                                      },
                                    ),
                                  ),
                                ),
                              ),

                            // Toolbar for editing mode
                            if (_isEditing)
                              Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    ElevatedButton.icon(
                                      icon: const Icon(Icons.person_add),
                                      label: const Text('Add Character'),
                                      onPressed: () => _showQuickAddCharacterDialog(context),
                                    ),
                                    ElevatedButton.icon(
                                      icon: const Icon(Icons.add_location),
                                      label: const Text('Create Location'),
                                      onPressed: () => _showQuickAddLocationDialog(context),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Quick Roll Panel (side panel on wide screens)
                      if (showPanelSide)
                        SizedBox(
                          width: 320,
                          child: QuickRollPanel(
                            onMoveRollAdded: (moveRoll) {
                              setState(() {
                                _moveRolls.add(moveRoll);
                              });
                            },
                            onInsertText: (text) {
                              JournalEntryEditor.insertTextAtCursor(_editorController, text);
                              setState(() {
                                _content = _editorController.text;
                              });
                              _startAutoSaveTimer();
                            },
                            onOracleRollAdded: (oracleRoll) {
                              setState(() {
                                _oracleRolls.add(oracleRoll);
                              });
                            },
                            onClose: () {
                              setState(() {
                                _quickRollPanelOpen = false;
                              });
                            },
                          ),
                        ),
                    ],
                  ),
                ),

                // Quick Roll Panel (bottom sheet on narrow screens)
                if (showPanelBottom)
                  SizedBox(
                    height: constraints.maxHeight * 0.45,
                    child: QuickRollPanel(
                      onMoveRollAdded: (moveRoll) {
                        setState(() {
                          _moveRolls.add(moveRoll);
                        });
                      },
                      onInsertText: (text) {
                        JournalEntryEditor.insertTextAtCursor(_editorController, text);
                        setState(() {
                          _content = _editorController.text;
                        });
                        _startAutoSaveTimer();
                      },
                      onOracleRollAdded: (oracleRoll) {
                        setState(() {
                          _oracleRolls.add(oracleRoll);
                        });
                      },
                      onClose: () {
                        setState(() {
                          _quickRollPanelOpen = false;
                        });
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
    );
  }
}

enum _SaveStatus { idle, unsaved, saving, saved, failed }

class _SaveStatusIndicator extends StatelessWidget {
  final _SaveStatus status;

  const _SaveStatusIndicator({required this.status});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, String label, Color color) = switch (status) {
      _SaveStatus.unsaved => (Icons.edit_note, 'Unsaved', scheme.onSurfaceVariant),
      _SaveStatus.saving => (Icons.sync, 'Saving…', scheme.onSurfaceVariant),
      _SaveStatus.saved => (Icons.cloud_done_outlined, 'Saved', scheme.primary),
      _SaveStatus.failed => (Icons.error_outline, 'Save failed', scheme.error),
      _SaveStatus.idle => (Icons.circle, '', scheme.onSurfaceVariant),
    };
    return Semantics(
      liveRegion: true,
      label: 'Save status: $label',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 4),
            Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
          ],
        ),
      ),
    );
  }
}
