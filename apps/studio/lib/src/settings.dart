import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart' show BrandKit;

class AppSettings {
  const AppSettings({this.themeMode = ThemeMode.system, this.checkUpdates = true, this.skippedVersion, this.brandKit = const BrandKit()});

  final ThemeMode themeMode;
  final bool checkUpdates;
  final String? skippedVersion;
  final BrandKit brandKit;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? checkUpdates,
    String? skippedVersion,
    bool clearSkipped = false,
    BrandKit? brandKit,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        checkUpdates: checkUpdates ?? this.checkUpdates,
        skippedVersion: clearSkipped ? null : (skippedVersion ?? this.skippedVersion),
        brandKit: brandKit ?? this.brandKit,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'version': 1,
        'themeMode': themeMode.name,
        'checkUpdates': checkUpdates,
        if (skippedVersion != null) 'skippedVersion': skippedVersion,
        'brandKit': brandKit.toJson(),
      };

  static AppSettings fromJson(Object? json) {
    if (json is! Map<String, Object?>) return const AppSettings();
    final mode = ThemeMode.values.where((m) => m.name == json['themeMode']).firstOrNull ?? ThemeMode.system;
    final check = json['checkUpdates'];
    final skipped = json['skippedVersion'];
    return AppSettings(
      themeMode: mode,
      checkUpdates: check is bool ? check : true,
      skippedVersion: skipped is String && skipped.isNotEmpty ? skipped : null,
      brandKit: BrandKit.fromJson(json['brandKit']),
    );
  }
}

class SettingsStore {
  SettingsStore(this.file);

  final File file;

  Future<AppSettings> load() async {
    try {
      if (!await file.exists()) return const AppSettings();
      return AppSettings.fromJson(jsonDecode(await file.readAsString()));
    } on FormatException {
      return const AppSettings();
    } on FileSystemException {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings settings) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(settings.toJson()), flush: true);
    if (await file.exists()) await file.delete();
    await tmp.rename(file.path);
  }
}
