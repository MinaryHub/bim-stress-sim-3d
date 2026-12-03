import 'dart:convert';

import '../models/structural_models.dart';
import 'midas_http.dart';

class MidasApiPushResult {
  final bool success;
  final int statusCode;
  final String message;

  const MidasApiPushResult({
    required this.success,
    required this.statusCode,
    required this.message,
  });
}

/// midas Gen NX REST API (MAPI-Key) payload generator & live workstation push client.
class MidasGenApiClient {
  /// Builds midas Gen NX Civil/Gen REST API JSON bundle (/db/matl, /db/sect, /db/node, /db/elem, /db/cons).
  static Map<String, dynamic> buildApiBundle(SimulationResult result) {
    final cfg = result.config;
    final mat = cfg.material;

    final nodesMap = <String, dynamic>{};
    for (final n in result.nodes) {
      nodesMap['${n.id + 1}'] = {
        'X': double.parse(n.x.toStringAsFixed(3)),
        'Y': double.parse(n.y.toStringAsFixed(3)),
        'Z': double.parse(n.z.toStringAsFixed(3)),
      };
    }

    final elemsMap = <String, dynamic>{};
    for (final m in result.members) {
      final secId = switch (m.role) {
        MemberRole.column => 1,
        MemberRole.beamX => 2,
        MemberRole.beamY => 3,
      };
      elemsMap['${m.id}'] = {
        'TYPE': 'BEAM',
        'MATL': 1,
        'SECT': secId,
        'NODE': [m.startNodeId + 1, m.endNodeId + 1],
        'ANGLE': 0,
      };
    }

    final supportsMap = <String, dynamic>{};
    final dofStr = cfg.supportType == SupportType.fixed ? '111111' : '111000';
    for (final n in result.nodes.where((e) => e.isSupport)) {
      supportsMap['${n.id + 1}'] = {
        'ITEMS': [
          {'ID': 1, 'GROUP_NAME': '', 'CONSTRAINT': dofStr},
        ],
      };
    }

    return {
      'metadata': {
        'generator': 'BIM StressSim 3D v3.0',
        'project': cfg.name,
        'standard': 'KDS 41',
        'endpoints': ['/db/matl', '/db/node', '/db/elem', '/db/cons', '/doc/ANAL'],
      },
      '/db/matl': {
        'Assign': {
          '1': {
            'TYPE': mat.isSteel ? 'STEEL' : 'CONC',
            'NAME': mat.code,
            'PARAM': [
              {
                'P_TYPE': 2,
                'ELAST': mat.eKNm2,
                'POISN': mat.poissonRatio,
                'DEN': mat.unitWeightKNm3,
              },
            ],
          },
        },
      },
      '/db/node': {'Assign': nodesMap},
      '/db/elem': {'Assign': elemsMap},
      '/db/cons': {'Assign': supportsMap},
    };
  }

  static String buildPrettyJson(SimulationResult result) =>
      const JsonEncoder.withIndent('  ').convert(buildApiBundle(result));

  /// Pushes nodes & elements live to a running midas Gen NX API endpoint using MAPI-Key header.
  static Future<MidasApiPushResult> pushToLiveEndpoint({
    required String baseUrl,
    required String mapiKey,
    required SimulationResult result,
  }) async {
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleanBase.isEmpty || mapiKey.trim().isEmpty) {
      return const MidasApiPushResult(
        success: false,
        statusCode: 0,
        message: 'midas Gen API Base URL과 MAPI-Key를 모두 입력해 주세요.',
      );
    }

    final bundle = buildApiBundle(result);
    final nodeResp = await postMidasJson(
      url: '$cleanBase/db/node',
      mapiKey: mapiKey.trim(),
      jsonBody: jsonEncode(bundle['/db/node']),
    );
    if (!nodeResp.success) return nodeResp;

    final elemResp = await postMidasJson(
      url: '$cleanBase/db/elem',
      mapiKey: mapiKey.trim(),
      jsonBody: jsonEncode(bundle['/db/elem']),
    );
    return elemResp;
  }
}
