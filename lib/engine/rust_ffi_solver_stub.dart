import 'dart:typed_data';

class NativeModalSolution {
  final List<double> frequenciesHz;
  final List<Float64List> modeShapes;
  const NativeModalSolution({
    required this.frequenciesHz,
    required this.modeShapes,
  });
}

/// Web fallback stub (dart:ffi unavailable in browsers).
class RustFfiSolver {
  static bool get isAvailable => false;
  static int get abiVersion => 0;
  static String get engineLabel => 'Dart Banded FEM (Web)';

  static bool get hasMultiRhs => false;

  static Float64List? solveBandedSpd(
    Float64List aBand,
    Float64List rhs,
    int n,
    int bw,
  ) =>
      null;

  static List<Float64List>? solveBandedSpdMultiRhs(
    Float64List aBand,
    List<Float64List> rhsList,
    int n,
    int bw,
  ) =>
      null;

  static NativeModalSolution? solveModalBanded(
    Float64List kBand,
    Float64List massDiag,
    int n,
    int bw, {
    int numModes = 3,
    int maxIter = 80,
  }) =>
      null;
}
