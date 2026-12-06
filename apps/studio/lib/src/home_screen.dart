import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'logo.dart';
import 'strings.dart';
import 'theme.dart';

const String kAppVersion = '0.0.1 (M0)';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onToggleTheme});

  final void Function(Brightness current) onToggleTheme;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: Space.l,
        title: Row(
          children: <Widget>[
            InkBeatLogo(size: 32, fill: isDark ? const Color(0xFF08090B) : c.text, stroke: c.muted),
            const SizedBox(width: Space.m),
            const Flexible(
              child: Text('INKBEAT', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 4)),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('themeToggle'),
            tooltip: isDark ? s.themeToLight : s.themeToDark,
            icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () => onToggleTheme(brightness),
          ),
          const SizedBox(width: Space.s),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final intro = _IntroCard(colors: c);
            final env = _EnvironmentCard(colors: c);
            return SingleChildScrollView(
              padding: const EdgeInsets.all(Space.l),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(child: intro),
                            const SizedBox(width: Space.l),
                            Expanded(child: env),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[intro, const SizedBox(height: Space.l), env],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _IntroCard extends StatelessWidget {
  const _IntroCard({required this.colors});

  final InkBeatColors colors;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            InkBeatLogo(size: 88, fill: isDark ? const Color(0xFF08090B) : colors.text, stroke: colors.muted),
            const SizedBox(height: Space.l),
            Text('InkBeat Promo Studio', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: Space.xs),
            Text(s.tagline, style: t.bodyLarge?.copyWith(color: colors.muted)),
            const SizedBox(height: Space.xl),
            Container(
              padding: const EdgeInsets.all(Space.l),
              decoration: BoxDecoration(
                color: colors.raised,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(s.milestone, style: t.titleMedium?.copyWith(color: colors.accent)),
                  const SizedBox(height: Space.s),
                  Text(s.milestoneBody, style: t.bodyMedium),
                ],
              ),
            ),
            const SizedBox(height: Space.l),
            Text(s.privacy, style: t.bodyMedium?.copyWith(color: colors.muted)),
            const SizedBox(height: Space.xl),
            Wrap(
              spacing: Space.m,
              runSpacing: Space.m,
              children: <Widget>[
                OutlinedButton.icon(
                  key: const Key('licensesButton'),
                  icon: const Icon(Icons.gavel_outlined),
                  label: Text(s.licenses),
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: 'InkBeat Promo Studio',
                    applicationVersion: kAppVersion,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EnvironmentCard extends StatelessWidget {
  const _EnvironmentCard({required this.colors});

  final InkBeatColors colors;

  String _buildMode() {
    if (kReleaseMode) return 'release';
    if (kProfileMode) return 'profile';
    return 'debug';
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final t = Theme.of(context).textTheme;
    final mq = MediaQuery.of(context);
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final rows = <MapEntry<String, String>>[
      MapEntry(s.platform, '${Platform.operatingSystem} · ${defaultTargetPlatform.name}'),
      MapEntry(s.osVersion, Platform.operatingSystemVersion),
      MapEntry(s.dart, Platform.version.split(' ').first),
      MapEntry(s.buildMode, _buildMode()),
      MapEntry(s.cpus, '${Platform.numberOfProcessors}'),
      MapEntry(s.screen, '${mq.size.width.round()} × ${mq.size.height.round()}'),
      MapEntry(s.pixelRatio, mq.devicePixelRatio.toStringAsFixed(2)),
      MapEntry(s.textScale, '${(mq.textScaler.scale(100)).round()}%'),
      MapEntry(s.locale, locale.toLanguageTag()),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(s.environment, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: Space.l),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s),
                child: MergeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(r.key, style: t.labelLarge?.copyWith(color: colors.muted)),
                      const SizedBox(height: 2),
                      SelectableText(r.value, style: t.bodyLarge),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
