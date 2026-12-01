import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Native OS share sheet & document picker bridge for `.odot` local backups.
abstract interface class BackupBridgeService {
  Future<String> exportAndShare({
    required String fileName,
    required String jsonContent,
  });

  Future<String?> pickBackupJson();
}

/// Production `MethodChannel('com.alldotstudios.odot/backup_bridge')`
/// invoking `UIActivityViewController` / `UIDocumentPickerViewController` on iOS
/// and `Intent.ACTION_SEND` / `Intent.ACTION_OPEN_DOCUMENT` on Android.
class MethodChannelBackupBridgeService implements BackupBridgeService {
  MethodChannelBackupBridgeService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.alldotstudios.odot/backup_bridge';
  final MethodChannel _channel;

  @override
  Future<String> exportAndShare({
    required String fileName,
    required String jsonContent,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError('File export is not supported on Web.');
    }

    final tempDir = await getTemporaryDirectory();
    final file = File(p.join(tempDir.path, fileName));
    await file.writeAsString(jsonContent, flush: true);

    await _channel.invokeMethod<bool>(
      'shareBackupFile',
      <String, dynamic>{
        'filePath': file.path,
        'fileName': fileName,
        'mimeType': 'application/json',
      },
    );
    return file.path;
  }

  @override
  Future<String?> pickBackupJson() async {
    if (kIsWeb) {
      throw UnsupportedError('Document picker is not supported on Web.');
    }
    return _channel.invokeMethod<String>('pickBackupFile');
  }
}

/// Deterministic test stub for `.odot` backup export/import flows.
class StubBackupBridgeService implements BackupBridgeService {
  String? lastSharedFileName;
  String? lastSharedJson;
  String? nextPickedJson;

  @override
  Future<String> exportAndShare({
    required String fileName,
    required String jsonContent,
  }) async {
    lastSharedFileName = fileName;
    lastSharedJson = jsonContent;
    return fileName;
  }

  @override
  Future<String?> pickBackupJson() async => nextPickedJson;
}
