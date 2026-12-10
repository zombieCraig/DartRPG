import 'on_device_text_stub.dart'
    if (dart.library.js_interop) 'on_device_text_web.dart' as platform;

/// Whether the browser's built-in model can be used, as reported by
/// Chrome's `LanguageModel.availability()`.
enum OnDeviceStatus {
  /// Not a browser with the Prompt API (other browsers, desktop/mobile apps).
  unsupported,

  /// The browser has the API but this device can't run the model.
  unavailable,

  /// The model can be downloaded (a one-time download of several GB).
  downloadable,

  /// The model is being downloaded.
  downloading,

  /// Ready to use, no download needed.
  available,
}

/// Chrome's built-in AI model (the Prompt API): free, no key, and the
/// text never leaves the device. Desktop Chrome 148+ only.
class OnDeviceText {
  static Future<OnDeviceStatus> status() => platform.status();

  /// Starts (or joins) the model download. Must be called from a button
  /// press: Chrome refuses downloads without a user gesture.
  /// [onProgress] receives 0.0–1.0.
  static Future<void> download({void Function(double progress)? onProgress}) =>
      platform.download(onProgress: onProgress);

  /// Runs one prompt in a fresh session and returns the reply.
  static Future<String> prompt(
          {required String system, required String user}) =>
      platform.prompt(system: system, user: user);
}
