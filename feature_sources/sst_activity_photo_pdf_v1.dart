import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class SstActivityPhoto {
  SstActivityPhoto(Uint8List bytes, String caption)
      : bytes = Uint8List.fromList(bytes), caption = caption.trim() {
    if (bytes.isEmpty || bytes.length > 10 * 1024 * 1024 ||
        this.caption.isEmpty || this.caption.length > 180) {
      throw ArgumentError('Foto ou legenda inválida (até 10 MB e 180 caracteres).');
    }
  }
  final Uint8List bytes;
  final String caption;
}

class SstActivityPhotoPdf {
  static const categories = <String>[
    'Integração de segurança', 'Treinamento', 'DDS', 'Reunião da CIPA',
    'Simulado de emergência', 'Campanha de segurança',
    'Demonstração de EPI', 'Outra atividade de SST',
  ];
  static const ink = PdfColor(0.09, 0.22, 0.31);
  static const green = PdfColor(0.08, 0.43, 0.31);

  static int pageCount(int photos) {
    if (photos < 1 || photos > 20) throw ArgumentError('Inclua de 1 a 20 fotografias.');
    return (photos + 3) ~/ 4;
  }

  static Future<Uint8List> generate({
    required String company,
    required String activity,
    required DateTime date,
    required String location,
    required String responsible,
    required List<SstActivityPhoto> photos,
    String duration = '',
    int? participants,
    Uint8List? signature,
    bool includeLogo = true,
  }) async {
    final pages = pageCount(photos.length);
    if (!categories.contains(activity) ||
        [company, location, responsible].any((s) => s.trim().isEmpty || s.length > 120) ||
        duration.length > 60 || (participants != null && participants < 1)) {
      throw ArgumentError('Revise os dados do registro.');
    }
    if (photos.fold<int>(0, (sum, p) => sum + p.bytes.length) > 30 * 1024 * 1024) {
      throw ArgumentError('O conjunto de fotos excede 30 MB.');
    }
    final images = photos.map((p) => pw.MemoryImage(p.bytes)).toList();
    final mark = signature == null ? null : pw.MemoryImage(signature);
    pw.MemoryImage? logo;
    if (includeLogo) {
      try {
        final asset = await rootBundle.load('assets/branding/auditar_logo.jpg');
        logo = pw.MemoryImage(asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes));
      } catch (_) {}
    }
    final doc = pw.Document(compress: true);
    final formattedDate = date.day.toString().padLeft(2, '0')+'/'+date.month.toString().padLeft(2, '0')+'/'+date.year.toString();
    pw.Widget line(String label, String value) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Text('$label: $value', style: const pw.TextStyle(fontSize: 10, color: ink)),
    );
    for (var page = 0; page < pages; page++) {
      final start = page * 4;
      pw.Widget tile(int index) {
        if (index >= photos.length) return pw.Expanded(child: pw.SizedBox());
        return pw.Expanded(child: pw.Container(
          padding: const pw.EdgeInsets.all(6),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey400)),
          child: pw.Column(children: [
            pw.Container(height: 157, width: double.infinity,
              child: pw.Image(images[index], fit: pw.BoxFit.contain)),
            pw.SizedBox(height: 5),
            pw.SizedBox(height: 42, child: pw.Text(
              (index+1).toString()+'. '+photos[index].caption,
              style: const pw.TextStyle(fontSize: 9, color: ink),
            )),
          ]),
        ));
      }
      doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(children: [
              if (logo != null) pw.Container(width: 80, height: 40,
                child: pw.Image(logo!, fit: pw.BoxFit.contain)),
              pw.Expanded(child: pw.Text('AUDITAR SOLUÇÕES',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: green))),
            ]),
            pw.Divider(color: green),
            pw.Center(child: pw.Text('REGISTRO FOTOGRÁFICO',
              style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold, color: ink))),
            pw.SizedBox(height: 8),
            line('Empresa', company), line('Atividade', activity),
            line('Data', formattedDate), line('Local', location),
            line('Responsável', responsible),
            if (duration.trim().isNotEmpty) line('Carga horária', duration),
            if (participants != null) line('Participantes', participants.toString()),
            pw.SizedBox(height: 10),
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              tile(start), pw.SizedBox(width: 8), tile(start + 1),
            ]),
            pw.SizedBox(height: 8),
            if (start + 2 < photos.length)
              pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                tile(start + 2), pw.SizedBox(width: 8), tile(start + 3),
              ]),
            pw.Spacer(),
            if (page == pages - 1) ...[
              if (mark != null) pw.Center(child: pw.Container(width: 150, height: 35,
                child: pw.Image(mark, fit: pw.BoxFit.contain))),
              pw.Center(child: pw.Container(width: 245,
                decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: ink))),
                padding: const pw.EdgeInsets.only(top: 4),
                child: pw.Text(responsible, textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 10)))),
              pw.SizedBox(height: 4),
              pw.Center(child: pw.Text(mark == null ? 'Assinatura a colher' : 'Assinatura manuscrita registrada',
                style: const pw.TextStyle(fontSize: 8))),
            ],
            pw.SizedBox(height: 8),
            pw.Divider(color: green),
            pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
              pw.Text('Evidência complementar de SST', style: const pw.TextStyle(fontSize: 8)),
              pw.Text('Página '+(page+1).toString()+' de '+pages.toString(), style: const pw.TextStyle(fontSize: 8)),
            ]),
          ],
        ),
      ));
    }
    return doc.save();
  }
}
