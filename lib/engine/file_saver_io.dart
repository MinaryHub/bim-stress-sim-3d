import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _exportChannel = MethodChannel(
  'com.bimstress.bim_stress_sim/updater',
);

Future<Directory> _resolveExportDir() async {
  Directory baseDir;
  if (Platform.isAndroid) {
    String? nativeDir;
    try {
      nativeDir = await _exportChannel.invokeMethod<String>('getUpdatesDir');
    } catch (_) {
      nativeDir = null;
    }
    if (nativeDir != null && nativeDir.isNotEmpty) {
      baseDir = Directory(nativeDir);
    } else {
      baseDir = Directory('${Directory.systemTemp.path}/BIM_StressSim');
    }
  } else {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      baseDir = Directory('$home${Platform.pathSeparator}BIM_StressSim_Exports');
    } else {
      baseDir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}BIM_StressSim_Exports',
      );
    }
  }
  if (!await baseDir.exists()) {
    await baseDir.create(recursive: true);
  }
  return baseDir;
}

/// Saves exported .mgt / .bims / .csv / .html files directly to disk on Windows, Linux, macOS, Android.
Future<String?> saveTextFileNative(String fileName, String content) async {
  try {
    final baseDir = await _resolveExportDir();
    final safeName = fileName.replaceAll(RegExp(r'[^\w\-.]'), '_');
    final file = File('${baseDir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsString(content);
    return file.path;
  } catch (_) {
    return null;
  }
}

/// Saves binary files (e.g., commercial A4 .pdf structural safety report) to disk.
Future<String?> saveBinaryFileNative(String fileName, Uint8List bytes) async {
  try {
    final baseDir = await _resolveExportDir();
    final safeName = fileName.replaceAll(RegExp(r'[^\w\-.]'), '_');
    final file = File('${baseDir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  } catch (_) {
    return null;
  }
}

/// Opens or shares an exported file using the OS native handler (Android Share Sheet / Desktop viewer).
Future<bool> shareOrOpenExportedFile(
  String filePath, {
  String mimeType = 'application/pdf',
}) async {
  try {
    if (Platform.isAndroid) {
      final ok = await _exportChannel.invokeMethod<bool>(
        'shareFile',
        {'path': filePath, 'mimeType': mimeType},
      );
      return ok ?? false;
    } else if (Platform.isWindows) {
      await Process.start('cmd', ['/c', 'start', '', filePath]);
      return true;
    } else if (Platform.isMacOS) {
      await Process.start('open', [filePath]);
      return true;
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [filePath]);
      return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}
