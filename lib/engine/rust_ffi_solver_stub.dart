import 'dart:typed_data';

/// Web stub (no dart:ffi) - automatically falls back to pure Dart FEM solver.
class RustFfiSolver {
  static bool get isAvailable => false;
  static String get engineLabel => 'Dart Banded FEM';
  static int get abiVersion => 0;

  static Float64List? solveBandedSpd(
    Float64List aBand,
    Float64List rhs,
    int n,
    int bw,
  ) =>
      null;
}
