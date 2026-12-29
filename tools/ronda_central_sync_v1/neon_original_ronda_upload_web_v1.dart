// Ronda na Central (Web): envio pela mesma origem com o transporte do navegador.
import 'neon_browser_transport_v1.dart';
import 'neon_original_ronda_sync_v1.dart' show RondaPhotoUpload;

RondaPhotoUpload originalRondaPhotoUpload(String epoch) => (origin, token, meta, bytes) =>
    NeonBrowserTransport.originalPage(origin).uploadRondaPhoto(token,
        companyId: meta['companyId'] as String,
        recordId: (meta['recordId'] as String).substring(6),
        assetId: meta['assetId'] as String,
        epoch: epoch,
        mime: meta['mime'] as String,
        checksum: meta['sha256'] as String,
        bytes: bytes);
