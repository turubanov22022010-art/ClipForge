import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AppLocale {
  AppLocale._();

  static const _storage = FlutterSecureStorage();
  static const _languageKey = 'clipforge_language';
  static final ValueNotifier<bool> isRussian = ValueNotifier<bool>(true);

  static String text(String russian, String english) =>
      isRussian.value ? russian : english;

  static Future<void> load() async {
    final saved = await _storage.read(key: _languageKey);
    isRussian.value = saved != 'en';
  }

  static Future<void> toggle() async {
    final next = !isRussian.value;
    isRussian.value = next;
    await _storage.write(key: _languageKey, value: next ? 'ru' : 'en');
  }
}
