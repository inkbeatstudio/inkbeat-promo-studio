const List<String> marketingLanguages = <String>['uk', 'en'];

class ReleaseInfoInput {
  const ReleaseInfoInput({
    required this.title,
    required this.artist,
    this.link = '',
    this.releaseDate,
    this.genre = '',
    this.mood = '',
  });

  final String title;
  final String artist;
  final String link;
  final DateTime? releaseDate;
  final String genre;
  final String mood;
}

class DescriptionDraft {
  const DescriptionDraft(this.id, this.language, this.text);

  final String id;
  final String language;
  final String text;
}

String _tagWord(String s) {
  final words = s
      .replaceAll(RegExp(r"[^\p{L}\p{N}\s]", unicode: true), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .join();
  return words.length > 40 ? words.substring(0, 40) : words;
}

List<String> buildHashtags(ReleaseInfoInput i, String language) {
  final tags = <String>[];
  void add(String raw) {
    final t = _tagWord(raw);
    if (t.isEmpty) return;
    final tag = '#$t';
    if (!tags.any((x) => x.toLowerCase() == tag.toLowerCase())) tags.add(tag);
  }

  add(i.artist);
  add(i.title);
  if (i.genre.isNotEmpty) add(i.genre);
  if (i.mood.isNotEmpty) add(i.mood);
  if (language == 'uk') {
    for (final t in const <String>['новамузика', 'українськамузика', 'музика', 'реліз']) {
      add(t);
    }
  } else {
    for (final t in const <String>['newmusic', 'newrelease', 'music', 'nowplaying']) {
      add(t);
    }
  }
  return tags.take(10).toList();
}

String formatDateUk(DateTime d) {
  const months = <String>['січня', 'лютого', 'березня', 'квітня', 'травня', 'червня', 'липня', 'серпня', 'вересня', 'жовтня', 'листопада', 'грудня'];
  return '${d.day} ${months[d.month - 1]}';
}

String formatDateEn(DateTime d) {
  const months = <String>['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
  return '${months[d.month - 1]} ${d.day}';
}

const Map<String, Map<String, String>> descriptionTemplates = <String, Map<String, String>>{
  'teaser': <String, String>{
    'uk': '{artist} — «{title}». Скоро.{date_uk_line}\n\nЗбережи, щоб не пропустити 🔔\n\n{hashtags}',
    'en': '{artist} — "{title}". Coming soon.{date_en_line}\n\nSave this so you don\'t miss it 🔔\n\n{hashtags}',
  },
  'release': <String, String>{
    'uk': 'Вже можна слухати! {artist} — «{title}» 🎧\n{link_line}\nНапиши в коментарях, який момент зачепив найбільше.\n\n{hashtags}',
    'en': 'Out now! {artist} — "{title}" 🎧\n{link_line}\nTell me in the comments which moment hit you the most.\n\n{hashtags}',
  },
  'reminder': <String, String>{
    'uk': '«{title}» уже на всіх платформах. Додай у свій плейлист 💾\n{link_line}\n{hashtags}',
    'en': '"{title}" is on all platforms. Add it to your playlist 💾\n{link_line}\n{hashtags}',
  },
  'story': <String, String>{
    'uk': 'Як народилася «{title}»: короткий фрагмент і трохи історії. Повна версія — за посиланням у профілі.\n\n{hashtags}',
    'en': 'How "{title}" was born: a short clip and a bit of the story. Full version via the link in bio.\n\n{hashtags}',
  },
  'short': <String, String>{
    'uk': '{artist} — «{title}» {hashtags_short}',
    'en': '{artist} — "{title}" {hashtags_short}',
  },
};

String fillDescription(String template, ReleaseInfoInput i, String language) {
  final tags = buildHashtags(i, language);
  final d = i.releaseDate;
  final values = <String, String>{
    'title': i.title.trim(),
    'artist': i.artist.trim().isEmpty ? (language == 'uk' ? 'Новий трек' : 'New track') : i.artist.trim(),
    'link': i.link.trim(),
    'link_line': i.link.trim().isEmpty ? '' : '${i.link.trim()}\n',
    'date_uk_line': d == null ? '' : ' Прем\'єра ${formatDateUk(d)}.',
    'date_en_line': d == null ? '' : ' Premieres ${formatDateEn(d)}.',
    'hashtags': tags.join(' '),
    'hashtags_short': tags.take(3).join(' '),
  };
  var out = template;
  values.forEach((k, v) => out = out.replaceAll('{$k}', v));
  return out.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

List<DescriptionDraft> generateDescriptions(ReleaseInfoInput i) => <DescriptionDraft>[
      for (final e in descriptionTemplates.entries)
        for (final lang in marketingLanguages) DescriptionDraft(e.key, lang, fillDescription(e.value[lang]!, i, lang)),
    ];

enum PostKind { teaser, release, reminder, story }

class PlannedPost {
  const PlannedPost({required this.at, required this.kind, required this.videoIndex, required this.title, required this.description});

  final DateTime at;
  final PostKind kind;
  final int videoIndex;
  final String title;
  final String description;
}

List<PlannedPost> buildPostPlan(
  ReleaseInfoInput info, {
  required DateTime release,
  required int videos,
  int teasersBefore = 3,
  int everyDays = 2,
  int hour = 18,
  int minute = 0,
  String language = 'uk',
}) {
  final out = <PlannedPost>[];
  final n = videos.clamp(1, 60);
  final teasers = teasersBefore.clamp(0, n - 1);
  final step = everyDays.clamp(1, 14);
  DateTime at(DateTime day) => DateTime(day.year, day.month, day.day, hour.clamp(0, 23), minute.clamp(0, 59));
  final releaseDay = DateTime(release.year, release.month, release.day);
  String desc(String key) => fillDescription(descriptionTemplates[key]![language]!, info, language);
  for (var k = teasers; k >= 1; k--) {
    out.add(PlannedPost(
      at: at(releaseDay.subtract(Duration(days: k * step))),
      kind: PostKind.teaser,
      videoIndex: teasers - k,
      title: '${info.title} — teaser ${teasers - k + 1}',
      description: desc('teaser'),
    ));
  }
  out.add(PlannedPost(at: at(releaseDay), kind: PostKind.release, videoIndex: teasers, title: '${info.title} — release', description: desc('release')));
  for (var v = teasers + 1; v < n; v++) {
    final kind = (v - teasers) % 3 == 0 ? PostKind.story : PostKind.reminder;
    out.add(PlannedPost(
      at: at(releaseDay.add(Duration(days: (v - teasers) * step))),
      kind: kind,
      videoIndex: v,
      title: '${info.title} — ${kind.name} ${v - teasers}',
      description: desc(kind == PostKind.story ? 'story' : 'reminder'),
    ));
  }
  return out;
}

String _csvCell(String s) {
  if (s.contains(RegExp(r'[",\n\r;]'))) return '"${s.replaceAll('"', '""')}"';
  return s;
}

String _two(int v) => v.toString().padLeft(2, '0');

String postPlanToCsv(List<PlannedPost> plan, {List<String> videoFiles = const <String>[]}) {
  final b = StringBuffer('\uFEFF');
  b.write('date,time,kind,video,title,description\r\n');
  for (final p in plan) {
    final video = p.videoIndex < videoFiles.length ? videoFiles[p.videoIndex] : '${p.videoIndex + 1}';
    b
      ..write('${p.at.year}-${_two(p.at.month)}-${_two(p.at.day)},')
      ..write('${_two(p.at.hour)}:${_two(p.at.minute)},')
      ..write('${p.kind.name},')
      ..write('${_csvCell(video)},')
      ..write('${_csvCell(p.title)},')
      ..write('${_csvCell(p.description)}\r\n');
  }
  return b.toString();
}

String _icsEscape(String s) =>
    s.replaceAll('\\', '\\\\').replaceAll(';', '\\;').replaceAll(',', '\\,').replaceAll('\r\n', '\\n').replaceAll('\n', '\\n');

String _icsFold(String line) {
  final units = line.runes.toList();
  final out = StringBuffer();
  var lineBytes = 0;
  for (final r in units) {
    final ch = String.fromCharCode(r);
    final bytes = r < 0x80 ? 1 : (r < 0x800 ? 2 : (r < 0x10000 ? 3 : 4));
    if (lineBytes + bytes > 74) {
      out.write('\r\n ');
      lineBytes = 1;
    }
    out.write(ch);
    lineBytes += bytes;
  }
  return out.toString();
}

String _icsLocal(DateTime d) => '${d.year}${_two(d.month)}${_two(d.day)}T${_two(d.hour)}${_two(d.minute)}00';

String _icsUtc(DateTime d) {
  final u = d.toUtc();
  return '${u.year}${_two(u.month)}${_two(u.day)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
}

String postPlanToIcs(List<PlannedPost> plan, {required String uidSeed, DateTime? now, int durationMinutes = 15}) {
  final stamp = _icsUtc(now ?? DateTime.now());
  final lines = <String>['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//InkBeat//Promo Studio//UK', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH'];
  for (var i = 0; i < plan.length; i++) {
    final p = plan[i];
    final end = p.at.add(Duration(minutes: durationMinutes));
    lines
      ..add('BEGIN:VEVENT')
      ..add('UID:$uidSeed-$i@inkbeat.local')
      ..add('DTSTAMP:$stamp')
      ..add('DTSTART:${_icsLocal(p.at)}')
      ..add('DTEND:${_icsLocal(end)}')
      ..add('SUMMARY:${_icsEscape(p.title)}')
      ..add('DESCRIPTION:${_icsEscape(p.description)}')
      ..add('BEGIN:VALARM')
      ..add('TRIGGER:-PT30M')
      ..add('ACTION:DISPLAY')
      ..add('DESCRIPTION:${_icsEscape(p.title)}')
      ..add('END:VALARM')
      ..add('END:VEVENT');
  }
  lines.add('END:VCALENDAR');
  return '${lines.map(_icsFold).join('\r\n')}\r\n';
}
