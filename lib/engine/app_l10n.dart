import 'package:flutter/foundation.dart';

/// Supported UI & engineering report languages.
/// Default language is English ([AppLang.en]), with instant runtime switching to Korean ([AppLang.ko]).
enum AppLang {
  en('EN', 'English'),
  ko('KO', '한국어');

  final String shortCode;
  final String nativeName;
  const AppLang(this.shortCode, this.nativeName);

  static AppLang fromCode(String? code) {
    if (code == 'ko' || code == 'KO') return AppLang.ko;
    return AppLang.en;
  }
}

/// Global reactive localization controller (English default).
class AppL10n {
  AppL10n._();

  static final ValueNotifier<AppLang> notifier =
      ValueNotifier<AppLang>(AppLang.en);

  static AppLang get lang => notifier.value;
  static bool get isEn => notifier.value == AppLang.en;
  static bool get isKo => notifier.value == AppLang.ko;

  static void setLang(AppLang next) {
    if (notifier.value != next) {
      notifier.value = next;
    }
  }

  static void toggle() {
    setLang(isEn ? AppLang.ko : AppLang.en);
  }
}

/// Concise bilingual translation helper: returns [en] when English is active (default),
/// and [ko] when Korean is active.
String tr(String en, String ko) => AppL10n.isKo ? ko : en;
