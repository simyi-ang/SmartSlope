// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:html' as html;

void downloadTrainingCsv(String csv) {
  final blob = html.Blob([csv], 'text/csv;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  try {
    html.AnchorElement(href: url)
      ..download = 'smartslope_completed_experiments.csv'
      ..click();
  } finally {
    html.Url.revokeObjectUrl(url);
  }
}
