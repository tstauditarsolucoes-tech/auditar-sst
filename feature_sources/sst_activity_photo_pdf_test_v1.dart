import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../lib/services/sst_activity_photo_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aS8AAAAASUVORK5CYII=');
  test('one to twenty photos; four per page', () {
    for (final count in [1, 4, 5, 8, 20]) {
      expect(SstActivityPhotoPdf.pageCount(count), (count + 3) ~/ 4);
    }
    expect(() => SstActivityPhotoPdf.pageCount(0), throwsArgumentError);
    expect(() => SstActivityPhotoPdf.pageCount(21), throwsArgumentError);
    expect(() => SstActivityPhoto(Uint8List(0), 'Foto'), throwsArgumentError);
    expect(() => SstActivityPhoto(pixel, ' '), throwsArgumentError);
  });
  test('five photos generate PDF and reject missing metadata', () async {
    final photos = List.generate(5, (i) => SstActivityPhoto(pixel, 'Foto '+i.toString()));
    Future<Uint8List> build(String company) => SstActivityPhotoPdf.generate(
      company: company, activity: SstActivityPhotoPdf.categories.first,
      date: DateTime(2026,12,11), location: 'Sala de treinamento',
      responsible: 'Técnico SST', photos: photos, includeLogo: false);
    final bytes = await build('Empresa de teste');
    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    // PDF page-tree count; compressed page content does not hide the page tree.
    final text = latin1.decode(bytes);
    expect(RegExp(r'/Count\s+2\b').hasMatch(text), isTrue);
    await expectLater(build(''), throwsArgumentError);
  });
}
