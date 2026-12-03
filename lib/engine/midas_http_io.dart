import 'dart:convert';
import 'dart:io';

import 'midas_api_client.dart';

Future<MidasApiPushResult> postMidasJson({
  required String url,
  required String mapiKey,
  required String jsonBody,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
  try {
    final uri = Uri.parse(url);
    final req = await client.postUrl(uri);
    req.headers.set('Content-Type', 'application/json');
    req.headers.set('MAPI-Key', mapiKey);
    req.add(utf8.encode(jsonBody));
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    final ok = resp.statusCode >= 200 && resp.statusCode < 300;
    return MidasApiPushResult(
      success: ok,
      statusCode: resp.statusCode,
      message: ok
          ? 'midas Gen API 전송 성공 (HTTP ${resp.statusCode})'
          : 'API 오류 (HTTP ${resp.statusCode}): ${body.length > 120 ? body.substring(0, 120) : body}',
    );
  } catch (e) {
    return MidasApiPushResult(
      success: false,
      statusCode: 0,
      message: '연결 실패: $e',
    );
  } finally {
    client.close(force: true);
  }
}
