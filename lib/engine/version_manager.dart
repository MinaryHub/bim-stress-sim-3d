import 'dart:convert';

import '../models/structural_models.dart';
import 'app_l10n.dart';

/// Semantic Version (SemVer) parser and comparator.
class SemVer implements Comparable<SemVer> {
  final int major;
  final int minor;
  final int patch;

  const SemVer(this.major, this.minor, this.patch);

  static SemVer parse(String raw) {
    final clean = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    final parts = clean.split('.');
    final maj = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 0) : 0;
    final min = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
    final pat = parts.length > 2 ? (int.tryParse(parts[2]) ?? 0) : 0;
    return SemVer(maj, min, pat);
  }

  @override
  int compareTo(SemVer other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator >(SemVer other) => compareTo(other) > 0;
  bool operator <(SemVer other) => compareTo(other) < 0;
  bool operator >=(SemVer other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is SemVer &&
      major == other.major &&
      minor == other.minor &&
      patch == other.patch;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

class ChangelogEntry {
  final String version;
  final String date;
  final String title;
  final List<String> highlights;

  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.title,
    required this.highlights,
  });
}

/// Central application version & changelog registry.
class AppVersionInfo {
  static const String appName = 'BIM StressSim 3D';
  static const String currentVersion = '4.3.1';
  static const int buildNumber = 16;
  static const String githubOwner = 'MinaryHub';
  static const String githubRepo = 'bim-stress-sim-3d';

  static SemVer get currentSemVer => SemVer.parse(currentVersion);
  static String get displayVersion => 'v$currentVersion (Build $buildNumber)';
  static String get latestReleaseApiUrl =>
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static String get releasesWebUrl =>
      'https://github.com/$githubOwner/$githubRepo/releases';

