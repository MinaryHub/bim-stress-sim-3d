import 'dart:io';

/// Saves exported .mgt / .bims / .csv / .html files directly to disk on Windows, Linux, macOS, Android.
Future<String?> saveTextFileNative(String fileName, String content) async {
  try {
    Directory baseDir;
    if (Platform.isAndroid) {
      baseDir = Directory('/storage/emulated/0/Download/BIM_StressSim');
      if (!await baseDir.exists()) {
        try {
          await baseDir.create(recursive: true);
        } catch (_) {
          baseDir = Directory('${Directory.systemTemp.path}/BIM_StressSim');
          await baseDir.create(recursive: true);
        }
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
      if (!await baseDir.exists()) {
        await baseDir.create(recursive: true);
      }
    }
    final safeName = fileName.replaceAll(RegExp(r'[^\w\-.]'), '_');
    final file = File('${baseDir.path}${Platform.pathSeparator}$safeName');
    await file.writeAsString(content);
    return file.path;
  } catch (_) {
    return null;
  }
}
