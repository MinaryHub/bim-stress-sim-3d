import 'dart:math' as math;

import '../models/structural_models.dart';

class MgtImportResult {
  final BuildingConfig config;
  final int parsedNodes;
  final int parsedElements;
  final List<String> notes;

  const MgtImportResult({
    required this.config,
    required this.parsedNodes,
    required this.parsedElements,
    required this.notes,
  });
}

/// Bidirectional midas Gen (.mgt) text file importer reconstructing variable-grid BuildingConfig.
class MidasMgtImporter {
  static MgtImportResult parse(String mgtText, {BuildingConfig? fallback}) {
    final base = fallback ?? BuildingPresets.rcOffice5F;
    final lines = mgtText.split(RegExp(r'\r?\n'));

    String currentSection = '';
    String? projectName;
    MaterialSpec material = base.material;
    final sectionsById = <int, SectionSpec>{};
    final nodes = <int, Vec3>{};
    int elementCount = 0;
    SupportType supportType = base.supportType;
    final notes = <String>[];

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith(';')) {
        if (line.contains('Project :')) {
          projectName = line.split('Project :').last.trim();
        }
        continue;
      }

      if (line.startsWith('*')) {
        currentSection = line.split(RegExp(r'[\s,;]+')).first.toUpperCase();
        continue;
      }

      final parts = line.split(',').map((s) => s.trim()).toList();
      if (parts.isEmpty) continue;

      switch (currentSection) {
        case '*MATERIAL':
          if (parts.length >= 3) {
            final matName = parts[2];
            material = MaterialSpec.byCode(matName);
            notes.add('재료 매핑 완료: ${material.code}');
          }
          break;

        case '*SECTION':
          if (parts.length >= 3) {
            final secId = int.tryParse(parts[0]);
            final secName = parts[2];
            if (secId != null) {
              sectionsById[secId] = SectionSpec.anyByCode(secName);
            }
          }
          break;

        case '*NODE':
          if (parts.length >= 4) {
            final id = int.tryParse(parts[0]);
            final x = double.tryParse(parts[1]);
            final y = double.tryParse(parts[2]);
            final z = double.tryParse(parts[3]);
            if (id != null && x != null && y != null && z != null) {
              nodes[id] = Vec3(x, y, z);
            }
          }
          break;

        case '*ELEMENT':
          if (parts.length >= 6 && int.tryParse(parts[0]) != null) {
            elementCount++;
          }
          break;

        case '*CONSTRAINT':
          if (parts.length >= 2) {
            final dof = parts[1];
            if (dof.startsWith('111000')) {
              supportType = SupportType.pinned;
            } else if (dof.startsWith('111111')) {
              supportType = SupportType.fixed;
            }
          }
          break;
      }
    }

    if (nodes.length < 4) {
      throw const FormatException(
        '유효한 *NODE 데이터가 부족합니다 (최소 4개 이상의 3D 절점 필요).',
      );
    }

    List<double> extractSpans(Iterable<double> coords, double minStep) {
      final sorted = coords.toList()..sort();
      final unique = <double>[];
      for (final v in sorted) {
        if (unique.isEmpty || (v - unique.last).abs() > 0.05) {
          unique.add(v);
        }
      }
      if (unique.length < 2) return [minStep];
      final spans = <double>[];
      for (int i = 0; i < unique.length - 1; i++) {
        final d = (unique[i + 1] - unique[i]).clamp(2.0, 20.0);
        spans.add(double.parse(d.toStringAsFixed(2)));
      }
      return spans;
    }

    final spansX = extractSpans(nodes.values.map((v) => v.x), 7.2);
    final spansY = extractSpans(nodes.values.map((v) => v.y), 7.2);
    final storyHeights = extractSpans(nodes.values.map((v) => v.z), 3.9);

    // Limit extreme grid sizes so mobile/desktop remain responsive
    final safeSpansX = spansX.take(6).toList();
    final safeSpansY = spansY.take(5).toList();
    final safeStories = storyHeights.take(10).toList();

    final colSec = sectionsById[1] ?? base.columnSection;
    final bxSec = sectionsById[2] ?? base.beamXSection;
    final bySec = sectionsById[3] ?? bxSec;

    notes.add(
      '복원 그리드: X(${safeSpansX.join(", ")}m), Y(${safeSpansY.join(", ")}m), 층고(${safeStories.join(", ")}m)',
    );
    notes.add('지점 조건: ${supportType.label}');

    final cfg = base.copyWith(
      name: projectName ?? 'Imported midas Gen (.mgt)',
      system: material.isSteel ? StructuralSystem.steel : StructuralSystem.rc,
      spansX: safeSpansX,
      spansY: safeSpansY,
      storyHeights: safeStories,
      material: material,
      columnSection: colSec,
      beamXSection: bxSec,
      beamYSection: bySec,
      supportType: supportType,
      pointLoads: const [],
      lineLoads: const [],
      patchLoads: const [],
      memberOverrides: const {},
    );

    return MgtImportResult(
      config: cfg,
      parsedNodes: nodes.length,
      parsedElements: math.max(elementCount, 0),
      notes: notes,
    );
  }
}
