import 'package:flutter/widgets.dart';

class S {
  const S._(this._uk);

  final bool _uk;

  static S of(BuildContext context) {
    final locale = View.of(context).platformDispatcher.locale;
    return S._(locale.languageCode != 'en');
  }

  String _t(String uk, String en) => _uk ? uk : en;

  String get tagline => _t('Локальна студія промороликів для музикантів', 'Local promo video studio for musicians');
  String get milestone => _t('Збірка 0.1 · M1', 'Build 0.1 · M1');
  String get milestoneBody => _t(
      'Імпорт пісні й обкладинки, вибір фрагмента, заголовок, перегляд і експорт відео 9:16. Керування проєктами, архів і перенесення пакетом .inkbeat. Усе працює локально.',
      'Import a song and cover, pick a fragment, add a title, preview and export a 9:16 video. Project management, archive and transfer as an .inkbeat package. Everything runs locally.');
  String get environment => _t('Середовище', 'Environment');
  String get platform => _t('Платформа', 'Platform');
  String get osVersion => _t('Версія ОС', 'OS version');
  String get dart => 'Dart';
  String get buildMode => _t('Режим збірки', 'Build mode');
  String get screen => _t('Логічний розмір вікна', 'Logical window size');
  String get pixelRatio => _t('Щільність пікселів', 'Pixel ratio');
  String get textScale => _t('Масштаб тексту', 'Text scale');
  String get locale => _t('Мова системи', 'System locale');
  String get cpus => _t('Логічні процесори', 'Logical processors');
  String get licenses => _t('Ліцензії компонентів', 'Open-source licenses');
  String get themeToLight => _t('Увімкнути світлу тему', 'Switch to light theme');
  String get themeToDark => _t('Увімкнути темну тему', 'Switch to dark theme');
  String get privacy => _t('Без акаунта, без мережі, без телеметрії. Ваші файли не залишають пристрій.',
      'No account, no network, no telemetry. Your files never leave the device.');
  String get about => _t('Про застосунок', 'About');

  String get projects => _t('Проєкти', 'Projects');
  String get newProject => _t('Новий проєкт', 'New project');
  String get noProjects => _t('Ще немає проєктів. Створіть перший — знадобиться пісня і, за бажанням, обкладинка.',
      'No projects yet. Create one — you will need a song and, optionally, a cover image.');
  String get untitled => _t('Без назви', 'Untitled');
  String get projectTitle => _t('Назва треку', 'Track title');
  String get create => _t('Створити', 'Create');
  String get cancel => _t('Скасувати', 'Cancel');
  String get close => _t('Закрити', 'Close');
  String get done => _t('Готово', 'Done');
  String get open => _t('Відкрити', 'Open');
  String get brokenProject => _t('Не вдалося прочитати проєкт', 'This project could not be read');
  String get recovered => _t('Відновлено з резервної копії', 'Restored from backup');
  String updated(String when) => _t('Змінено $when', 'Updated $when');
  String get loadFailed => _t('Не вдалося завантажити список проєктів', 'Could not load the project list');

  String get saved => _t('Збережено', 'Saved');
  String get saving => _t('Збереження…', 'Saving…');
  String get saveFailed => _t('Не вдалося зберегти', 'Could not save');
  String get back => _t('Назад', 'Back');

  String get audio => _t('Аудіо', 'Audio');
  String get importAudio => _t('Імпортувати аудіо', 'Import audio');
  String get replaceAudio => _t('Замінити аудіо', 'Replace audio');
  String get audioHint => _t('MP3, WAV, M4A, AAC, FLAC або WMA. Оригінал не змінюється.',
      'MP3, WAV, M4A, AAC, FLAC or WMA. The original file is not changed.');
  String get analyzing => _t('Аналіз аудіо…', 'Analysing audio…');
  String get importing => _t('Імпорт…', 'Importing…');
  String audioTooShort(String d) => _t('Аудіо надто коротке ($d). Потрібно щонайменше 1 секунду.',
      'The audio is too short ($d). At least 1 second is required.');
  String get audioUnreadable => _t('Не вдалося прочитати цей аудіофайл. Можливо, він пошкоджений або формат не підтримується Windows.',
      'This audio file could not be read. It may be damaged or its format is not supported by Windows.');
  String get audioMissing => _t('Аудіофайл проєкту не знайдено. Імпортуйте його ще раз.',
      'The project audio file is missing. Please import it again.');
  String songLength(String d) => _t('Тривалість: $d', 'Length: $d');
  String get fragment => _t('Фрагмент', 'Fragment');
  String seconds(int s) => _t('$s с', '$s s');
  String get fragmentStart => _t('Початок фрагмента', 'Fragment start');
  String range(String a, String b) => _t('Від $a до $b', 'From $a to $b');
  String get play => _t('Слухати фрагмент', 'Play fragment');
  String get pause => _t('Зупинити', 'Stop');
  String get playbackUnavailable => _t('Відтворення недоступне: не знайдено пристрій виводу звуку.',
      'Playback unavailable: no audio output device found.');

  String get cover => _t('Обкладинка', 'Cover');
  String get importCover => _t('Імпортувати зображення', 'Import image');
  String get replaceCover => _t('Замінити зображення', 'Replace image');
  String get coverHint => _t('PNG, JPEG, WebP або BMP. Без обкладинки буде темний фон.',
      'PNG, JPEG, WebP or BMP. Without a cover the background stays dark.');
  String get coverUnreadable => _t('Не вдалося відкрити це зображення.', 'This image could not be opened.');
  String get fitCover => _t('Заповнити кадр', 'Fill frame');
  String get fitContain => _t('Вписати повністю', 'Fit inside');

