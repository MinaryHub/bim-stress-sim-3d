import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

typedef _VersionNative = Uint32 Function();
typedef _VersionDart = int Function();

typedef _AllocNative = Pointer<Double> Function(IntPtr len);
typedef _AllocDart = Pointer<Double> Function(int len);

typedef _FreeNative = Void Function(Pointer<Double> ptr, IntPtr len);
typedef _FreeDart = void Function(Pointer<Double> ptr, int len);

typedef _SolveBandedNative = Int32 Function(
  Pointer<Double> aBand,
  Pointer<Double> rhs,
  Pointer<Double> outX,
  Int32 n,
  Int32 bw,
);
typedef _SolveBandedDart = int Function(
  Pointer<Double> aBand,
  Pointer<Double> rhs,
  Pointer<Double> outX,
  int n,
  int bw,
);

typedef _SolveModalNative = Int32 Function(
  Pointer<Double> aBand,
  Pointer<Double> massDiag,
  Pointer<Double> outFreqsHz,
  Pointer<Double> outModes,
  Int32 n,
  Int32 bw,
  Int32 numModes,
  Int32 maxIter,
);
typedef _SolveModalDart = int Function(
  Pointer<Double> aBand,
  Pointer<Double> massDiag,
  Pointer<Double> outFreqsHz,
  Pointer<Double> outModes,
  int n,
  int bw,
  int numModes,
  int maxIter,
);

class NativeModalSolution {
  final List<double> frequenciesHz;
  final List<Float64List> modeShapes;
  const NativeModalSolution({
    required this.frequenciesHz,
    required this.modeShapes,
  });
}

/// Cross-platform Dart FFI bridge to native Rust `fem_core_rs` SIMD Banded Cholesky & Modal solver.
class RustFfiSolver {
  static bool _initialized = false;
  static bool _available = false;
  static bool _hasModal = false;
  static int _abiVersion = 0;

  static late final _AllocDart _alloc;
  static late final _FreeDart _free;
  static late final _SolveBandedDart _solveBanded;
  static _SolveModalDart? _solveModal;

  static void _ensureLoaded() {
    if (_initialized) return;
    _initialized = true;

    final candidates = _libraryCandidatePaths();
    for (final path in candidates) {
      try {
        final lib = DynamicLibrary.open(path);
        final versionFn =
            lib.lookupFunction<_VersionNative, _VersionDart>('fem_core_version');
        _abiVersion = versionFn();
        _alloc =
            lib.lookupFunction<_AllocNative, _AllocDart>('fem_alloc_f64');
        _free = lib.lookupFunction<_FreeNative, _FreeDart>('fem_free_f64');
        _solveBanded =
            lib.lookupFunction<_SolveBandedNative, _SolveBandedDart>(
          'solve_banded_spd_f64',
        );
        if (_abiVersion >= 400) {
          try {
            _solveModal =
                lib.lookupFunction<_SolveModalNative, _SolveModalDart>(
              'solve_modal_banded_f64',
            );
            _hasModal = true;
          } catch (_) {
            _hasModal = false;
          }
        }
        _available = _abiVersion >= 300;
        if (_available) return;
      } catch (_) {
        // Try next candidate path
      }
    }
    _available = false;
  }

  static List<String> _libraryCandidatePaths() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    if (Platform.isWindows) {
      return [
        '$exeDir${sep}fem_core_rs.dll',
        'native${sep}fem_core_rs${sep}target${sep}release${sep}fem_core_rs.dll',
        'fem_core_rs.dll',
      ];
    } else if (Platform.isMacOS) {
      return [
        '$exeDir$sep..${sep}Frameworks${sep}libfem_core_rs.dylib',
        '$exeDir${sep}libfem_core_rs.dylib',
        'native/fem_core_rs/target/release/libfem_core_rs.dylib',
        'libfem_core_rs.dylib',
      ];
    } else if (Platform.isAndroid) {
      return ['libfem_core_rs.so'];
    } else {
      // Linux desktop & test runner
      return [
        '$exeDir${sep}lib${sep}libfem_core_rs.so',
        '$exeDir${sep}libfem_core_rs.so',
        'native/fem_core_rs/target/release/libfem_core_rs.so',
        '/home/antigravity/bim_stress_sim/native/fem_core_rs/target/release/libfem_core_rs.so',
        'libfem_core_rs.so',
      ];
    }
  }

  static bool get isAvailable {
    _ensureLoaded();
    return _available;
  }

  static int get abiVersion {
    _ensureLoaded();
    return _abiVersion;
  }

  static String get engineLabel {
    _ensureLoaded();
    if (!_available) return 'Dart Banded FEM';
    return _abiVersion >= 400
        ? 'Rust FFI Native (v4.0 Modal+Plate)'
        : 'Rust FFI Native (v3.0)';
  }

  /// Solves A * x = rhs in native Rust. Returns null if native library is unavailable.
  static Float64List? solveBandedSpd(
    Float64List aBand,
    Float64List rhs,
    int n,
    int bw,
  ) {
    _ensureLoaded();
    if (!_available) return null;

    final aLen = aBand.length;
    final aPtr = _alloc(aLen);
    final rhsPtr = _alloc(n);
    final outPtr = _alloc(n);

    try {
      aPtr.asTypedList(aLen).setAll(0, aBand);
      rhsPtr.asTypedList(n).setAll(0, rhs);

      final rc = _solveBanded(aPtr, rhsPtr, outPtr, n, bw);
      if (rc != 0) return null;

      return Float64List.fromList(outPtr.asTypedList(n));
    } finally {
      _free(aPtr, aLen);
      _free(rhsPtr, n);
      _free(outPtr, n);
    }
  }

  /// Solves lowest `numModes` natural frequencies (Hz) & mode shapes in native Rust.
  static NativeModalSolution? solveModalBanded(
    Float64List kBand,
    Float64List massDiag,
    int n,
    int bw, {
    int numModes = 3,
    int maxIter = 80,
  }) {
    _ensureLoaded();
    final fn = _solveModal;
    if (!_available || !_hasModal || fn == null || n <= 0) return null;

    final kLen = kBand.length;
    final mModes = numModes.clamp(1, n);
    final kPtr = _alloc(kLen);
    final mPtr = _alloc(n);
    final fPtr = _alloc(mModes);
    final modesPtr = _alloc(mModes * n);

    try {
      kPtr.asTypedList(kLen).setAll(0, kBand);
      mPtr.asTypedList(n).setAll(0, massDiag);

      final converged = fn(kPtr, mPtr, fPtr, modesPtr, n, bw, mModes, maxIter);
      if (converged <= 0) return null;

      final freqs = List<double>.from(fPtr.asTypedList(converged));
      final rawModes = modesPtr.asTypedList(converged * n);
      final shapes = <Float64List>[];
      for (int i = 0; i < converged; i++) {
        shapes.add(Float64List.fromList(rawModes.sublist(i * n, (i + 1) * n)));
      }
      return NativeModalSolution(frequenciesHz: freqs, modeShapes: shapes);
    } finally {
      _free(kPtr, kLen);
      _free(mPtr, n);
      _free(fPtr, mModes);
      _free(modesPtr, mModes * n);
    }
  }
}

