import 'package:flutter/material.dart';

import 'platform/platform_files.dart';
import 'strings.dart';
import 'theme.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    Widget section(String title, List<(String, String)> rows) => Card(
          child: Padding(
            padding: const EdgeInsets.all(Space.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(title, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: Space.m),
                for (final (a, b) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.s),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(width: 150, child: Text(a, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
                        Expanded(child: Text(b, style: t.bodyMedium?.copyWith(color: c.muted))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.help)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ListView(
              key: const Key('helpScroll'),
              padding: const EdgeInsets.all(Space.l),
              children: <Widget>[
                section(s.helpWorkflow, <(String, String)>[
                  ('1', s.helpStep1),
                  ('2', s.helpStep2),
                  ('3', s.helpStep3),
                  ('4', s.helpStep4),
                  ('5', s.helpStep5),
                ]),
                if (!isMobilePlatform) ...<Widget>[
                const SizedBox(height: Space.l),
                section(s.helpShortcuts, <(String, String)>[
                  (s.keySpace, s.helpPlay),
                  ('Ctrl+Z', s.helpUndo),
                  ('Ctrl+Y / Ctrl+Shift+Z', s.helpRedo),
                  ('Ctrl+D', s.helpDuplicate),
                  ('Delete', s.helpDelete),
                  ('S', s.helpSplit),
                  ('← / →', s.helpFrame),
                  ('Shift + ← / →', s.helpSecond),
                  ('Enter', s.helpLyricsSync),
                  ('Esc', s.helpDeselect),
                ]),
                ],
                const SizedBox(height: Space.l),
                section(s.helpTips, <(String, String)>[
                  (s.timeline, isMobilePlatform ? s.helpTipTimelineTouch : s.helpTipTimeline),
                  (s.motion, s.helpTipKeys),
                  (s.addLyrics, s.helpTipLyrics),
                  (s.campaign, s.helpTipCampaign),
                  (s.helpPrivacyTitle, s.privacy),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
