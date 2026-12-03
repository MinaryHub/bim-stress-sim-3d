import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class PickedBlueprintFile {
  final String name;
  final String extension;
  final String? textContent;
  final Uint8List? imageBytes;
  final Uint8List? rawBytes;

  const PickedBlueprintFile({
    required this.name,
    required this.extension,
    this.textContent,
    this.imageBytes,
    this.rawBytes,
  });

  bool get isImage =>
      extension == 'png' || extension == 'jpg' || extension == 'jpeg';
  bool get isPdf => extension == 'pdf';
}

const MethodChannel _nativeFileChannel = MethodChannel(
  'com.bimstress.bim_stress_sim/updater',
);

/// Zero-dependency native OS file picker for .dxf, .ifc, .mgt, .bims, .pdf, and blueprint images (.png/.jpg)
/// on Windows, macOS, Linux, and Android (via SAF ACTION_OPEN_DOCUMENT + Android PdfRenderer).
Future<PickedBlueprintFile?> pickBlueprintFileNative() async {
  try {
    if (Platform.isAndroid) {
      final res = await _nativeFileChannel.invokeMapMethod<String, dynamic>(
        'pickDocumentFile',
      );
      if (res == null) return null;
      final name = (res['name'] as String?) ?? 'blueprint';
      final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
      final rawBytes = res['bytes'] as Uint8List?;
      final previewPng = res['previewPng'] as Uint8List?;
      if (rawBytes == null) return null;

      if (ext == 'png' || ext == 'jpg' || ext == 'jpeg') {
        return PickedBlueprintFile(
          name: name,
          extension: ext,
          imageBytes: rawBytes,
          rawBytes: rawBytes,
        );
      }
      if (ext == 'pdf') {
        return PickedBlueprintFile(
          name: name,
          extension: ext,
          imageBytes: previewPng,
          rawBytes: rawBytes,
        );
      }
      return PickedBlueprintFile(
        name: name,
        extension: ext,
        textContent: utf8.decode(rawBytes, allowMalformed: true),
        rawBytes: rawBytes,
      );
    }

    String? pickedPath;
    if (Platform.isLinux) {
      final res = await Process.run('zenity', [
        '--file-selection',
        '--title=건물 도면 / PDF / BIM 모델 선택',
        '--file-filter=도면 및 BIM 파일 | *.pdf *.dxf *.ifc *.mgt *.bims *.json *.png *.jpg *.jpeg',
      ]);
      if (res.exitCode == 0) {
        pickedPath = (res.stdout as String).trim();
      }
    } else if (Platform.isMacOS) {
      final res = await Process.run('osascript', [
        '-e',
        'POSIX path of (choose file with prompt "건물 도면 / PDF / BIM 모델 선택" of type {"pdf","dxf","ifc","mgt","bims","json","png","jpg","jpeg"})',
      ]);
      if (res.exitCode == 0) {
        pickedPath = (res.stdout as String).trim();
      }
    } else if (Platform.isWindows) {
      const psScript = r'''
Add-Type -AssemblyName System.Windows.Forms
$dlg = New-Object System.Windows.Forms.OpenFileDialog
$dlg.Title = "건물 도면 / PDF / BIM 모델 선택"
$dlg.Filter = "BIM & Blueprint Files (*.pdf;*.dxf;*.ifc;*.mgt;*.bims;*.png;*.jpg)|*.pdf;*.dxf;*.ifc;*.mgt;*.bims;*.json;*.png;*.jpg;*.jpeg|All Files (*.*)|*.*"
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
        rawBytes: bytes,
      );
    }

    if (ext == 'pdf') {
      final bytes = await file.readAsBytes();
      final renderedPng = await _tryRenderDesktopPdfPage1(pickedPath);
      return PickedBlueprintFile(
        name: fileName,
        extension: ext,
        imageBytes: renderedPng,
        rawBytes: bytes,
      );
    }

    final rawBytes = await file.readAsBytes();
    final text = utf8.decode(rawBytes, allowMalformed: true);
    return PickedBlueprintFile(
      name: fileName,
      extension: ext,
      textContent: text,
      rawBytes: rawBytes,
    );
  } catch (_) {
    return null;
  }
}

Future<Uint8List?> _tryRenderDesktopPdfPage1(String pdfPath) async {
  try {
    final tmpPrefix =
        '${Directory.systemTemp.path}${Platform.pathSeparator}bim_pdf_preview_${DateTime.now().millisecondsSinceEpoch}';
    final res = await Process.run(
      'pdftoppm',
      ['-png', '-singlefile', '-f', '1', '-l', '1', '-r', '140', pdfPath, tmpPrefix],
    );
    if (res.exitCode == 0) {
      final outPng = File('$tmpPrefix.png');
      if (await outPng.exists()) {
        final bytes = await outPng.readAsBytes();
        await outPng.delete();
        return bytes;
      }
    }
  } catch (_) {}
  return null;
}
