import 'on_device_text.dart';

Future<OnDeviceStatus> status() async => OnDeviceStatus.unsupported;

Future<void> download({void Function(double progress)? onProgress}) =>
    Future.error(UnsupportedError('On-device AI needs Chrome on a computer.'));

Future<String> prompt({required String system, required String user}) =>
    Future.error(UnsupportedError('On-device AI needs Chrome on a computer.'));
