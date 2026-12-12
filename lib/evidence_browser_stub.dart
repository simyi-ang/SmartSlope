import 'dart:typed_data';

class PickedEvidenceFile {
  const PickedEvidenceFile({required this.name, required this.mimeType, required this.bytes});
  final String name;
  final String mimeType;
  final Uint8List bytes;
}

void openEvidenceUrl(String url) => throw UnsupportedError('External links require Flutter Web.');
Future<PickedEvidenceFile?> selectEvidenceFile() async =>
    throw UnsupportedError('Local evidence file picker requires Flutter Web.');