  static const List<ChangelogEntry> changelog = [
    ChangelogEntry(
      version: 'v4.3.1',
      date: '2026-12-29',
      title: 'Minimal Dark-Slate UI Redesign, Zero-Overlap 3D Viewport HUD & Streamlined Guided Flow',
      highlights: [
        'Introduced unified minimal dark-slate design tokens (UiTokens) across Material 3 ThemeData, cards, hairline borders, buttons, sliders, segmented controls, and navigation chrome',
        'Fixed Desktop 3D viewport top HUD overlap/overflow using responsive LayoutBuilder positioning (>=860px side-by-side / <860px clean 2-row separation) with streamlined status & metric badges',
        'Simplified AppBar with quiet ghost/subtle buttons and hairline dividers, hiding Pro-only controls while focused in Easy Mode',
        'Replaced heavy gradient Easy Mode header with a compact 1-line 3-step stepper (1 Building › 2 Place › 3 Explain & Fix), eliminated double-nested boxes in EasyLoadExplanationCard & Auto-Fix rows, and converted Pro blueprint templates into a compact horizontal scroll strip',
      ],
    ),
    ChangelogEntry(
      version: 'v4.3.0',
      date: '2026-12-17',
      title: 'Guided Building & Equipment Auto-Fill (Drawing/Spec Upload + Manual Input) & 6-Step Plain-Language Load Explainer',
      highlights: [
        'Building Drawing Auto-Fill & Manual Physical Conditions Editor: extract stories, story height, X/Y spans, material/system, slab thickness, column/beam sections, floor live load, and embedded equipment schedules from PDF/DXF/IFC/MGT/notes or edit directly',
        'Custom Equipment Studio & Spec/Schedule Auto-Fill: create/edit multiple custom objects (name, kg/ton weight, independent W×D×H, XY coordinates, 1-tap safe-spot/column snaps, vibration/moving impact factors) or auto-fill single spec sheets & multi-item equipment schedules',
        'Interactive 2D Safe-Zone Heatmap Upgrades: blueprint floor-plan image overlay, floor switcher pills, tap-to-select multiple items, canvas name/weight badges, and live plain-language readout strip',
        '6-Step Plain-Language Load Explanation Card (EN/KO): car/adult weight analogies, floor contact pressure vs design load (kg/m²), tributary beam & corner column load-split percentages (%), punching water-cup analogy, floor sag ratio, and max allowable weight (kg)',
      ],
    ),
    ChangelogEntry(
      version: 'v4.2.1',
      date: '2026-12-10',
      title: 'Canvas CJK Font Rendering Polish & Refreshed v4.2 Documentation/Screenshots',
      highlights: [
        'Added explicit Roboto + Korean CJK font fallback chain (Noto Sans KR / Malgun Gothic / Apple SD Gothic Neo) across 3D viewport callouts, 2D floor plan canvas labels, P-M interaction diagram axes, and global Material ThemeData',
        'Refreshed all 19 Desktop, Android Mobile, and App Store marketing screenshots plus README.md documentation for v4.2 capabilities',
      ],
    ),
    ChangelogEntry(
      version: 'v4.2.0',
      date: '2026-12-10',
      title: 'Pro CAE Fidelity (24-Fiber P-M-M · SRC · Eccentric Punching · Multi-RHS) + 10-Sec Smart Estimator & 1-Click Engineer .zip',
      highlights: [
        'Rust FFI ABI 420 single-factorization Multi-RHS Cholesky solver + All-Combo (LC1~LC7) Envelope Safe-Zone Heatmap & UI memoization',
        '10-Second Smart Building Estimator (inferred KBC/KDS specs without blueprints) + Conservative (-15%) Uncertainty Safety Band, Dynamic Impact Factor (1.0x/1.25x/1.35x), and Multi-Equipment Arrays',
        '3D Direct Equipment Dragging on floor planes & 3D Animated Tributary Load-Path Flow (Equipment -> 4 Beams -> 4 Columns -> Foundations)',
        '24-Fiber Strain-Compatibility RC Column P-M-M, KDS 41 30 20 Encased SRC Composite design, Eccentric Punching Shear (unbalanced moment transfer), RC T-Beam Flange, Joint Rigid End Zone, Floor Rigid Diaphragm, and interactive P-M / x-L Force Probe / Traceable KDS Calc Sheet dialog',
        '1-Click Structural Engineer Review Package (.zip) bundling A4 PDF + KDS 41 Calc Sheet (.md) + midas Gen (.mgt) + OpenBIM IFC4x3 (.ifc) + Project (.bims.json)',
      ],
    ),
    ChangelogEntry(
      version: 'v4.1.2',
      date: '2026-12-09',
      title: 'Official Windows x64 Setup Installer (.exe) + .bims File Association & Auto-Updater Support',
      highlights: [
        'Added official Windows x64 Setup Installer (BIM-StressSim-3D-v4.1.2-windows-x64-setup.exe) built with Inno Setup 6 (Start Menu, Desktop shortcut, clean upgrades, uninstaller)',
        'Added optional .bims BIM project file association on Windows so double-clicking .bims files launches BIM StressSim 3D directly',
        'Updated Windows in-app AutoUpdaterService to prefer the .exe Setup Installer over portable .zip archives',
      ],
    ),
    ChangelogEntry(
      version: 'v4.1.1',
      date: '2026-12-08',
      title: 'Prominent Analyze / Deep Lab Controls & Auto-Solved Status Strip (Desktop · Mobile · Easy Mode)',
      highlights: [
        'Added persistent Auto-Solved ✓ (ms) status bar with 1-tap Analyze & Lab buttons at the top of Desktop sidebar and Mobile Objects/Model tabs',
        'Replaced icon-only Mobile AppBar flask button with a clear labeled Analyze (분석) button while keeping narrow 412px phone layouts overflow-free',
        'Added Auto-Solved badge, explicit Analyze trigger with live SnackBar summary (solve time, safety score, max ratio, Deep Lab link), and Deep Lab shortcut inside Easy Mode',
      ],
    ),
    ChangelogEntry(
      version: 'v4.1.0',
      date: '2026-12-08',
      title: 'Easy ⇄ Pro Dual-Mode UX · KDS 41 RSA/Cracked RC/Winkler/VE/V&V · Kreate 3D Bridge · EN/KO & Mobile UI',
      highlights: [
        'Easy ⇄ Pro 1-Tap Dual-Mode Workspace with 2D Floor Safe-Zone Heatmap (Green/Amber/Red) & 1-Click Auto-Fixer (Auto-Move, Spreader Plate, Auto-Upgrade)',
        'KDS 41 17 00 RC Cracked Section Stiffness (0.35Ig/0.70Ig), Winkler Elastic Soil Spring foundation settlement (ks), and Dynamic Response Spectrum Analysis (RSA · CQC/SRSS)',
        'Non-blocking Dart Isolate.run async solver pipeline, KDS 41 VE Auto-Design Optimizer, and Live 5-Benchmark V&V Certification Suite (VV-01..VV-05)',
        'Bidirectional Kreate 3D CAD Live Bridge (bridge.json) & vertex-colored glTF 2.0 (.glb) KDS 41 stress exporter',
        'Full EN/KO bilingual localization (English default) & Mobile UI overhaul with vertical 3D tool rail and ubiquitous v4.1.0 (Build 10) version badges',
      ],
    ),
    ChangelogEntry(
      version: 'v4.0.1',
      date: '2026-12-04',
      title: 'Android 인플레이스 덮어쓰기 업데이트 안정화 (PackageInstaller Session API · v1/v2/v3 서명)',
      highlights: [
        'Android 공식 PackageInstaller Session API 도입 — Samsung One UI / Android 12~16에서 기존 앱 데이터 유지하며 바로 덮어쓰기 업데이트',
        'APK v1+v2+v3 서명 스킴 동시 적용 및 다운로드 APK 무결성(PK 헤더/크기)·서명 일치 사전 검증 추가',
        'v3.3.1 / v4.0.0과 동일한 영구 릴리스 서명 키(SHA-256 e2fb407b...) 유지로 삭제 없는 연속 업데이트 보장',
      ],
    ),
    ChangelogEntry(
      version: 'v4.0.0',
      date: '2026-12-03',
      title: 'Commercial Edition — 비전문가 쉬운 해석 · 판요소 FEM · 진동·포락·이동경로 · A4 PDF 보고서',
      highlights: [
        '비전문가 쉬운 해석 가이드: 0~100점 안전점수, 신호등 판정, 일상 비유(동전 두께 처짐·엘리베이터 정원·하이힐 뚫림), 원터치 해결책 & 초보자 용어 사전',
        '2D Mindlin-Reissner Q4 판요소(Plate Shell) 슬래브 FEM + 바닥 개구부(계단실·ELV·반입구) 응력 집중 해석',
        'Rust FFI v4.0 고유치(Modal) 솔버(Android arm64-v8a 포함) & AISC DG11 바닥 진동·회전장비(RPM) 공진 진단',
        'LC1~LC7 전 하중조합 자동 포락(Envelope) · 장비 반입 이동경로(Moving Load Path) · 3D 단면 절단(Section Cut) · 다중 사물 이격거리 검사',
        '발주처/현장 제출용 A4 2페이지 정식 PDF 구조검토서(벡터 2D 히트맵·차트·KDS 근거·서명란), Android SAF PDF 도면 불러오기/자동 일람표 인식, 로컬 자동저장 & 단위계(SI/tonf/US) 전환',
      ],
    ),
    ChangelogEntry(
      version: 'v3.3.1',
      date: '2026-12-03',
      title: 'Android 인앱 APK 업데이트 및 고정 릴리스 서명(Release Signing) 지원',
      highlights: [
        '영구 Android 릴리스 키스토어 서명 구성 적용 — 향후 버전 간 앱 삭제 없이 덮어쓰기 업데이트 지원',
        'Android 10~15 Scoped Storage 전용 다운로드 경로 + FileProvider 기반 [APK 바로 설치] 네이티브 연동 추가',
        'INTERNET / REQUEST_INSTALL_PACKAGES 권한 및 "알 수 없는 앱 설치" 권한 안내 자동 연결',
      ],
    ),
    ChangelogEntry(
      version: 'v3.3.0',
      date: '2026-12-03',
      title: '특정 층 사물 배치·임계치 진단 · 도면 사양 클릭 반영 · 정밀 3D/2D 시각화',
      highlights: [
        '건물 도면 파일(.dxf/.ifc/.mgt/.bims/도면 이미지) 불러오기 및 도면 연계 구조 사양(재료·슬래브·보·기둥·활하중·층수/스팬) 원클릭 반영',
        '특정 층 사물(중량 kg/t · 사이즈 W×D×H) 2D 평면 드래그 배치 및 3×3 접지하중 3D FEM 해석',
        'KDS 41 임계치(100%) 근접도 실시간 대시보드, 한계 중량(kg) 역산, 기둥 인접부 이동·하중분산판(+0.6m) 원터치 최적화',
        '정밀 3D 솔리드 셰이딩·X-Ray 투시·해석선 모드, 8×8 슬래브 등응력선(Iso-Stress Contours), 3D 기초 패드, 층고 데이텀, KDS 41 b0 펀칭전단 링 & CAD급 2D 평면도',
      ],
    ),
    ChangelogEntry(
      version: 'v3.2.0',
      date: '2026-12-03',
      title: '모바일 UI 전용 기능 대폭 강화 — 퀵 뷰 바 · 전체화면 3D · 원터치 보강 시트',
      highlights: [
        '모바일 3D 퀵 뷰 & 하중 필 바(검토비/BMD/SFD/처짐/지진Ex/변형/슬래브/하중표시) 및 전체화면 3D 집중 보기 모드',
        'KDS 41 휨/전단/PMM 진행률 바 · 원터치 단면 1단계 보강/축소 · 3D RFI 핀 등록 바텀시트 및 비겹침 선택 부재 도크',
        '모바일 현장 빠른 작업 FAB(4종 프리셋 캐러셀, LC1~LC7 하중조합, 장비 집중하중/RFI 즉시 배치, 기준안·리비전 저장)',
        '더블 탭 카메라 리셋, 확대된 모바일 부재 터치 반경(26px), 햅틱 피드백, 터치 제스처 가이드 및 하단 탭 실시간 배지',
      ],
    ),
    ChangelogEntry(
      version: 'v3.1.0',
      date: '2026-12-03',
      title: '자동 업데이트 · ISO 19650 버전관리 · 커스텀 앱 아이콘',
      highlights: [
        'GitHub Releases API 기반 자동 업데이트 확인 및 OS별 패키지 자동 다운로드',
        'ISO 19650 CDE 상태(WIP S0 / Shared S3 / Published A1) 프로젝트 리비전(P01→C01) 관리·복원·비교',
        'Windows(.ico), macOS(.appiconset), Linux, Android, Web 전 플랫폼 전용 3D 응력 앱 아이콘 적용',
        '실제 실행 화면 고해상도 데스크톱/모바일 스크린샷(screenshots/) 추가',
      ],
    ),
    ChangelogEntry(
      version: 'v3.0.0',
      date: '2026-12-03',
      title: 'Phase 3 엔터프라이즈 — Rust FFI · Q4 전단벽 · 지진/풍 · IFC 4.3',
      highlights: [
        '네이티브 Rust FFI 고속 FEM 선형 솔버(Banded Cholesky & Sparse CSR PCG)',
        '2D Q4 평면응력 쉘 코어 전단벽, KDS 41 17 00 지진(Ex/Ey)·풍(Wx) 및 P-Delta 2차 효과',
        'openBIM IFC 4.3 STEP 파서, midas Gen NX REST API(MAPI-Key) 푸시, 3D RFI 질의 핀',
      ],
    ),
    ChangelogEntry(
      version: 'v2.0.0',
      date: '2026-12-03',
      title: 'Phase 1~2 실무 고도화 — KDS 41 코드체크 · BMD/SFD · DXF/MGT',
      highlights: [
        '비정형 가변 스팬·층고, 개별 부재 단면 교체, 2차 보 양단 힌지(End Release)',
        'KDS 41 20 00 RC(휨·전단·P-M-M·장기처짐) / KDS 41 30 00 강구조(좌굴·LTB·PMM) 코드체크',
        '3D 휨모멘트도(BMD)/전단력도(SFD), 2D DXF 파서, midas .mgt 양방향 연동, PDF/HTML 보고서',
      ],
    ),
    ChangelogEntry(
      version: 'v1.0.0',
      date: '2026-12-02',
      title: '초기 크로스플랫폼 3D 내부 하중 응력 시뮬레이터 출시',
      highlights: [
        'Windows · Linux · macOS · Android 단일 코드베이스 3D 공간 골조 FEM 시뮬레이터',
        '4종 한국 건축 프리셋, 내부 장비 집중하중, 3D 응력 컨투어 및 BEP QA/QC Gate 1~3',
      ],
    ),
  ];
}

