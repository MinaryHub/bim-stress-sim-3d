import '../models/phase4_models.dart';

/// Engineering unit converter for SI (kN, mm, MPa), Metric Engineering (tonf, cm, kgf/cm²),
/// and US Imperial (kip, in, ksi).
class UnitConverter {
  static String formatForce(double kn, UnitSystem u, {int decimals = 1}) {
    switch (u) {
      case UnitSystem.si:
        return '${kn.toStringAsFixed(decimals)} kN';
      case UnitSystem.metricTonf:
        return '${(kn / 9.80665).toStringAsFixed(decimals)} tonf';
      case UnitSystem.usImperial:
        return '${(kn * 0.224809).toStringAsFixed(decimals)} kip';
    }
  }

  static String formatStress(double mpa, UnitSystem u, {int decimals = 1}) {
    switch (u) {
      case UnitSystem.si:
        return '${mpa.toStringAsFixed(decimals)} MPa';
      case UnitSystem.metricTonf:
        return '${(mpa * 10.19716).toStringAsFixed(decimals)} kgf/cm²';
      case UnitSystem.usImperial:
        return '${(mpa * 0.145038).toStringAsFixed(decimals + 1)} ksi';
    }
  }

  static String formatDisplacement(double mm, UnitSystem u, {int decimals = 1}) {
    switch (u) {
      case UnitSystem.si:
        return '${mm.toStringAsFixed(decimals)} mm';
      case UnitSystem.metricTonf:
        return '${(mm / 10.0).toStringAsFixed(decimals + 1)} cm';
      case UnitSystem.usImperial:
        return '${(mm / 25.4).toStringAsFixed(decimals + 1)} in';
    }
  }

  static String formatLength(double meters, UnitSystem u, {int decimals = 2}) {
    switch (u) {
      case UnitSystem.si:
      case UnitSystem.metricTonf:
        return '${meters.toStringAsFixed(decimals)} m';
      case UnitSystem.usImperial:
        return '${(meters * 3.28084).toStringAsFixed(decimals)} ft';
    }
  }

  static String formatPressure(double knPerM2, UnitSystem u, {int decimals = 1}) {
    switch (u) {
      case UnitSystem.si:
        return '${knPerM2.toStringAsFixed(decimals)} kN/m²';
      case UnitSystem.metricTonf:
        return '${(knPerM2 * 101.9716).toStringAsFixed(0)} kgf/m²';
      case UnitSystem.usImperial:
        return '${(knPerM2 * 20.8854).toStringAsFixed(decimals)} psf';
    }
  }

  static String formatWeight(double kg, UnitSystem u) {
    switch (u) {
      case UnitSystem.si:
      case UnitSystem.metricTonf:
        if (kg >= 1000) {
          return '${kg.toStringAsFixed(0)} kg (${(kg / 1000).toStringAsFixed(2)} t)';
        }
        return '${kg.toStringAsFixed(0)} kg';
      case UnitSystem.usImperial:
        return '${(kg * 2.20462).toStringAsFixed(0)} lb';
    }
  }
}