  String get title => _t('Заголовок', 'Title');
  String get titleHint => _t('Наприклад, назва треку', 'For example, the track title');

  String get export => _t('Експорт', 'Export');
  String get exportVideo => _t('Експортувати відео', 'Export video');
  String get exportNeedsAudio => _t('Щоб експортувати, імпортуйте аудіо.', 'Import audio to export.');
  String get preset1080 => '9:16 · 1080p';
  String get preset720 => '9:16 · 720p';
  String get presetHint => _t('720p швидше і менше за розміром — для слабких комп\'ютерів.',
      '720p is faster and smaller — useful on slower computers.');
  String get exporting => _t('Експорт відео', 'Exporting video');
  String get preparing => _t('Підготовка аудіо…', 'Preparing audio…');
  String framesProgress(int a, int b) => _t('Кадр $a з $b', 'Frame $a of $b');
  String get finalizing => _t('Завершення файлу…', 'Finishing the file…');
  String get exportDone => _t('Відео готове', 'Video is ready');
  String exportStats(String seconds, bool hw) => _t(
      'Час експорту: $seconds с · ${hw ? 'апаратне кодування' : 'програмне кодування'}',
      'Export time: $seconds s · ${hw ? 'hardware encoding' : 'software encoding'}');
  String get exportClipped => _t('Увага: частина звуку перевищувала максимальний рівень і була обмежена.',
      'Note: some audio exceeded full scale and was limited.');
  String get exportAudioShort => _t('Увага: пісня закінчилася раніше за фрагмент, решту заповнено тишею.',
      'Note: the song ended before the fragment; the rest is silent.');
  String get showInFolder => _t('Показати у папці', 'Show in folder');
  String get exportFailed => _t('Експорт не вдався', 'Export failed');
  String get retrySoftware => _t('Повторити без апаратного прискорення', 'Retry without hardware acceleration');
  String get exportCancelled => _t('Експорт скасовано. Незавершений файл видалено.', 'Export cancelled. The partial file was removed.');

  String notEnoughSpace(String needed, String free) => _t(
      'Недостатньо місця на диску. Для відео потрібно приблизно $needed, вільно $free. Звільніть місце або виберіть інший диск.',
      'Not enough disk space. The video needs about $needed, only $free is free. Free up space or choose another drive.');

  String get opening => _t('Відкриття…', 'Opening…');
  String get save => _t('Зберегти', 'Save');
  String get rename => _t('Перейменувати', 'Rename');
  String get duplicate => _t('Дублювати', 'Duplicate');
  String get duplicating => _t('Створення копії…', 'Duplicating…');
  String copyOf(String title) => _t('$title (копія)', '$title (copy)');
  String get duplicated => _t('Копію створено', 'Copy created');
  String get duplicateFailed => _t('Не вдалося створити копію', 'Could not duplicate the project');
  String get archive => _t('В архів', 'Move to archive');
  String get restore => _t('Відновити з архіву', 'Restore from archive');
  String get archivedDone => _t('Проєкт переміщено в архів', 'Project moved to archive');
  String get restoredDone => _t('Проєкт відновлено', 'Project restored');
  String get deleteForever => _t('Видалити назавжди', 'Delete permanently');
  String get deleteForeverTitle => _t('Видалити проєкт назавжди?', 'Delete the project permanently?');
  String deleteForeverBody(String name) => _t(
      '«$name» і всі його файли буде видалено з цього пристрою. Цю дію не можна скасувати. Оригінальні пісні та зображення на диску не зміняться.',
      '"$name" and all of its files will be removed from this device. This cannot be undone. Your original songs and images on disk are not affected.');
  String get deleting => _t('Видалення…', 'Deleting…');
  String get deletedDone => _t('Проєкт видалено', 'Project deleted');
  String get deleteFailed => _t('Не вдалося видалити проєкт', 'Could not delete the project');
  String get showProjectFolder => _t('Показати файли проєкту', 'Show project files');
  String get projectActions => _t('Дії з проєктом', 'Project actions');

  String get searchProjects => _t('Пошук за назвою або виконавцем', 'Search by title or artist');
  String get clearSearch => _t('Очистити пошук', 'Clear search');
  String activeProjects(int n) => _t('Активні · $n', 'Active · $n');
  String archiveView(int n) => _t('Архів · $n', 'Archive · $n');
  String get nothingFound => _t('Нічого не знайдено.', 'Nothing found.');
  String get archiveEmpty => _t('Архів порожній.', 'The archive is empty.');
  String get allArchived => _t('Усі проєкти в архіві. Створіть новий або відновіть потрібний.',
      'All projects are archived. Create a new one or restore one from the archive.');

  String get packageType => _t('Пакет InkBeat', 'InkBeat package');
  String get exportPackage => _t('Зберегти як пакет .inkbeat', 'Save as .inkbeat package');
  String get importPackage => _t('Імпортувати пакет', 'Import package');
  String get packing => _t('Пакування проєкту…', 'Packing the project…');
  String get unpacking => _t('Перевірка та імпорт пакета…', 'Checking and importing the package…');
  String packageSaved(String path) => _t('Пакет збережено: $path', 'Package saved: $path');
  String get packageExportFailed => _t('Не вдалося зберегти пакет', 'Could not save the package');
  String packageImported(String title) => _t('Імпортовано: $title', 'Imported: $title');
  String get packageImportFailed => _t('Пакет не імпортовано', 'Package not imported');
  String get packageImportFailedBody => _t(
      'Файл пошкоджений, змінений або не є пакетом InkBeat. Наявні проєкти не змінено.',
      'The file is damaged, modified or is not an InkBeat package. Your existing projects were not changed.');
}