/// ISO 19650 CDE container status for project model version control.
enum Iso19650Status {
  wip('S0', 'WIP (Work in Progress)', 'WIP (작업 중)'),
  shared('S3', 'Shared (Review & Coord.)', 'Shared (검토·공유)'),
  published('A1', 'Published (Approved)', 'Published (승인·배포)');

  final String code;
  final String _en;
  final String _ko;
  String get label => tr(_en, _ko);
  const Iso19650Status(this.code, this._en, this._ko);
}

/// Versioned snapshot of a BIM structural model aligned with ISO 19650 BEP Section 4.
class ProjectRevision {
  final String revisionCode; // P01, P02 (WIP/Shared), C01, C02 (Published)
  final Iso19650Status status;
  final DateTime timestamp;
  final String author;
  final String note;
  final String modelName;
  final double maxCodeRatio;
  final double maxDeflectionMm;
  final int overstressedCount;
  final double concreteVolumeM3;
  final double steelWeightTon;
  final String configJson;

  const ProjectRevision({
    required this.revisionCode,
    required this.status,
    required this.timestamp,
    required this.author,
    required this.note,
    required this.modelName,
    required this.maxCodeRatio,
    required this.maxDeflectionMm,
    required this.overstressedCount,
    required this.concreteVolumeM3,
    required this.steelWeightTon,
    required this.configJson,
  });

