import 'midas_api_client.dart';

Future<MidasApiPushResult> postMidasJson({
  required String url,
  required String mapiKey,
  required String jsonBody,
}) async {
  return const MidasApiPushResult(
    success: false,
    statusCode: 0,
    message: '웹 브라우저 CORS 정책으로 인해 직접 API 전송은 데스크톱/Android 앱에서 지원됩니다. JSON 페이로드를 복사해 사용하세요.',
  );
}
