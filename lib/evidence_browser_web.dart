// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';

class PickedEvidenceFile {
  const PickedEvidenceFile({required this.name, required this.mimeType, required this.bytes});
  final String name;
  final String mimeType;
  final Uint8List bytes;
}

void openEvidenceUrl(String url) {
  html.window.open(url, '_blank', 'noopener,noreferrer');
}

Future<PickedEvidenceFile?> selectEvidenceFile() async {
  final input = html.FileUploadInputElement()
    ..accept = 'image/jpeg,image/png,image/webp,video/mp4,video/webm';
  final selection = Completer<html.File?>();
  final change = input.onChange.listen((_) {
    final files = input.files;
    if (!selection.isCompleted) {
      selection.complete(files == null || files.isEmpty ? null : files.first);
    }
  });
  void cancel(html.Event _) {
    if (!selection.isCompleted) selection.complete(null);
  }
  input.addEventListener('cancel', cancel);
  late final html.File? file;
  try {
    input.click();
    file = await selection.future;
  } finally {
    await change.cancel();
    input.removeEventListener('cancel', cancel);
  }
  if (file == null) return null;
  if (file.size == 0) throw const FormatException('The selected file is empty.');
  if (file.size > 25 * 1024 * 1024) {
    throw const FormatException('Select a file of 25 MB or smaller.');
  }
  final reader = html.FileReader();
  final finished = reader.onLoadEnd.first;
  reader.readAsArrayBuffer(file);
  await finished;
  final result = reader.result;
  final Uint8List bytes;
  if (reader.error != null) {
    throw const FormatException('Chrome could not read the file. Try a local copy.');
  } else if (result is Uint8List) {
    bytes = result;
  } else if (result is ByteBuffer) {
    bytes = result.asUint8List();
  } else {
    throw const FormatException('The browser returned an unsupported file format.');
  }
  if (bytes.length != file.size) {
    throw const FormatException('File read was incomplete. Select the file again.');
  }
  return PickedEvidenceFile(name: file.name, mimeType: file.type, bytes: bytes);
}
