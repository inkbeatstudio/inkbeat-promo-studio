import 'package:flutter/widgets.dart';

class S {
  const S._(this._uk);

  final bool _uk;

  static S of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context) ??
        WidgetsBinding.instance.platformDispatcher.locale;
    return S._(locale.languageCode != 'en');
  }

  String get tagline => _uk
      ? 'Локальна студія промороликів для музикантів'
      : 'Local promo video studio for musicians';
  String get milestone => _uk ? 'Етап M0 · перевірка середовища' : 'Milestone M0 · environment check';
  String get milestoneBody => _uk
      ? 'Ця збірка перевіряє, що застосунок компілюється і запускається на цьому пристрої. '
          'Функції редактора з\'являться в M1 після проходження тестів експорту.'
      : 'This build verifies that the app compiles and runs on this device. '
          'Editor features arrive in M1 after export tests pass.';
  String get environment => _uk ? 'Середовище' : 'Environment';
  String get platform => _uk ? 'Платформа' : 'Platform';
  String get osVersion => _uk ? 'Версія ОС' : 'OS version';
  String get dart => 'Dart';
  String get buildMode => _uk ? 'Режим збірки' : 'Build mode';
  String get screen => _uk ? 'Логічний розмір вікна' : 'Logical window size';
  String get pixelRatio => _uk ? 'Щільність пікселів' : 'Pixel ratio';
  String get textScale => _uk ? 'Масштаб тексту' : 'Text scale';
  String get locale => _uk ? 'Мова системи' : 'System locale';
  String get cpus => _uk ? 'Логічні процесори' : 'Logical processors';
  String get licenses => _uk ? 'Ліцензії компонентів' : 'Open-source licenses';
  String get themeToLight => _uk ? 'Увімкнути світлу тему' : 'Switch to light theme';
  String get themeToDark => _uk ? 'Увімкнути темну тему' : 'Switch to dark theme';
  String get privacy => _uk
      ? 'Без акаунта, без мережі, без телеметрії. Ваші файли не залишають пристрій.'
      : 'No account, no network, no telemetry. Your files never leave the device.';
}
