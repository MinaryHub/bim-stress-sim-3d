import 'dart:typed_data';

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

Future<PickedBlueprintFile?> pickBlueprintFileNative() async => null;
