import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/logging_service.dart';
import '../transitions/transition_type.dart';

class SettingsProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  double _fontSize = 16.0;
  String _fontFamily = 'Roboto';
  int _logLevel = 1; // Default to INFO level
  bool _enableTutorials = true; // Default to enabled
  
  // Animation settings
  bool _enableAnimations = true;
  double _animationSpeed = 1.0;
  bool _enableGlitchEffects = false; // Disabled by default now
  bool _enableGlowEffects = false; // Disabled by default now
  
  // Screen transition settings
  TransitionType _transitionType = TransitionType.cyberSlide; // Default to cyber slide effect
  
  // Get animation duration adjusted by animation speed
  Duration getAnimationDuration(Duration baseDuration) {
    return Duration(
      milliseconds: (baseDuration.inMilliseconds / _animationSpeed).round(),
    );
  }
  
  /// True when the app is explicitly set to dark mode (not following system).
  bool get isDarkMode => _themeMode == ThemeMode.dark;
  double get fontSize => _fontSize;
  String get fontFamily => _fontFamily;

  static const List<String> supportedFontFamilies = ['Roboto'];
  int get logLevel => _logLevel;
  bool get enableTutorials => _enableTutorials;
  
  // Animation settings getters
  bool get enableAnimations => _enableAnimations;
  double get animationSpeed => _animationSpeed;
  bool get enableGlitchEffects => _enableGlitchEffects;
  bool get enableGlowEffects => _enableGlowEffects;
  
  // Screen transition getter
  TransitionType get transitionType => _transitionType;
  
  ThemeMode get themeMode => _themeMode;
  
  SettingsProvider() {
    _loadSettings();
  }
  
  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final storedMode = prefs.getString('themeMode');
    if (storedMode != null) {
      _themeMode = ThemeMode.values.firstWhere(
        (m) => m.name == storedMode,
        orElse: () => ThemeMode.system,
      );
    } else if (prefs.containsKey('isDarkMode')) {
      // Migrate the old on/off dark mode setting
      _themeMode = prefs.getBool('isDarkMode')! ? ThemeMode.dark : ThemeMode.light;
    }
    _fontSize = prefs.getDouble('fontSize') ?? 16.0;
    // Only bundled/system fonts are supported; older builds offered fonts
    // that were never bundled and silently fell back.
    final storedFont = prefs.getString('fontFamily');
    _fontFamily = supportedFontFamilies.contains(storedFont) ? storedFont! : 'Roboto';
    _logLevel = prefs.getInt('logLevel') ?? 1; // Default to INFO level
    _enableTutorials = prefs.getBool('enableTutorials') ?? true;
    
    // Load animation settings
    _enableAnimations = prefs.getBool('enableAnimations') ?? true;
    _animationSpeed = prefs.getDouble('animationSpeed') ?? 1.0;
    _enableGlitchEffects = prefs.getBool('enableGlitchEffects') ?? false;
    _enableGlowEffects = prefs.getBool('enableGlowEffects') ?? false;
    
    // Load transition type
    final transitionTypeStr = prefs.getString('transitionType');
    if (transitionTypeStr != null) {
      final enumStr = transitionTypeStr.split('.').last;
      _transitionType = TransitionType.values.firstWhere(
        (t) => t.name == enumStr,
        orElse: () => TransitionType.cyberSlide,
      );
    }
    
    // Apply log level to the logging service
    LoggingService().setLogLevel(_logLevel);
    
    notifyListeners();
  }
  
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;

    _themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeMode', mode.name);
    notifyListeners();
  }

  Future<void> setDarkMode(bool value) =>
      setThemeMode(value ? ThemeMode.dark : ThemeMode.light);
  
  Future<void> setFontSize(double value) async {
    if (_fontSize == value) return;
    
    _fontSize = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('fontSize', value);
    notifyListeners();
  }
  
  Future<void> setFontFamily(String value) async {
    if (_fontFamily == value) return;
    
    _fontFamily = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('fontFamily', value);
    notifyListeners();
  }
  
  Future<void> setLogLevel(int value) async {
    if (_logLevel == value) return;
    
    _logLevel = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('logLevel', value);
    
    // Apply the new log level to the logging service
    LoggingService().setLogLevel(value);
    
    notifyListeners();
  }
  
  Future<void> setEnableTutorials(bool value) async {
    if (_enableTutorials == value) return;
    
    _enableTutorials = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enableTutorials', value);
    notifyListeners();
  }
  
  // Animation settings setters
  Future<void> setEnableAnimations(bool value) async {
    if (_enableAnimations == value) return;
    
    _enableAnimations = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enableAnimations', value);
    notifyListeners();
  }
  
  Future<void> setAnimationSpeed(double value) async {
    if (_animationSpeed == value) return;
    
    _animationSpeed = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('animationSpeed', value);
    notifyListeners();
  }
  
  Future<void> setEnableGlitchEffects(bool value) async {
    if (_enableGlitchEffects == value) return;
    
    _enableGlitchEffects = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enableGlitchEffects', value);
    notifyListeners();
  }
  
  Future<void> setEnableGlowEffects(bool value) async {
    if (_enableGlowEffects == value) return;
    
    _enableGlowEffects = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('enableGlowEffects', value);
    notifyListeners();
  }
  
  // Screen transition setter
  Future<void> setTransitionType(TransitionType value) async {
    if (_transitionType == value) return;
    
    _transitionType = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('transitionType', value.toString());
    notifyListeners();
  }
  
  // Get the log level name for display
  String getLogLevelName(int level) {
    switch (level) {
      case 0:
        return 'Debug';
      case 1:
        return 'Info';
      case 2:
        return 'Warning';
      case 3:
        return 'Error';
      default:
        return 'Unknown';
    }
  }
  
  ThemeData getTheme(bool isDark) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.blue,
        brightness: brightness,
      ),
      fontFamily: _fontFamily,
    );
    // Scale every text style, not just body text, by the user's font size
    // preference. The setting is the body text size; Material 3 bodyMedium
    // is 14, so scale relative to that (the default of 16 keeps body text
    // the same size it has always been).
    // ThemeData's text themes carry colors but no sizes (those come from
    // the typography geometry at runtime), so merge the geometry in first.
    final factor = _fontSize / 14.0;
    final geometry = Typography.material2021().englishLike;
    return base.copyWith(
      textTheme: geometry.merge(base.textTheme).apply(fontSizeFactor: factor),
      primaryTextTheme:
          geometry.merge(base.primaryTextTheme).apply(fontSizeFactor: factor),
    );
  }
}