  /// ISO 19650 compliant file name preview for this revision.
  String get isoFileName =>
      'PRJ01-STR-BLDA-ZZ-AN-S-0001-${status.code}-$revisionCode.bims';

  BuildingConfig decodeConfig() {
    final map = jsonDecode(configJson) as Map<String, dynamic>;
    return BuildingConfig.fromJson(map);
  }

  ProjectRevision copyWith({
    String? revisionCode,
    Iso19650Status? status,
    String? note,
  }) {
    return ProjectRevision(
      revisionCode: revisionCode ?? this.revisionCode,
      status: status ?? this.status,
      timestamp: timestamp,
      author: author,
      note: note ?? this.note,
      modelName: modelName,
      maxCodeRatio: maxCodeRatio,
      maxDeflectionMm: maxDeflectionMm,
      overstressedCount: overstressedCount,
      concreteVolumeM3: concreteVolumeM3,
      steelWeightTon: steelWeightTon,
      configJson: configJson,
    );
  }
}

/// Manages in-memory & serializable ISO 19650 project model revision history.
class ProjectRevisionManager {
  static String nextRevisionCode(
    List<ProjectRevision> existing,
    Iso19650Status status,
  ) {
    final prefix = status == Iso19650Status.published ? 'C' : 'P';
    int maxNum = 0;
    for (final rev in existing) {
      if (rev.revisionCode.startsWith(prefix)) {
        final n = int.tryParse(rev.revisionCode.substring(1)) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    return '$prefix${(maxNum + 1).toString().padLeft(2, '0')}';
  }

  static ProjectRevision createRevision({
    required List<ProjectRevision> existing,
    required SimulationResult result,
    required String note,
    Iso19650Status status = Iso19650Status.wip,
    String author = '구조엔지니어',
  }) {
    final code = nextRevisionCode(existing, status);
    return ProjectRevision(
      revisionCode: code,
      status: status,
      timestamp: DateTime.now(),
      author: author,
      note: note.trim().isEmpty ? '모델 스냅샷 저장' : note.trim(),
      modelName: result.config.name,
      maxCodeRatio: result.maxCodeRatio,
      maxDeflectionMm: result.maxDeflectionMm,
      overstressedCount: result.qaQc.overstressedMemberCount,
      concreteVolumeM3: result.takeoff.concreteVolumeM3,
      steelWeightTon: result.takeoff.steelWeightTon,
      configJson: jsonEncode(result.config.toJson()),
    );
  }
}
