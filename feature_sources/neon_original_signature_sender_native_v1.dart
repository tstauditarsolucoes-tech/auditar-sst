// Reuse authenticated private HTTPS upload; no legacy endpoint.
import 'neon_media_http_v1.dart';
import 'neon_media_queue_v1.dart';
NeonMediaSender originalSignatureSender(String epoch)=>NeonMediaHttp(epoch).upload;
