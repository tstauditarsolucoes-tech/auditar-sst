// Ronda na Central (Web): a foto do item fica no armazenamento local da Web
// desta conta e empresa (o mesmo da Ronda Expressa na Web).
import 'dart:typed_data';
import '../services/express_round_web_photos_v1.dart' show expressRoundPhotoBytesOrNull;

Future<Uint8List?> readRondaPhoto(String path, String companyId) =>
    expressRoundPhotoBytesOrNull(path, companyId);
