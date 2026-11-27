# VideoGrabber

Бесплатное нативное macOS-приложение с графическим интерфейсом для загрузки видео
с YouTube, TikTok, Instagram, X (Twitter) и [1700+ других сайтов](https://github.com/yt-dlp/yt-dlp/blob/master/supportedsites.md).

Это GUI-обёртка над проверенным/open-source инструментом [yt-dlp](https://github.com/yt-dlp/yt-dlp).
Никакой рекламы, трекеров, ограничений и загрузки на сторонние серверы — всё работает локально на вашем компьютере.

## Возможности

- Вставка ссылки из буфера обмена одним нажатием
- Выбор качества: лучшее доступное / 1080p / 720p / только аудио в MP3 или FLAC
- Классические шорткаты **⌘C / ⌘V / ⌘A** в поле ссылки; при запуске курсор сразу стоит в этом поле
- Выбор формата файла: авто (как на сайте), MP4, MKV, WebM, MOV, AVI, FLV
- Выбор папки назначения и кнопка «Открыть папку»
- Живой прогресс загрузки, статус и подробный лог работы yt-dlp
- Кнопка отмены загрузки
- Поддержка плейлистов (по умолчанию скачивается только одно видео)
- Передача cookies для YouTube (из браузера или из файла `cookies.txt`) — обходит проверку «вы не бот»

### Формат файла

Список «Формат» задаёт контейнер результата. При выборе конкретного формата приложение
передаёт yt-dlp опции `--merge-output-format` (для раздельных видео/аудио потоков)
и `--remux-video` (для одиночных файлов). Конвертация выполняется через `ffmpeg`,
по возможности без перекодирования — качество не теряется. «Как на сайте (авто)»
оставляет расширение, которое отдаёт источник. Для режима «Только аудио (MP3)»
выбор формата не влияет на результат.

### Cookies для YouTube

YouTube часто требует авторизацию даже для публичных роликов (`Sign in to confirm you're not a bot`).
В выпадающем списке «Cookies» выберите браузер, где вы вошли в YouTube (Chrome / Safari / Firefox / Edge),
либо пункт «Файл cookies.txt...» и укажите файл cookies в формате Netscape.

**На другом компьютере:** выберите браузер в списке Cookies и нажмите кнопку **«Обновить»** —
приложение само экспортирует свежие cookies в `~/Library/Application Support/VideoGrabber/cookies.txt`.
Если macOS не даст доступ к базе браузера, один раз включите **Full Disk Access** для
`VideoGrabber.app` в Системных настройках и нажмите «Обновить» снова. Старый файл при этом
удаляется автоматически: иначе устаревшие значения `SID` перезаписывают свежие cookies.

Альтернативы из [официального FAQ yt-dlp](https://github.com/yt-dlp/yt-dlp/wiki/FAQ#how-do-i-pass-cookies-to-yt-dlp):
экспорт cookies через расширение «Get cookies.txt LOCALLY» и выбор файла в приложении.
[PO Token Guide](https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide) рекомендует плагины
`bgutil-ytdlp-pot-provider` / `yt-dlp-getpot-wpc`, но токены не гарантируют обход проверки
по IP и в текущем виде не заменяют cookies.

- Пункт «Chrome (сохранённые cookies)» использует готовый файл
  `~/Library/Application Support/VideoGrabber/cookies.txt` — он работает без Full Disk Access.
  Обновить его можно командой (нужен доступ к cookies Chrome):

  ```bash
  ./Resources/refresh_cookies.sh
  ```
  Скрипт обязательно удаляет старый файл перед экспортом: иначе устаревшие
  значения `SID` из него перезаписывают свежие cookies браузера и YouTube
  снова начинает требовать проверку «вы не бот».

- Прямое чтение cookies через Safari/Firefox/Edge может требовать **Full Disk Access** для `VideoGrabber.app`
  (Системные настройки → Конфиденциальность и безопасность → Полный доступ к диску).
- Чтобы получить файл cookies: установите в браузер расширение «Get cookies.txt LOCALLY»,
  откройте youtube.com, нажмите расширение и сохраните `cookies.txt`, затем выберите его в приложении.
- Для TikTok / Instagram / Twitter cookies обычно не нужны.

## Установка зависимостей

Приложение использует уже установленные в системе инструменты:

```bash
brew install yt-dlp ffmpeg deno
```

- `yt-dlp` — загрузка видео
- `ffmpeg` — объединение видео и аудио, конвертация в MP3
- `deno` — JavaScript-вызовы для YouTube

## Иконка

В проекте есть фирменная иконка `Resources/AppIcon.icns` (синий скруглённый квадрат со стрелкой загрузки).
Она пересобирается из `Resources/make_icon.swift`:

```bash
swiftc -O Resources/make_icon.swift -o /tmp/make_icon
/tmp/make_icon Resources/AppIcon.iconset
iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
```

`build.sh` автоматически кладёт иконку в `Contents/Resources/` и прописывает её в `Info.plist`.

## Сборка

Нужны только Xcode Command Line Tools (команда `swiftc`):

```bash
chmod +x Resources/download_tools.sh build.sh
./Resources/download_tools.sh   # одноразово: yt-dlp + ffmpeg + deno
./build.sh
open VideoGrabber.app
```

Готовый `.pkg` из [Releases](https://github.com/alekssmir044/VideoGrabber/releases)
уже содержит все зависимости и скачивать их отдельно не требует.

Приложение соберётся в папке проекта. При желании перетащите `VideoGrabber.app` в `/Applications`.

## Использование

1. Скопируйте ссылку на видео в браузере.
2. Нажмите «Вставить» в приложении.
3. Выберите качество и папку.
4. Нажмите «Скачать».

## Обновление yt-dlp

```bash
brew upgrade yt-dlp
```

## Правовая информация

Используйте приложение только для контента, который вам принадлежит, или для загрузки,
разрешённой владельцем и правилами платформы. Скачивание чужих материалов может нарушать
авторские права и условия использования сервисов.

## Лицензия

Исходный код этого GUI — свободный (Unlicense). Сам `yt-dlp` распространяется под лицензией
Unlicense / MIT. См. [THIRD_PARTY_LICENSES.txt](https://github.com/yt-dlp/yt-dlp/blob/master/THIRD_PARTY_LICENSES.txt).
