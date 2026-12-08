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
  String get milestone => _t('Що вміє програма', 'What it does');
  String get milestoneBody => _t(
      'Ролики 9:16 з вашої пісні: 16 шаблонів, таймлайн із шарами й анімацією, аналіз темпу і найкращих фрагментів, текст пісні й караоке, візуалізатори, ефекти, вісім ритм-ігор, серії роликів, описи для публікацій і календар. Усе працює локально, без інтернету й акаунта.',
      '9:16 videos from your song: 16 templates, a layered timeline with animation, tempo and best-fragment analysis, lyrics and karaoke, visualizers, effects, eight rhythm games, video series, post texts and a posting calendar. Everything runs locally, with no internet or account.');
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
  String get privacy => _t(
      'Без акаунта і без телеметрії. Ваші файли не залишають пристрій. Мережа потрібна лише для перевірки оновлень на GitHub — її можна вимкнути в налаштуваннях.',
      'No account and no telemetry. Your files never leave the device. The network is used only to check GitHub for updates, which you can turn off in settings.');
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

  String get settings => _t('Налаштування', 'Settings');
  String get appearance => _t('Вигляд', 'Appearance');
  String get theme => _t('Тема', 'Theme');
  String get themeSystem => _t('Як у системі', 'System');
  String get themeLight => _t('Світла', 'Light');
  String get themeDark => _t('Темна', 'Dark');
  String get updates => _t('Оновлення', 'Updates');
  String get checkUpdatesOnStart => _t('Перевіряти оновлення під час запуску', 'Check for updates at startup');
  String get checkUpdatesHint => _t('Застосунок лише запитує номер останньої версії на GitHub. Жодні ваші дані не надсилаються.',
      'The app only asks GitHub for the latest version number. None of your data is sent.');
  String get checkNow => _t('Перевірити зараз', 'Check now');
  String currentVersion(String v) => _t('Встановлена версія: $v', 'Installed version: $v');
  String get checkingUpdates => _t('Перевірка…', 'Checking…');
  String upToDate(String v) => _t('У вас остання версія ($v).', 'You have the latest version ($v).');
  String updateCheckFailed(String e) => _t('Не вдалося перевірити оновлення: $e', 'Could not check for updates: $e');
  String get storage => _t('Дані', 'Data');
  String get portableMode => _t('Портативна версія: проєкти й налаштування зберігаються в папці userdata поруч із програмою.',
      'Portable version: projects and settings are kept in the userdata folder next to the program.');
  String get installedMode => _t('Встановлена версія: проєкти зберігаються у вашому профілі Windows і не видаляються під час оновлення чи видалення програми.',
      'Installed version: projects are kept in your Windows profile and are not removed when the program is updated or uninstalled.');
  String get projectsFolder => _t('Папка проєктів', 'Projects folder');
  String get openFolder => _t('Відкрити папку', 'Open folder');

  String updateAvailable(String v) => _t('Доступна нова версія $v', 'Version $v is available');
  String get updateBannerBody => _t('Рекомендуємо оновитися: нова версія містить виправлення та покращення. Ваші проєкти збережуться.',
      'We recommend updating: the new version brings fixes and improvements. Your projects are kept.');
  String get updateNow => _t('Оновити', 'Update');
  String get later => _t('Пізніше', 'Later');
  String get skipVersion => _t('Пропустити цю версію', 'Skip this version');
  String updateFromTo(String a, String b) => _t('Поточна версія $a → нова $b', 'Current version $a → new $b');
  String get whatsNew => _t('Що нового', "What's new");
  String get updateInstallHint => _t('Інсталятор завантажиться з GitHub, його контрольну суму буде перевірено. Під час встановлення програма закриється і запуститься знову.',
      'The installer is downloaded from GitHub and its checksum is verified. The program closes during installation and starts again.');
  String get updatePortableHint => _t('Це портативна версія: завантажте новий архів зі сторінки випуску і розпакуйте його поверх старого. Папку userdata не видаляйте.',
      'This is the portable version: download the new archive from the release page and extract it over the old one. Keep the userdata folder.');
  String get updateManualHint => _t('Для цього випуску немає автоматичного інсталятора — відкрийте сторінку завантаження.',
      'This release has no automatic installer; open the download page.');
  String downloadingUpdate(String a, String b) => _t('Завантажено $a з $b МБ', 'Downloaded $a of $b MB');
  String get updateReady => _t('Оновлення завантажено і перевірено.', 'The update is downloaded and verified.');
  String get updateReadyHint => _t('Збережіть роботу: програма закриється для встановлення і відкриється знову.',
      'Save your work: the program closes for installation and opens again.');
  String get updateFailed => _t('Не вдалося завантажити оновлення', 'Could not download the update');
  String get downloadAndInstall => _t('Завантажити й встановити', 'Download and install');
  String get openDownloadPage => _t('Відкрити сторінку завантаження', 'Open download page');
  String get installAndRestart => _t('Встановити і перезапустити', 'Install and restart');
  String get tryAgain => _t('Спробувати ще', 'Try again');

  String get templates => _t('Шаблон', 'Template');
  String get templatesHint => _t('Натисніть, щоб застосувати. Зміну можна скасувати (Ctrl+Z).',
      'Tap to apply. You can undo it with Ctrl+Z.');
  String get templateNeedsCover => _t('Найкраще виглядає з обкладинкою', 'Looks best with a cover image');
  String get teaserLabel => _t('Новий трек', 'New single');
  String templateName(String id) => switch (id) {
        'minimal' => _t('Мінімал', 'Minimal'),
        'coverZoom' => _t('Наближення', 'Cover zoom'),
        'cinematic' => _t('Кіно', 'Cinematic'),
        'poster' => _t('Постер', 'Poster'),
        'split' => _t('Навпіл', 'Split'),
        'retro' => _t('Ретро', 'Retro'),
        'teaser' => _t('Тизер', 'Teaser'),
        'polaroid' => _t('Полароїд', 'Polaroid'),
        'boldType' => _t('Великий шрифт', 'Bold type'),
        'bottomBar' => _t('Нижня плашка', 'Bottom bar'),
        'vinyl' => _t('Вініл', 'Vinyl'),
        'player' => _t('Плеєр', 'Player'),
        'waveform' => _t('Хвиля', 'Waveform'),
        'spectrum' => _t('Спектр', 'Spectrum'),
        'karaoke' => _t('Караоке', 'Karaoke'),
        'dreamy' => _t('Мрія', 'Dreamy'),
        _ => id,
      };

  String get artist => _t('Виконавець', 'Artist');
  String get artistHint => _t('Ім\'я або назва гурту', 'Name or band');
  String get layers => _t('Шари', 'Layers');
  String get timeline => _t('Таймлайн', 'Timeline');
  String get addText => _t('Текст', 'Text');
  String get addShape => _t('Фігура', 'Shape');
  String get addImage => _t('Зображення', 'Image');
  String get newTextDefault => _t('Новий текст', 'New text');
  String get layerLimit => _t('Досягнуто ліміту шарів у проєкті.', 'The project has reached the layer limit.');
  String get undo => _t('Скасувати (Ctrl+Z)', 'Undo (Ctrl+Z)');
  String get redo => _t('Повторити (Ctrl+Y)', 'Redo (Ctrl+Y)');
  String get zoom => _t('Масштаб таймлайну', 'Timeline zoom');
  String get zoomFit => _t('Вмістити', 'Fit');
  String get timelineHint => _t(
      'Перетягуйте кліпи і їхні краї. Клік по шкалі переміщує курсор. Пробіл — відтворення, Delete — видалити шар, Ctrl+D — дублювати, S — розрізати.',
      'Drag clips and their edges. Click the ruler to move the playhead. Space plays, Delete removes a layer, Ctrl+D duplicates, S splits.');

  String get selectLayerHint => _t('Виберіть шар на таймлайні або в прев\'ю, щоб змінити його.',
      'Select a layer on the timeline or in the preview to edit it.');
  String layerTiming(String a, String b) => _t('На екрані з $a до $b', 'On screen from $a to $b');
  String get duplicateLayer => _t('Дублювати шар (Ctrl+D)', 'Duplicate layer (Ctrl+D)');
  String get splitAtPlayhead => _t('Розрізати за курсором (S)', 'Split at playhead (S)');
  String get bringForward => _t('Вище', 'Bring forward');
  String get sendBackward => _t('Нижче', 'Send backward');
  String get deleteLayer => _t('Видалити шар (Delete)', 'Delete layer (Delete)');
  String get motion => _t('Положення і рух', 'Position and motion');
  String get motionHint => _t(
      'Ромб додає ключовий кадр у позиції курсора. Коли є ключові кадри, повзунок змінює значення саме в цій точці.',
      'The diamond adds a keyframe at the playhead. Once keyframes exist, the slider changes the value at that point.');
  String get layerTextLabel => _t('Текст шару', 'Layer text');
  String get font => _t('Шрифт', 'Font');
  String weightLabel(int w) => switch (w) {
        400 => _t('Звичайний', 'Regular'),
        700 => _t('Жирний', 'Bold'),
        900 => _t('Чорний', 'Black'),
        _ => '$w',
      };
  String get italic => _t('Курсив', 'Italic');
  String get uppercase => _t('ВЕЛИКІ', 'CAPS');
  String get stroke => _t('Обведення', 'Outline');
  String get shadow => _t('Тінь', 'Shadow');
  String get textBox => _t('Підкладка', 'Background');
  String get textSize => _t('Розмір', 'Size');
  String get letterSpacing => _t('Інтервал', 'Spacing');
  String get lineHeight => _t('Міжрядковий', 'Line height');
  String get textWidth => _t('Ширина', 'Width');
  String get textColor => _t('Колір тексту', 'Text color');
  String get strokeColor => _t('Колір обведення', 'Outline color');
  String get strokeWidth => _t('Товщина', 'Thickness');
  String get boxColor => _t('Колір підкладки', 'Background color');
  String get rectangle => _t('Прямокутник', 'Rectangle');
  String get ellipse => _t('Еліпс', 'Ellipse');
  String get shapeWidth => _t('Ширина', 'Width');
  String get shapeHeight => _t('Висота', 'Height');
  String get cornerRadius => _t('Заокруглення', 'Corners');
  String get fillColor => _t('Колір', 'Color');
  String get gradient => _t('Градієнт згори донизу', 'Top-to-bottom gradient');
  String get gradientEnd => _t('Колір унизу', 'Bottom color');
  String get posX => _t('По горизонталі', 'Horizontal');
  String get posY => _t('По вертикалі', 'Vertical');
  String get scale => _t('Масштаб', 'Scale');
  String get rotation => _t('Поворот', 'Rotation');
  String get opacity => _t('Прозорість', 'Opacity');
  String get addKeyframe => _t('Додати ключовий кадр', 'Add keyframe');
  String get removeKeyframe => _t('Прибрати ключовий кадр', 'Remove keyframe');
  String get clearAnimation => _t('Прибрати анімацію', 'Remove animation');
  String get keyEasing => _t('Перехід від цього ключового кадру', 'Transition from this keyframe');
  String easingName(String n) => switch (n) {
        'linear' => _t('Рівномірно', 'Linear'),
        'easeIn' => _t('Розгін', 'Ease in'),
        'easeOut' => _t('Гальмування', 'Ease out'),
        'easeInOut' => _t('Плавно', 'Ease in and out'),
        'hold' => _t('Стрибком', 'Hold'),
        _ => n,
      };
  String get customColor => _t('Свій колір', 'Custom color');
  String get colorFormatHint => _t('Формат #RRGGBB або #AARRGGBB', 'Format #RRGGBB or #AARRGGBB');
  String get apply => _t('Застосувати', 'Apply');

  String get addVisualizer => _t('Візуалізатор', 'Visualizer');
  String get visualizerNeedsAudio => _t('Імпортуйте пісню — візуалізатор рухатиметься в такт музиці.',
      'Import a song and the visualizer will move with the music.');
  String get visualizerStyle => _t('Вигляд', 'Style');
  String vizStyleName(String n) => switch (n) {
        'bars' => _t('Стовпчики', 'Bars'),
        'mirror' => _t('Дзеркальні стовпчики', 'Mirrored bars'),
        'circle' => _t('Коло', 'Circle'),
        'wave' => _t('Хвиля гучності', 'Loudness wave'),
        'pulse' => _t('Пульс басу', 'Bass pulse'),
        'progress' => _t('Прогрес треку', 'Track progress'),
        _ => n,
      };
  String get vizBands => _t('Смуг', 'Bands');
  String get vizSensitivity => _t('Чутливість', 'Sensitivity');
  String get vizAttack => _t('Наростання', 'Attack');
  String get vizRelease => _t('Згасання', 'Release');
  String get vizThickness => _t('Товщина', 'Thickness');
  String get secondColor => _t('Другий колір', 'Second color');
  String get maskNone => _t('Без маски', 'No mask');
  String get maskCircle => _t('Коло', 'Circle');
  String get maskRounded => _t('Заокруглена', 'Rounded');

  String get tempo => _t('Темп і біт', 'Tempo and beat');
  String get tempoUnknown => _t('Темп не вдалося визначити впевнено.',
      'The tempo could not be detected reliably.');
  String tempoAuto(String bpm, int conf) => _t('$bpm BPM · впевненість $conf%', '$bpm BPM · confidence $conf%');
  String tempoManual(String bpm) => _t('$bpm BPM · задано вручну', '$bpm BPM · set manually');
  String get tempoSlower => _t('Повільніше на 0,5 BPM', 'Slower by 0.5 BPM');
  String get tempoFaster => _t('Швидше на 0,5 BPM', 'Faster by 0.5 BPM');
  String get beatEarlier => _t('Біт раніше на 10 мс', 'Beat 10 ms earlier');
  String get beatLater => _t('Біт пізніше на 10 мс', 'Beat 10 ms later');
  String get tempoReset => _t('Як визначено', 'Detected value');
  String get tempoHint => _t('Сітка бітів показана на шкалі таймлайну, кліпи до неї прилипають.',
      'Beats are marked on the timeline ruler and clips snap to them.');
  String get bestFragments => _t('Найкращі фрагменти', 'Best fragments');
  String get bestFragmentsHint => _t('Знайдено за енергією, повторами і ритмом. Натисніть, щоб вибрати.',
      'Found by energy, repetition and rhythm. Tap to use one.');

  String get addLyrics => _t('Текст пісні', 'Lyrics');
  String get addEffect => _t('Ефект', 'Effect');
  String get effect => _t('Ефект', 'Effect');
  String effectName(String n) => switch (n) {
        'grain' => _t('Зерно плівки', 'Film grain'),
        'rain' => _t('Дощ', 'Rain'),
        'snow' => _t('Сніг', 'Snow'),
        'fog' => _t('Туман', 'Fog'),
        'lightLeak' => _t('Відблиски світла', 'Light leaks'),
        'vignette' => _t('Віньєтка', 'Vignette'),
        'dust' => _t('Пил і іскри', 'Dust and sparkles'),
        _ => n,
      };
  String get intensity => _t('Сила', 'Intensity');
  String get speed => _t('Швидкість', 'Speed');
  String get anotherVariant => _t('Інший варіант', 'Another variation');
  String get blur => _t('Розмиття', 'Blur');
  String get kenBurnsIn => _t('Повільне наближення', 'Slow zoom in');
  String get kenBurnsOut => _t('Повільне віддалення', 'Slow zoom out');
  String savedTo(String path) => _t('Збережено: $path', 'Saved: $path');

  String get lyricsFiles => _t('Тексти пісень', 'Lyrics');
  String get lyricsImportFailed => _t('Не вдалося прочитати файл тексту. Підтримуються TXT, LRC, SRT, VTT у UTF-8.',
      'Could not read the lyrics file. TXT, LRC, SRT and VTT in UTF-8 are supported.');
  String get lyricsModeLine => _t('Рядок', 'Line');
  String get lyricsModeKaraoke => _t('Караоке', 'Karaoke');
  String get lyricsModeWords => _t('По словах', 'Word by word');
  String get lyricsShowNext => _t('Показувати наступний рядок', 'Show the next line');
  String get highlightColor => _t('Колір підсвічування', 'Highlight color');
  String get lyricsText => _t('Текст (кожен рядок — окремо)', 'Lyrics (one line per row)');
  String get lyricsTextHint => _t('Час рядків зберігається, якщо змінити лише слова.', 'Timings are kept when you only change words.');
  String lyricsTimed(int timed, int total) => _t('З часом: $timed з $total рядків', 'Timed: $timed of $total lines');
  String get lyricsImport => _t('Імпорт TXT/LRC/SRT/VTT', 'Import TXT/LRC/SRT/VTT');
  String get lyricsDistribute => _t('Розподілити рівномірно', 'Spread evenly');
  String get lyricsSync => _t('Синхронізувати під час прослуховування', 'Sync while listening');
  String lyricsSyncProgress(int n, int total) => _t('Рядок $n з $total', 'Line $n of $total');
  String get lyricsSyncHint => _t(
      'Увімкніть «Слухати фрагмент» і натискайте Enter або кнопку нижче на початку кожного рядка.',
      'Start playback and press Enter or the button below when each line begins.');
  String get lyricsStamp => _t('Почався цей рядок', 'This line starts now');
  String get lyricsSyncStop => _t('Завершити', 'Finish');

  String get promotion => _t('Просування', 'Promotion');
  String get copied => _t('Скопійовано', 'Copied');
  String get copy => _t('Копіювати', 'Copy');
  String get releaseInfo => _t('Про реліз', 'About the release');
  String get releaseLink => _t('Посилання на трек', 'Link to the track');
  String get genre => _t('Жанр', 'Genre');
  String get mood => _t('Настрій', 'Mood');
  String get pickReleaseDate => _t('Дата релізу', 'Release date');
  String releaseDateLabel(String d) => _t('Реліз: $d', 'Release: $d');
  String get descriptions => _t('Описи для публікацій', 'Post captions');
  String get descriptionsHint => _t('Створено локально з назви, виконавця, посилання і дати. Скопіюйте і за потреби відредагуйте.',
      'Generated locally from the title, artist, link and date. Copy and edit as you like.');
  String descriptionKind(String id) => switch (id) {
        'teaser' => _t('Тизер до релізу', 'Pre-release teaser'),
        'release' => _t('День релізу', 'Release day'),
        'reminder' => _t('Нагадування', 'Reminder'),
        'story' => _t('Історія пісні', 'Story behind the song'),
        'short' => _t('Коротко', 'Short'),
        _ => id,
      };
  String get postingPlan => _t('Календар публікацій', 'Posting calendar');
  String get postingPlanHint => _t('Тизери до релізу, реліз і нагадування після. Експорт у календар (ICS) або таблицю (CSV).',
      'Teasers before the release, the release and reminders after. Export to a calendar (ICS) or a table (CSV).');
  String get planVideos => _t('Роликів', 'Videos');
  String get planTeasers => _t('Тизерів до релізу', 'Teasers before release');
  String get planEvery => _t('Кожні N днів', 'Every N days');
  String get planHour => _t('Година публікації', 'Posting hour');
  String postKind(String n) => switch (n) {
        'teaser' => _t('тизер', 'teaser'),
        'release' => _t('реліз', 'release'),
        'reminder' => _t('нагадування', 'reminder'),
        'story' => _t('історія', 'story'),
        _ => n,
      };
  String planVideoN(int n) => _t('Ролик №$n', 'Video #$n');
  String get exportIcs => _t('Календар (ICS)', 'Calendar (ICS)');
  String get exportCsv => _t('Таблиця (CSV)', 'Table (CSV)');
  String get qrCode => _t('QR-код', 'QR code');
  String get qrHint => _t('QR-код посилання для постерів, сторіз і обкладинок. Зберігається як PNG.',
      'A QR code of the link for posters, stories and covers. Saved as PNG.');
  String get qrTooLong => _t('Посилання задовге для QR-коду.', 'The link is too long for a QR code.');
  String get qrNeedsLink => _t('Вкажіть посилання на трек вище.', 'Enter the track link above.');
  String get saveQr => _t('Зберегти PNG', 'Save PNG');

  String get campaign => _t('Серія роликів', 'Video series');
  String get campaignHint => _t(
      'Програма вибере різні фрагменти пісні (найкращі за енергією і повторами) і чергуватиме шаблони. Експорт іде по черзі; якщо щось перерветься, продовжите з того ж місця.',
      'The app picks different fragments of the song (best by energy and repetition) and rotates templates. Videos export one by one; if anything stops, resume where you left off.');
  String campaignCount(int n) => _t('Роликів: $n', 'Videos: $n');
  String get campaignLengths => _t('Довжина', 'Length');
  String get campaignTemplates => _t('Шаблони', 'Templates');
  String get applyBrandKit => _t('Застосувати бренд-кіт', 'Apply brand kit');
  String get outputFolder => _t('Папка для відео', 'Output folder');
  String get noFolder => _t('Папку не вибрано', 'No folder selected');
  String get campaignMakePlan => _t('Спланувати серію', 'Plan the series');
  String get campaignRemakePlan => _t('Спланувати заново', 'Plan again');
  String get campaignNoAnalysis => _t('Аналіз пісні ще не готовий — фрагменти буде розподілено рівномірно.',
      'Song analysis is not ready, fragments will be spread evenly.');
  String campaignProgress(int done, int total, int failed) =>
      _t('Готово $done з $total${failed > 0 ? ', з помилкою $failed' : ''}', 'Done $done of $total${failed > 0 ? ', failed $failed' : ''}');
  String get campaignStart => _t('Почати експорт', 'Start export');
  String get campaignResume => _t('Продовжити', 'Resume');
  String get retryFailed => _t('Повторити невдалі', 'Retry failed');

  String get brandKit => _t('Бренд-кіт', 'Brand kit');
  String get brandKitHint => _t('Ваші кольори, шрифт і нікнейм. Застосовуються до проєкту однією кнопкою і до серій роликів.',
      'Your colors, font and handle. Apply them to a project with one button and to video series.');
  String get brandName => _t('Назва', 'Name');
  String get brandHandle => _t('Нікнейм або сайт', 'Handle or website');
  String get accentColor => _t('Акцентний колір', 'Accent color');
  String get backgroundColor => _t('Колір тла', 'Background color');
  String get brandApplied => _t('Бренд-кіт застосовано (Ctrl+Z — скасувати)', 'Brand kit applied (Ctrl+Z to undo)');

  String get addRhythm => _t('Ритм-гра', 'Rhythm game');
  String rhythmGameName(String n) => switch (n) {
        'tiles' => _t('Плитки', 'Tiles'),
        'jump' => _t('Стрибки в такт', 'Bouncing ball'),
        'runner' => _t('Бігун', 'Runner'),
        'lanes' => _t('Ритм-доріжки', 'Rhythm lanes'),
        'hop' => _t('Кулька-стрибунець', 'Ball hop'),
        'ring' => _t('Кільце', 'Ring'),
        'snake' => _t('Змійка', 'Snake'),
        'catcher' => _t('Ловець', 'Catcher'),
        _ => n,
      };
  String rhythmGameHint(String n) => switch (n) {
        'tiles' => _t('Плитки падають у доріжки — натискайте, коли плитка торкається лінії.',
            'Tiles fall down the lanes; hit them as they touch the line.'),
        'lanes' => _t('Ноти мчать дорогою в перспективі до ваших клавіш.', 'Notes race down a road in perspective towards your keys.'),
        'ring' => _t('Стрілки летять до кільця з чотирьох боків — натискайте відповідний напрямок.',
            'Arrows fly to the ring from four sides; press the matching direction.'),
        'catcher' => _t('Ловіть кульки платформою в одній із трьох позицій.', 'Catch the balls with the paddle in one of three positions.'),
        'jump' => _t('Кулька підстрибує в такт — одна кнопка.', 'The ball bounces on the beat; one button.'),
        'hop' => _t('Кулька стрибає з плитки на плитку — натискайте на приземленні.', 'The ball hops from tile to tile; press on landing.'),
        'runner' => _t('Бігун перестрибує перешкоди — натискайте, щоб стрибнути.', 'The runner jumps over obstacles; press to jump.'),
        'snake' => _t('Лінія змінює напрямок на кожне натискання — повертайте на ромбах.',
            'The line changes direction on every press; turn on the diamonds.'),
        _ => '',
      };
  String get rhythmPlay => _t('Зіграти самому', 'Play it yourself');
  String get rhythmPlayHint => _t('Зіграйте під пісню — ваша спроба з рахунком потрапить у ролик.',
      'Play along with the song; your run with its score goes into the video.');
  String get rhythmClear => _t('Видалити мою гру', 'Remove my run');
  String rhythmRecorded(String grade, String acc, int score) =>
      _t('У ролику ваша гра: оцінка $grade, точність $acc%, $score очок.', 'Your run is in the video: grade $grade, accuracy $acc%, $score points.');
  String get rhythmAuto => _t('Зараз гра проходиться автоматично ідеально в такт.', 'The game currently plays itself perfectly on the beat.');
  String get rhythmShowHud => _t('Показувати рахунок і комбо', 'Show score and combo');
  String get rhythmReady => _t('Готові?', 'Ready?');
  String get rhythmStart => _t('Почати', 'Start');
  String get rhythmPreparing => _t('Готуємо звук…', 'Preparing audio…');
  String rhythmKeysLanes(String keys) => _t('Клавіші: $keys або торкайтеся доріжок', 'Keys: $keys, or tap the lanes');
  String get rhythmKeysRing => _t('Стрілки або W A S D, або торкайтеся відповідного боку екрана', 'Arrow keys or W A S D, or tap that side of the screen');
  String get rhythmKeysCatcher => _t('← ↓ → або A S D, або торкайтеся лівої, середньої чи правої частини', '← ↓ → or A S D, or tap left, middle or right');
  String get rhythmKeysSingle => _t('Пробіл, клік або дотик', 'Space, click or tap');
  String get rhythmResults => _t('Результат', 'Result');
  String get rhythmScore => _t('Очки', 'Score');
  String get rhythmAccuracy => _t('Точність', 'Accuracy');
  String get rhythmMaxCombo => _t('Найдовше комбо', 'Best combo');
  String get rhythmSave => _t('Зберегти в ролик', 'Save to video');
  String get rhythmRetry => _t('Ще раз', 'Try again');
  String get rhythmDiscard => _t('Вийти без збереження', 'Leave without saving');
  String get rhythmOffset => _t('Поправка реакції', 'Timing offset');
  String get rhythmOffsetHint => _t('Якщо влучання стабільно запізнюються чи поспішають, зсуньте повзунок і зіграйте ще раз.',
      'If your hits are consistently late or early, move the slider and play again.');
  String get rhythmNoNotes => _t('У цьому фрагменті замало нот. Збільште щільність або довжину шару.',
      'This fragment has too few notes. Increase density or the layer length.');

  String get rhythmGame => _t('Гра', 'Game');
  String get lanes => _t('Доріжок', 'Lanes');
  String get lookahead => _t('Час на екрані', 'Time on screen');
  String get density => _t('Щільність нот', 'Note density');
  String get rhythmNeedsAudio => _t('Ноти й стрибки беруться з ритму пісні. До імпорту показано демонстрацію.',
      'Notes and jumps follow the song rhythm. A demo is shown until a song is imported.');
  String get more => _t('Ще', 'More');

  String get mediaUnavailable => _t(
      'Не вдалося запустити відеокодек Windows. Якщо у вас редакція Windows N або KN, встановіть безкоштовний «Media Feature Pack» у Параметри → Програми → Додаткові компоненти і перезапустіть програму.',
      'The Windows video codec could not start. On Windows N or KN editions, install the free "Media Feature Pack" in Settings → Apps → Optional features and restart the app.');
  String get help => _t('Довідка', 'Help');
  String get helpWorkflow => _t('Як зробити ролик', 'How to make a video');
  String get helpStep1 => _t('Створіть проєкт, імпортуйте пісню й обкладинку.', 'Create a project, import a song and a cover.');
  String get helpStep2 => _t('Виберіть фрагмент: 15/30/60 с або один із «Найкращих фрагментів».', 'Pick a fragment: 15/30/60 s or one of the "Best fragments".');
  String get helpStep3 => _t('Застосуйте шаблон і за бажання змініть текст, кольори, рух і шари на таймлайні.',
      'Apply a template and adjust text, colors, motion and layers on the timeline if you like.');
  String get helpStep4 => _t('Додайте текст пісні, візуалізатор, ефекти або ритм-гру.', 'Add lyrics, a visualizer, effects or a rhythm game.');
  String get helpStep5 => _t('Експортуйте MP4 9:16 або зробіть серію роликів і календар публікацій у «Просуванні».',
      'Export a 9:16 MP4, or make a video series and a posting calendar in "Promotion".');
  String get helpShortcuts => _t('Гарячі клавіші редактора', 'Editor shortcuts');
  String get keySpace => _t('Пробіл', 'Space');
  String get helpPlay => _t('Слухати / зупинити', 'Play / stop');
  String get helpUndo => _t('Скасувати', 'Undo');
  String get helpRedo => _t('Повторити', 'Redo');
  String get helpDuplicate => _t('Дублювати шар', 'Duplicate layer');
  String get helpDelete => _t('Видалити шар', 'Delete layer');
  String get helpSplit => _t('Розрізати шар за курсором', 'Split layer at the playhead');
  String get helpFrame => _t('Кадр назад / вперед', 'Previous / next frame');
  String get helpSecond => _t('Секунда назад / вперед', 'Previous / next second');
  String get helpLyricsSync => _t('Позначити початок рядка під час синхронізації тексту', 'Mark a line start while syncing lyrics');
  String get helpDeselect => _t('Зняти виділення', 'Deselect');
  String get helpTips => _t('Поради', 'Tips');
  String get helpTipTimeline => _t('Кліпи прилипають до країв, курсора і бітів. Колесо з Shift прокручує таймлайн.',
      'Clips snap to edges, the playhead and beats. Shift + wheel scrolls the timeline.');
  String get helpTipKeys => _t('Поставте ромб у двох точках і змініть значення — між ними буде плавний рух.',
      'Set a diamond at two points and change the value: the motion between them is smooth.');
  String get helpTipLyrics => _t('Вставте текст, увімкніть «Синхронізувати» і натискайте Enter на початку кожного рядка.',
      'Paste the lyrics, start "Sync" and press Enter when each line begins.');
  String get helpTipCampaign => _t('Серію можна перервати й продовжити пізніше — готові ролики не перезаписуються.',
      'A series can be stopped and resumed later; finished videos are not redone.');
  String get helpPrivacyTitle => _t('Приватність', 'Privacy');
  String get savedToGallery => _t('Ролик збережено в галерею (альбом InkBeat).', 'Saved to your gallery (InkBeat album).');
  String get galleryDenied =>
      _t('Немає дозволу на галерею. Ролик збережено у файлах застосунку — його можна надіслати кнопкою «Поділитися».',
          'No gallery permission. The video is in the app files; use "Share" to send it.');
  String get galleryFailed => _t('Не вдалося додати ролик у галерею. Скористайтеся кнопкою «Поділитися».',
      'Could not add the video to the gallery. Use "Share" instead.');
  String get share => _t('Поділитися', 'Share');
  String get openGallery => _t('Відкрити галерею', 'Open gallery');
  String get campaignToGallery => _t('Готові ролики автоматично збережуться в галерею, в альбом InkBeat.',
      'Finished videos are saved to your gallery, in the InkBeat album.');
  String get tabEdit => _t('Монтаж', 'Edit');
  String get tabLayer => _t('Шар', 'Layer');
  String get tabMusic => _t('Музика', 'Music');
  String get tabLook => _t('Вигляд', 'Look');
  String get tabExport => _t('Експорт', 'Export');
  String get performance => _t('Продуктивність', 'Performance');
  String get performanceHint => _t('Як прев\'ю поводиться на слабких пристроях. На готовий ролик це не впливає.',
      'How the preview behaves on slower devices. The exported video is not affected.');
  String get perfAuto => _t('Авто', 'Auto');
  String get perfQuality => _t('Якість', 'Quality');
  String get perfSaver => _t('Економія', 'Saver');
  String get perfAutoHint => _t('Застосунок сам вмикає економію, якщо прев\'ю не встигає.', 'Saver turns on by itself when the preview lags.');
  String get perfQualityHint => _t('Повна якість прев\'ю.', 'Full preview quality.');
  String get perfSaverHint => _t('Менше частинок, без розмиття в прев\'ю, легші мініатюри шаблонів.',
      'Fewer particles, no blur in the preview, lighter template thumbnails.');
  String get saverActive => _t('Економний режим прев\'ю', 'Preview saver mode');
  String get lyricsTapNext => _t('Наступний рядок', 'Next line');
  String get layerNone => _t('Виберіть шар на таймлайні або в прев\'ю.', 'Select a layer on the timeline or in the preview.');
  String get exportKeepOpen => _t('Не згортайте застосунок, доки ролик не буде готовий.', 'Keep the app open until the video is ready.');
  String get timelineHintTouch => _t('Перетягуйте кліпи і їхні краї пальцем. Торкніться шкали, щоб перемістити курсор.',
      'Drag clips and their edges with your finger. Tap the ruler to move the playhead.');
  String get helpTipTimelineTouch => _t('Кліпи прилипають до країв, курсора і бітів. Масштаб таймлайну змінюється повзунком над ним.',
      'Clips snap to edges, the playhead and beats. Use the slider above the timeline to zoom.');
}
