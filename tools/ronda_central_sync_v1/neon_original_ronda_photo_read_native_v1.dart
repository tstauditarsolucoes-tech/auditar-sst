// Ronda na Central (Android e Windows): a foto do item é o arquivo do aparelho.
import 'dart:io';
import 'dart:typed_data';

Future<Uint8List?> readRondaPhoto(String path, String companyId) async {
  final value = path.trim();
  if (value.isEmpty) return null;
  try {
    final file = File(value);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}
