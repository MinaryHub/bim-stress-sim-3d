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

/// Stub fallback (Web / unsupported targets) — UI falls back to paste/sample blueprint modal.
Future<PickedBlueprintFile?> pickBlueprintFileNative() async => null;
