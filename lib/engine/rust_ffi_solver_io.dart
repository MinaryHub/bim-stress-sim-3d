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

/// Cross-platform Dart FFI bridge to native Rust `fem_core_rs` SIMD Banded Cholesky solver.
class RustFfiSolver {
  static bool _initialized = false;
  static bool _available = false;
  static int _abiVersion = 0;

  static late final _AllocDart _alloc;
  static late final _FreeDart _free;
  static late final _SolveBandedDart _solveBanded;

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
    return _available ? 'Rust FFI Native (v3.0)' : 'Dart Banded FEM';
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
}
