import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'on_device_text.dart';

/// The app writes English prompts and wants English replies.
final _languageOptions = {
  'expectedInputs': [
    {
      'type': 'text',
      'languages': ['en']
    },
  ],
  'expectedOutputs': [
    {
      'type': 'text',
      'languages': ['en']
    },
  ],
};

JSObject? get _languageModel {
  final value = globalContext['LanguageModel'];
  return value.isA<JSObject>() ? value as JSObject : null;
}

Future<OnDeviceStatus> status() async {
  final api = _languageModel;
  if (api == null) return OnDeviceStatus.unsupported;
  try {
    final result = await api
        .callMethod<JSPromise<JSString>>(
            'availability'.toJS, _languageOptions.jsify())
        .toDart;
    return switch (result.toDart) {
      'available' => OnDeviceStatus.available,
      'downloadable' => OnDeviceStatus.downloadable,
      'downloading' => OnDeviceStatus.downloading,
      _ => OnDeviceStatus.unavailable,
    };
  } catch (_) {
    return OnDeviceStatus.unavailable;
  }
}

JSObject _createOptions({
  String? system,
  void Function(double progress)? onProgress,
}) {
  final options = _languageOptions.jsify() as JSObject;
  if (system != null) {
    options['initialPrompts'] = [
      {'role': 'system', 'content': system},
    ].jsify();
  }
  if (onProgress != null) {
    options['monitor'] = ((JSObject monitor) {
      monitor.callMethod(
        'addEventListener'.toJS,
        'downloadprogress'.toJS,
        ((JSObject event) {
          final loaded = event['loaded'];
          if (loaded.isA<JSNumber>()) {
            onProgress((loaded as JSNumber).toDartDouble);
          }
        }).toJS,
      );
    }).toJS;
  }
  return options;
}

Future<JSObject> _createSession(JSObject options) async {
  final api = _languageModel;
  if (api == null) {
    throw UnsupportedError('This browser has no built-in AI model.');
  }
  return api.callMethod<JSPromise<JSObject>>('create'.toJS, options).toDart;
}

Future<void> download({void Function(double progress)? onProgress}) async {
  final session = await _createSession(_createOptions(onProgress: onProgress));
  session.callMethod('destroy'.toJS);
}

Future<String> prompt({required String system, required String user}) async {
  final session = await _createSession(_createOptions(system: system));
  try {
    final reply = await session
        .callMethod<JSPromise<JSString>>('prompt'.toJS, user.toJS)
        .toDart;
    return reply.toDart.trim();
  } finally {
    session.callMethod('destroy'.toJS);
  }
}
