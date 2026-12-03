import 'dart:io';
import 'dart:typed_data';

class PickedBlueprintFile {
  final String name;
  final String extension;
  final String? textContent;
  final Uint8List? imageBytes;

  const PickedBlueprintFile({
    required this.name,
    required this.extension,
    this.textContent,
    this.imageBytes,
  });

  bool get isImage =>
      extension == 'png' || extension == 'jpg' || extension == 'jpeg';
}

/// Zero-dependency native OS file picker for .dxf, .ifc, .mgt, .bims, and blueprint images (.png/.jpg).
Future<PickedBlueprintFile?> pickBlueprintFileNative() async {
  try {
    String? pickedPath;
    if (Platform.isLinux) {
      final res = await Process.run('zenity', [
        '--file-selection',
        '--title=건물 도면 / BIM 모델 선택',
        '--file-filter=도면 및 BIM 파일 | *.dxf *.ifc *.mgt *.bims *.json *.png *.jpg *.jpeg',
      ]);
      if (res.exitCode == 0) {
        pickedPath = (res.stdout as String).trim();
      }
    } else if (Platform.isMacOS) {
      final res = await Process.run('osascript', [
        '-e',
        'POSIX path of (choose file with prompt "건물 도면 / BIM 모델 선택" of type {"dxf","ifc","mgt","bims","json","png","jpg","jpeg"})',
      ]);
      if (res.exitCode == 0) {
        pickedPath = (res.stdout as String).trim();
      }
    } else if (Platform.isWindows) {
      const psScript = r'''
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.OpenFileDialog
$dlg.Title = "건물 도면 / BIM 모델 선택"
$dlg.Filter = "BIM & Blueprint Files (*.dxf;*.ifc;*.mgt;*.bims;*.png;*.jpg)|*.dxf;*.ifc;*.mgt;*.bims;*.json;*.png;*.jpg;*.jpeg|All Files (*.*)|*.*"
if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Write-Output $dlg.FileName }
''';
      final res = await Process.run(
        'powershell',
        ['-NoProfile', '-STA', '-Command', psScript],
      );
      if (res.exitCode == 0) {
        pickedPath = (res.stdout as String).trim();
      }
    }

    if (pickedPath == null || pickedPath.isEmpty) return null;
    final file = File(pickedPath);
    if (!await file.exists()) return null;

    final fileName = pickedPath.split(RegExp(r'[/\\]')).last;
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';

    if (ext == 'png' || ext == 'jpg' || ext == 'jpeg') {
      final bytes = await file.readAsBytes();
      return PickedBlueprintFile(
        name: fileName,
        extension: ext,
        imageBytes: bytes,
      );
    }

    final text = await file.readAsString();
    return PickedBlueprintFile(
      name: fileName,
      extension: ext,
      textContent: text,
    );
  } catch (_) {
    return null;
  }
}
