import 'dart:convert';
import 'dart:typed_data';

import '../models/structural_models.dart';
import 'fiber_pmm_and_src_checker.dart';
import 'mgt_exporter.dart';
import 'pdf_report_generator.dart';

/// Pure-Dart standard PKZIP (ISO/IEC 21320-1) uncompressed archive builder with IEEE 802.3 CRC-32.
/// Zero external package dependencies; compatible with Windows Explorer, macOS, Linux `unzip`, and Python `zipfile`.
class PureDartZipWriter {
  static final List<int> _crcTable = _buildCrc32Table();

  static List<int> _buildCrc32Table() {
    final table = List<int>.filled(256, 0);
    for (int n = 0; n < 256; n++) {
      int c = n;
      for (int k = 0; k < 8; k++) {
        if ((c & 1) != 0) {
          c = 0xEDB88320 ^ (c >>> 1);
        } else {
          c = c >>> 1;
        }
      }
      table[n] = c;
    }
    return table;
  }

  static int crc32(Uint8List bytes) {
    int c = 0xFFFFFFFF;
    for (int i = 0; i < bytes.length; i++) {
      c = _crcTable[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  final List<({String name, Uint8List data, int crc})> _entries = [];

  void addBytes(String fileName, Uint8List bytes) {
    _entries.add((name: fileName, data: bytes, crc: crc32(bytes)));
  }

  void addUtf8Text(String fileName, String content) {
    addBytes(fileName, Uint8List.fromList(utf8.encode(content)));
  }

  Uint8List build() {
    final out = BytesBuilder(copy: false);
    final central = BytesBuilder(copy: false);
    int localOffset = 0;

    void writeU16(BytesBuilder b, int v) {
      b.addByte(v & 0xFF);
      b.addByte((v >>> 8) & 0xFF);
    }

    void writeU32(BytesBuilder b, int v) {
      b.addByte(v & 0xFF);
      b.addByte((v >>> 8) & 0xFF);
      b.addByte((v >>> 16) & 0xFF);
      b.addByte((v >>> 24) & 0xFF);
    }

    // Standard DOS date/time (2026-12-10 12:00:00)
    const dosTime = (12 << 11) | (0 << 5) | 0;
    const dosDate = ((2026 - 1980) << 9) | (12 << 5) | 10;

    for (final e in _entries) {
      final nameBytes = utf8.encode(e.name);
      final size = e.data.length;

      // 1. Local File Header (0x04034b50)
      final lfh = BytesBuilder(copy: false);
      writeU32(lfh, 0x04034b50);
      writeU16(lfh, 20); // version needed (2.0)
      writeU16(lfh, 0x0800); // UTF-8 filename flag (bit 11)
      writeU16(lfh, 0); // compression 0 = STORE
      writeU16(lfh, dosTime);
      writeU16(lfh, dosDate);
      writeU32(lfh, e.crc);
      writeU32(lfh, size);
      writeU32(lfh, size);
      writeU16(lfh, nameBytes.length);
      writeU16(lfh, 0); // extra len
      lfh.add(nameBytes);

      final lfhBytes = lfh.takeBytes();
      out.add(lfhBytes);
      out.add(e.data);

      // 2. Central Directory Header (0x02014b50)
      writeU32(central, 0x02014b50);
      writeU16(central, 20); // version made by
      writeU16(central, 20); // version needed
      writeU16(central, 0x0800); // UTF-8 flag
      writeU16(central, 0); // STORE
      writeU16(central, dosTime);
      writeU16(central, dosDate);
      writeU32(central, e.crc);
      writeU32(central, size);
      writeU32(central, size);
      writeU16(central, nameBytes.length);
      writeU16(central, 0); // extra len
      writeU16(central, 0); // comment len
      writeU16(central, 0); // disk start
      writeU16(central, 0); // internal attrs
      writeU32(central, 0); // external attrs
      writeU32(central, localOffset);
      central.add(nameBytes);

      localOffset += lfhBytes.length + size;
    }

    final centralBytes = central.takeBytes();
    out.add(centralBytes);

    // 3. End of Central Directory Record (0x06054b50)
    final eocd = BytesBuilder(copy: false);
    writeU32(eocd, 0x06054b50);
    writeU16(eocd, 0); // disk number
    writeU16(eocd, 0); // central dir start disk
    writeU16(eocd, _entries.length);
    writeU16(eocd, _entries.length);
    writeU32(eocd, centralBytes.length);
    writeU32(eocd, localOffset);
    writeU16(eocd, 0); // comment length
    out.add(eocd.takeBytes());

    return out.takeBytes();
  }

  /// Extracts entry filenames from a PKZIP byte buffer (used for integrity & unit test verification).
  static List<String> listEntryFileNames(Uint8List zipBytes) {
    final bd = ByteData.sublistView(zipBytes);
    final names = <String>[];
    int offset = 0;
    while (offset + 30 <= zipBytes.length) {
      final sig = bd.getUint32(offset, Endian.little);
      if (sig != 0x04034b50) break;
      final compSize = bd.getUint32(offset + 18, Endian.little);
      final nameLen = bd.getUint16(offset + 26, Endian.little);
      final extraLen = bd.getUint16(offset + 28, Endian.little);
      final nameStart = offset + 30;
      if (nameStart + nameLen > zipBytes.length) break;
      names.add(utf8.decode(zipBytes.sublist(nameStart, nameStart + nameLen)));
      offset = nameStart + nameLen + extraLen + compSize;
    }
    return names;
  }
}

/// Pure-Dart openBIM IFC 4.3 (ISO 16739-1) STEP Exporter for Structural Engineer Hand-off.
class Ifc43Exporter {
  Ifc43Exporter._();

  static String generateIfcStep(BuildingConfig config) {
    final sb = StringBuffer();
    sb.writeln('ISO-10303-21;');
    sb.writeln('HEADER;');
    sb.writeln("FILE_DESCRIPTION(('ViewDefinition [StructuralAnalysisView]'),'2;1');");
    sb.writeln("FILE_NAME('${config.name.replaceAll("'", "")}.ifc','2026-12-10T12:00:00',('BIM StressSim 3D'),('MinaryHub'),'BIM StressSim 3D v4.2','BIM StressSim 3D','');");
    sb.writeln("FILE_SCHEMA(('IFC4X3'));");
    sb.writeln('ENDSEC;');
    sb.writeln('DATA;');
    sb.writeln("#1=IFCPROJECT('0BIMSTRESSSIM000000001',#2,'${config.name.replaceAll("'", "")}',\$,\$,\$,\$,(),#3);");
    sb.writeln('#2=IFCOWNERHISTORY(#4,#5,\$,.ADDED.,\$,\$,\$,1796800000);');
    sb.writeln('#3=IFCUNITASSIGNMENT((#6,#7));');
    sb.writeln('#4=IFCPERSONANDORGANIZATION(#8,#9,\$);');
    sb.writeln("#5=IFCAPPLICATION(#9,'4.2','BIM StressSim 3D','BIMSTRESSSIM');");
    sb.writeln('#6=IFCSIUNIT(*,.LENGTHUNIT.,\$,.METRE.);');
    sb.writeln('#7=IFCSIUNIT(*,.FORCEUNIT.,.KILO.,.NEWTON.);');
    sb.writeln("#8=IFCPERSON(\$,'Engineer',\$ ,\$,\$,\$,\$,\$);");
    sb.writeln("#9=IFCORGANIZATION(\$,'MinaryHub',\$,\$,\$);");

    int id = 10;
    final gz = config.gridZ;
    final gx = config.gridX;
    final gy = config.gridY;

    // Storeys
    for (int s = 1; s <= config.stories; s++) {
      final elev = gz[s - 1].toStringAsFixed(3);
      sb.writeln("#$id=IFCBUILDINGSTOREY('STOREY00$s',#2,'${s}F',\$,\$,\$,\$,\$,.ELEMENT.,$elev);");
      id++;
    }

    // Columns (compatible with IfcImporter.parseIfcStep coordinate extractor)
    int colNum = 1;
    for (final x in gx) {
      for (final y in gy) {
        final ptId = id++;
        final plId = id++;
        final colId = id++;
        sb.writeln('#$ptId=IFCCARTESIANPOINT((${x.toStringAsFixed(3)},${y.toStringAsFixed(3)},0.000));');
        sb.writeln('#$plId=IFCAXIS2PLACEMENT3D(#$ptId,\$,\$);');
        sb.writeln("#$colId=IFCCOLUMN('COL$colNum',#2,'C$colNum','${config.columnSection.code}',\$,#$plId,\$,'C$colNum',.COLUMN.);");
        colNum++;
      }
    }

    // Floor Girders / Beams (X and Y directions per floor)
    int beamNum = 1;
    for (int s = 1; s <= config.stories; s++) {
      for (int ix = 0; ix < config.baysX; ix++) {
        for (int iy = 0; iy < gy.length; iy++) {
          final beamId = id++;
          final tag = 'GX${ix + 1}_${iy + 1}-${s}F';
          sb.writeln(
            "#$beamId=IFCBEAM('BEAM$beamNum',#2,'$tag','${config.beamXSection.code}',\$,\$,\$,'$tag',.BEAM.);",
          );
          beamNum++;
        }
      }
      for (int ix = 0; ix < gx.length; ix++) {
        for (int iy = 0; iy < config.baysY; iy++) {
          final beamId = id++;
          final tag = 'GY${ix + 1}_${iy + 1}-${s}F';
          sb.writeln(
            "#$beamId=IFCBEAM('BEAM$beamNum',#2,'$tag','${config.beamYSection.code}',\$,\$,\$,'$tag',.BEAM.);",
          );
          beamNum++;
        }
      }
    }

    // Floor Slabs
    for (int s = 1; s <= config.stories; s++) {
      final slabId = id++;
      sb.writeln("#$slabId=IFCSLAB('SLAB$s',#2,'SLAB-${s}F','t=${config.slabThicknessMm.toStringAsFixed(0)}mm',\$,\$,\$,'SLAB$s',.FLOOR.);");
    }

    // Core Shear Walls
    for (final w in config.shearWalls) {
      final wallId = id++;
      sb.writeln("#$wallId=IFCWALL('${w.id}',#2,'${w.label}','t=${w.thicknessMm.toStringAsFixed(0)}mm',\$,\$,\$,'${w.id}',.SHEAR.);");
    }

    // Placed Heavy Equipment Proxies
    for (final obj in config.placedObjects) {
      final proxyId = id++;
      final safeName = obj.name.replaceAll("'", '');
      final desc =
          '${obj.floor}F (${obj.xM.toStringAsFixed(2)}m,${obj.yM.toStringAsFixed(2)}m) ${obj.weightKg.toStringAsFixed(0)}kg x${obj.dynamicImpactFactor.toStringAsFixed(2)}';
      sb.writeln(
        "#$proxyId=IFCBUILDINGELEMENTPROXY('${obj.id}',#2,'$safeName','$desc',\$,\$,\$,'${obj.id}',.ELEMENT.);",
      );
    }

    sb.writeln('ENDSEC;');
    sb.writeln('END-ISO-10303-21;');
    return sb.toString();
  }
}

/// 1-Click Progressive-Disclosure Bridge between Non-Expert Screening and Licensed Structural Engineer Review.
/// Bundles 5 industry-standard deliverables into a single `.zip` file:
///   1. `01_Executive_Safety_Report_A4.pdf` (2-page client/owner visual report)
///   2. `02_KDS41_Detailed_Calculation_Sheet.md` (traceable KDS 41 equations, Fiber P-M-M, eccentric punching)
///   3. `03_Midas_Gen_Model.mgt` (direct import into midas Gen)
///   4. `04_OpenBIM_Model_IFC4x3.ifc` (direct import into Revit / Tekla / IFC viewers)
///   5. `05_BIM_StressSim_Project.bims.json` (lossless BIM StressSim 3D project source)
class EngineerHandoffPackager {
  EngineerHandoffPackager._();

  static Uint8List buildPackageZip({
    required SimulationResult result,
    required List<ObjectThresholdAssessment> objectAssessments,
    required PlainLanguageReport plainReport,
    PlateSlabFemResult? plateResult,
    ModalVibrationResult? modalResult,
    EnvelopeAnalysisResult? envelopeResult,
    MovingPathAnalysisResult? movingPathResult,
    List<SlabOpening> openings = const [],
  }) {
    final zip = PureDartZipWriter();

    // 1. A4 2-Page PDF Executive & Engineering Summary
    final pdfBytes = CommercialPdfReportGenerator.generateReportBytes(
      result: result,
      objectAssessments: objectAssessments,
      plainReport: plainReport,
      plateResult: plateResult,
      modalResult: modalResult,
      envelopeResult: envelopeResult,
      movingPathResult: movingPathResult,
      openings: openings,
    );
    zip.addBytes('01_Executive_Safety_Report_A4.pdf', pdfBytes);

    // 2. Traceable KDS 41 Calculation Sheet (Markdown)
    final calcMd = MemberDiagramProbe.generateTraceableCalculationSheet(
      result,
      assessments: objectAssessments,
    );
    zip.addUtf8Text('02_KDS41_Detailed_Calculation_Sheet.md', calcMd);

    // 3. midas Gen .mgt Structural Analysis Model
    final mgtText = MidasMgtExporter.generateMgt(result);
    zip.addUtf8Text('03_Midas_Gen_Model.mgt', mgtText);

    // 4. openBIM IFC 4.3 STEP Model
    final ifcText = Ifc43Exporter.generateIfcStep(result.config);
    zip.addUtf8Text('04_OpenBIM_Model_IFC4x3.ifc', ifcText);

    // 5. Lossless .bims Project JSON
    final bimsJson = MidasMgtExporter.generateProjectJson(result.config);
    zip.addUtf8Text('05_BIM_StressSim_Project.bims.json', bimsJson);

    return zip.build();
  }
}
