import AppKit
import Foundation

// MARK: - Качество загрузки

enum QualityOption: String, CaseIterable, Identifiable {
    case best = "Лучшее доступное"
    case fullHD = "1080p (Full HD)"
    case hd = "720p (HD)"
    case audioMP3 = "Только аудио (MP3)"
    case audioFLAC = "Только аудио (FLAC)"

    var id: String { rawValue }

    var isAudioOnly: Bool {
        self == .audioMP3 || self == .audioFLAC
    }
}

enum CookiesOption {
    case none
    case browser(String)
    case file(String)
}

enum VideoFormatOption: String, CaseIterable, Identifiable {
    case auto = "Как на сайте (авто)"
    case mp4 = "MP4"
    case mkv = "MKV"
    case webm = "WebM"
    case mov = "MOV"
    case avi = "AVI"
    case flv = "FLV"

    var id: String { rawValue }

    /// Расширение контейнера для ffmpeg, nil — оставить как есть.
    var container: String? {
        switch self {
        case .auto: return nil
        default: return rawValue.lowercased()
        }
    }
}

// MARK: - Менеджер загрузки

protocol DownloadManagerDelegate: AnyObject {
    func downloadManager(_ manager: DownloadManager, didUpdateStatus status: String, progress: Double)
    func downloadManager(_ manager: DownloadManager, didAppendLine line: String)
    func downloadManager(_ manager: DownloadManager, didChangeRunning running: Bool)
}

final class DownloadManager {
    weak var delegate: DownloadManagerDelegate?

    private(set) var isRunning = false
    var outputDirectory: String = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Downloads").path

    private var process: Process?
    private let percentPattern = #"\[download\]\s+(\d+(?:\.\d+)?)%"#

    private var bundledTools: String? {
        Bundle.main.resourceURL?.appendingPathComponent("tools").path
    }

    private var ytDlpPath: String? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let bundledTools { candidates.append(bundledTools + "/yt-dlp") }
        candidates += [
            "/opt/homebrew/bin/yt-dlp",
            "/usr/local/bin/yt-dlp",
            NSHomeDirectory() + "/.local/bin/yt-dlp",
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    private func taskEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        var binPaths: [String] = []
        if let bundledTools { binPaths.append(bundledTools) }
        binPaths += [
            "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
            "/bin", "/usr/sbin", "/sbin",
        ]
        env["PATH"] = binPaths.joined(separator: ":")
        return env
    }

    private func emit(_ line: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.downloadManager(self, didAppendLine: line)
        }
    }

    func note(_ line: String) { emit(line) }

    private func setStatus(_ status: String, progress: Double) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.downloadManager(self, didUpdateStatus: status, progress: progress)
        }
    }

    private func setRunning(_ running: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isRunning = running
            self.delegate?.downloadManager(self, didChangeRunning: running)
        }
    }

    func start(url: String, quality: QualityOption, allowPlaylist: Bool,
               cookies: CookiesOption, format: VideoFormatOption) {
        let clean = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            emit("⚠️ Сначала вставьте ссылку на видео")
            setStatus("Нет ссылки", progress: 0)
            return
        }
        guard let exe = ytDlpPath else {
            emit("❌ yt-dlp не найден. Установите: brew install yt-dlp ffmpeg deno")
            setStatus("yt-dlp не найден", progress: 0)
            return
        }

        stop()

        var args: [String] = ["--no-colors", "--newline"]
        if !allowPlaylist { args.append("--no-playlist") }

        switch cookies {
        case .none:
            break
        case .browser(let name):
            args += ["--cookies-from-browser", name]
        case .file(let path):
            args += ["--cookies", path]
        }

        switch quality {
        case .best:
            args += ["-f", "bestvideo+bestaudio/best"]
        case .fullHD:
            args += ["-f", "bestvideo[height<=1080]+bestaudio/best[height<=1080]"]
        case .hd:
            args += ["-f", "bestvideo[height<=720]+bestaudio/best[height<=720]"]
        case .audioMP3:
            args += ["-x", "--audio-format", "mp3", "--audio-quality", "0"]
        case .audioFLAC:
            args += ["-x", "--audio-format", "flac"]
        }

        // Смена контейнера: merge для раздельных потоков + remux для одиночных файлов.
        // Для аудио (MP3/FLAC) эти опции не нужны.
        if !quality.isAudioOnly, let container = format.container {
            args += ["--merge-output-format", container, "--remux-video", container]
        }

        args += ["-o", outputDirectory + "/%(title)s [%(id)s].%(ext)s"]

        try? FileManager.default.createDirectory(
            atPath: outputDirectory, withIntermediateDirectories: true
        )

        let task = Process()
        task.executableURL = URL(fileURLWithPath: exe)
        task.arguments = args + [clean]

        // GUI-приложение не наследует PATH из терминала — задаём его явно.
        task.environment = taskEnvironment()

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe

        setRunning(true)
        setStatus("Подключение...", progress: 0)
        emit("▶ Загрузка: \(quality.rawValue)")
        emit("📁 \(outputDirectory)")

        let handle = pipe.fileHandleForReading
        var buffer = ""

        handle.readabilityHandler = { [weak self] fileHandle in
            let data = fileHandle.availableData
            if data.isEmpty {
                fileHandle.readabilityHandler = nil
                return
            }
            buffer += String(decoding: data, as: UTF8.self)
            while let newline = buffer.range(of: "\n") {
                let line = String(buffer[buffer.startIndex..<newline.lowerBound])
                buffer.removeSubrange(buffer.startIndex..<newline.upperBound)
                let output = line
                DispatchQueue.main.async { self?.handleLine(output) }
            }
        }

        task.terminationHandler = { [weak self] finishedTask in
            DispatchQueue.main.async {
                guard let self else { return }
                handle.readabilityHandler = nil
                // Процесс может завершиться раньше, чем сработает readabilityHandler —
                // дочитываем pipe, иначе сообщения об ошибке теряются.
                buffer += String(decoding: handle.readDataToEndOfFile(), as: UTF8.self)
                while let newline = buffer.range(of: "\n") {
                    let line = String(buffer[buffer.startIndex..<newline.lowerBound])
                    buffer.removeSubrange(buffer.startIndex..<newline.upperBound)
                    self.handleLine(line)
                }
                let rest = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rest.isEmpty { self.handleLine(rest) }
                buffer = ""
                self.setRunning(false)
                if finishedTask.terminationStatus == 0 {
                    self.setStatus("✅ Готово", progress: 1)
                    self.emit("✅ Завершено успешно")
                } else {
                    self.setStatus("❌ Ошибка (код \(finishedTask.terminationStatus))", progress: 0)
                    self.emit("❌ Процесс завершился с кодом \(finishedTask.terminationStatus)")
                }
            }
        }

        process = task
        do {
            try task.run()
        } catch {
            setRunning(false)
            setStatus("❌ Не удалось запустить", progress: 0)
            emit("❌ \(error.localizedDescription)")
        }
    }

    func stop() {
        guard let task = process, task.isRunning else { return }
        task.terminate()
        emit("🛑 Отменено пользователем")
    }

    /// Обновляет cookies из браузера и сохраняет их в файл приложения.
    /// Старый файл удаляется обязательно: иначе устаревшие SID перезаписывают свежие.
    func refreshCookies(browser: String) {
        guard let exe = ytDlpPath else {
            setStatus("yt-dlp не найден", progress: 0)
            return
        }
        let saved = NSHomeDirectory() + "/Library/Application Support/VideoGrabber/cookies.txt"
        try? FileManager.default.createDirectory(
            at: URL(fileURLWithPath: saved).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        stop()
        setRunning(true)
        setStatus("Обновление cookies из \(browser)...", progress: 0)

        let task = Process()
        task.executableURL = URL(fileURLWithPath: exe)
        task.arguments = [
            "--no-colors",
            "--cookies", saved,
            "--cookies-from-browser", browser,
            "--simulate", "--no-playlist",
            "https://www.youtube.com",
        ]
        task.environment = taskEnvironment()
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        process = task

        DispatchQueue.global().async { [weak self] in
            try? FileManager.default.removeItem(atPath: saved)
            do {
                try task.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                let output = String(decoding: data, as: UTF8.self)
                let ok = task.terminationStatus == 0
                    && FileManager.default.fileExists(atPath: saved)
                if ok {
                    try? FileManager.default.setAttributes(
                        [.posixPermissions: 0o600], ofItemAtPath: saved
                    )
                }
                DispatchQueue.main.async {
                    for line in output.split(separator: "\n") { self?.emit(String(line)) }
                    if ok {
                        self?.setStatus("✅ Cookies обновлены", progress: 1)
                        self?.emit("✅ Cookies сохранены: \(saved)")
                    } else {
                        self?.setStatus("❌ Не удалось обновить cookies", progress: 0)
                        self?.emit("❌ Если macOS просит доступ — включите Full Disk Access для VideoGrabber.app")
                    }
                    self?.setRunning(false)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.emit("❌ \(error.localizedDescription)")
                    self?.setStatus("❌ Ошибка обновления cookies", progress: 0)
                    self?.setRunning(false)
                }
            }
        }
    }

    private func handleLine(_ line: String) {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        emit(text)

        if text.contains("[Extracting]") || text.contains("[generic]") {
            setStatus("Получение информации о видео...", progress: 0)
        } else if let value = percent(from: text) {
            setStatus(String(format: "Загрузка: %.0f%%", value), progress: value / 100)
        } else if text.contains("[Merger]") || text.contains("[ffmpeg]")
                    || text.contains("[PostProcessor]") {
            setStatus("Обработка и сборка файла...", progress: 1)
        }
    }

    private func percent(from text: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: percentPattern) else { return nil }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, range: range),
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return Double(text[r])
    }
}

// MARK: - Окно и интерфейс

final class MainViewController: NSViewController {
    private let manager = DownloadManager()

    private let urlField = NSTextField(string: "")
    private let qualityPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let formatPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let folderField = NSTextField(string: "")
    private let playlistCheckbox = NSButton(checkboxWithTitle: "Скачать плейлист целиком (иначе только одно видео)",
                                             target: nil, action: nil)
    private let downloadButton = NSButton(title: "Скачать", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Отмена", target: nil, action: nil)
    private let openFolderButton = NSButton(title: "Открыть папку", target: nil, action: nil)
    private let pasteButton = NSButton(title: "Вставить", target: nil, action: nil)
    private let chooseButton = NSButton(title: "Выбрать...", target: nil, action: nil)
    private let statusField = NSTextField(labelWithString: "Готов к работе")
    private let progressBar = NSProgressIndicator()
    private let logView = NSTextView()
    private var logText = ""

    private let cookiesPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let refreshCookiesButton = NSButton(title: "Обновить", target: nil, action: nil)
    private let cookiesPathField = NSTextField(string: "")
    private var cookiesFilePath: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        manager.delegate = self
        buildUI()
    }

    private func buildUI() {
        view.frame = NSRect(x: 0, y: 0, width: 700, height: 660)

        // Заголовок
        let icon = NSImageView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        icon.image = NSImage(systemSymbolName: "arrow.down.circle.fill",
                             accessibilityDescription: nil)
        icon.contentTintColor = .controlAccentColor
        let title = NSTextField(labelWithString: "VideoGrabber")
        title.font = .systemFont(ofSize: 19, weight: .bold)
        let subtitle = NSTextField(labelWithString: "YouTube · TikTok · Instagram · X — локально и бесплатно")
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = .secondaryLabelColor
        let titleBox = NSView()
        titleBox.addSubview(title)
        titleBox.addSubview(subtitle)
        title.translatesAutoresizingMaskIntoConstraints = false
        subtitle.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: titleBox.topAnchor, constant: 2),
            title.leadingAnchor.constraint(equalTo: titleBox.leadingAnchor),
            subtitle.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 2),
            subtitle.leadingAnchor.constraint(equalTo: titleBox.leadingAnchor),
            titleBox.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        let header = horizontal([icon, titleBox], spacing: 12)

        // Ссылка
        let urlLabel = NSTextField(labelWithString: "Ссылка на видео")
        urlLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        urlField.placeholderString = "https://..."
        urlField.font = .systemFont(ofSize: 13)
        urlField.bezelStyle = .roundedBezel
        urlField.isBordered = true
        urlField.drawsBackground = true
        setLowHugging(urlField)
        pasteButton.bezelStyle = .rounded
        pasteButton.target = self
        pasteButton.action = #selector(pasteTapped)
        let urlRow = horizontal([urlField, pasteButton], spacing: 8)

        // Качество
        let qualityLabel = NSTextField(labelWithString: "Качество:")
        qualityLabel.font = .systemFont(ofSize: 12)
        for option in QualityOption.allCases { qualityPopup.addItem(withTitle: option.rawValue) }
        qualityPopup.selectItem(at: 0)
        qualityPopup.target = self
        qualityPopup.action = #selector(qualityChanged)
        let qualityRow = horizontal([qualityLabel, qualityPopup], spacing: 8)

        // Формат файла
        let formatLabel = NSTextField(labelWithString: "Формат:")
        formatLabel.font = .systemFont(ofSize: 12)
        for option in VideoFormatOption.allCases { formatPopup.addItem(withTitle: option.rawValue) }
        formatPopup.selectItem(at: 0)
        let formatRow = horizontal([formatLabel, formatPopup], spacing: 8)

        // Папка
        let folderLabel = NSTextField(labelWithString: "Папка:")
        folderLabel.font = .systemFont(ofSize: 12)
        folderField.stringValue = manager.outputDirectory
        folderField.font = .systemFont(ofSize: 11)
        folderField.isEditable = false
        folderField.isSelectable = true
        folderField.bezelStyle = .roundedBezel
        folderField.isBordered = true
        folderField.drawsBackground = true
        folderField.lineBreakMode = .byTruncatingMiddle
        setLowHugging(folderField)
        chooseButton.bezelStyle = .rounded
        chooseButton.target = self
        chooseButton.action = #selector(chooseFolderTapped)
        let folderRow = horizontal([folderLabel, folderField, chooseButton], spacing: 8)

        // Cookies (нужны YouTube, чтобы не получать «вы не бот»)
        let cookiesLabel = NSTextField(labelWithString: "Cookies:")
        cookiesLabel.font = .systemFont(ofSize: 12)
        for item in ["Без cookies", "Chrome (сохранённые cookies)", "Safari", "Firefox", "Edge", "Файл cookies.txt..."] {
            cookiesPopup.addItem(withTitle: item)
        }
        cookiesPopup.target = self
        cookiesPopup.action = #selector(cookiesChanged)
        cookiesPathField.font = .systemFont(ofSize: 11)
        cookiesPathField.isEditable = false
        cookiesPathField.isSelectable = true
        cookiesPathField.isBordered = false
        cookiesPathField.drawsBackground = false
        cookiesPathField.lineBreakMode = .byTruncatingMiddle
        cookiesPathField.placeholderString = "файл не выбран"
        setLowHugging(cookiesPathField)
        refreshCookiesButton.bezelStyle = .rounded
        refreshCookiesButton.target = self
        refreshCookiesButton.action = #selector(refreshCookiesTapped)
        refreshCookiesButton.toolTip = "Обновить cookies из выбранного браузера"
        let cookiesRow = horizontal([
            cookiesLabel, cookiesPopup, refreshCookiesButton, cookiesPathField,
        ], spacing: 8)

        // Кнопки
        downloadButton.bezelStyle = .rounded
        downloadButton.contentTintColor = .controlAccentColor
        downloadButton.font = .systemFont(ofSize: 13, weight: .semibold)
        downloadButton.target = self
        downloadButton.action = #selector(downloadTapped)
        cancelButton.bezelStyle = .rounded
        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped)
        cancelButton.isHidden = true
        openFolderButton.bezelStyle = .rounded
        openFolderButton.target = self
        openFolderButton.action = #selector(openFolderTapped)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actionsRow = horizontal([downloadButton, cancelButton, spacer, openFolderButton], spacing: 8)

        // Прогресс
        statusField.font = .systemFont(ofSize: 12)
        statusField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.doubleValue = 0
        progressBar.heightAnchor.constraint(equalToConstant: 8).isActive = true
        let progressRow = vertical([statusField, progressBar], spacing: 6)

        // Лог
        logView.isEditable = false
        logView.isRichText = false
        logView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.textColor = .secondaryLabelColor
        logView.textContainer?.widthTracksTextView = true
        let logScroll = NSScrollView(frame: .zero)
        logScroll.documentView = logView
        logScroll.hasVerticalScroller = true
        logScroll.autohidesScrollers = true
        logScroll.borderType = .bezelBorder
        logScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true

        // Подвал
        let footer = NSTextField(labelWithString: "Работает локально: yt-dlp + ffmpeg + deno")
        footer.font = .systemFont(ofSize: 10)
        footer.textColor = .tertiaryLabelColor

        let root = vertical([
            header, urlLabel, urlRow, qualityRow, formatRow, folderRow, cookiesRow,
            playlistCheckbox, actionsRow, progressRow, logScroll, footer,
        ], spacing: 12)
        root.alignment = .leading
        disableAutoresizing(on: root)
        view.addSubview(root)
        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
        ])
        // Каждая строка должна занимать всю ширину окна, иначе поля сжимаются
        // до своей intrinsic-ширины и уезжают к правому краю.
        for row in root.arrangedSubviews {
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
        }
    }

    private func disableAutoresizing(on view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        // NSScrollView сам управляет размером своего documentView.
        guard !(view is NSScrollView) else { return }
        for subview in view.subviews { disableAutoresizing(on: subview) }
    }

    private func horizontal(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = spacing
        stack.distribution = .fill
        return stack
    }

    private func vertical(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }

    private func setLowHugging(_ view: NSView) {
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    // MARK: Действия

    override func viewDidAppear() {
        super.viewDidAppear()
        // Сразу переводим фокус в поле ссылки, чтобы Cmd+V работал без клика.
        view.window?.makeFirstResponder(urlField)
    }

    @objc private func qualityChanged() {
        let option = QualityOption.allCases[qualityPopup.indexOfSelectedItem]
        formatPopup.isEnabled = !option.isAudioOnly
    }

    @objc private func pasteTapped() {
        urlField.stringValue = NSPasteboard.general.string(forType: .string) ?? urlField.stringValue
        view.window?.makeFirstResponder(urlField)
    }

    @objc private func chooseFolderTapped() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Выбрать"
        if panel.runModal() == .OK, let url = panel.url {
            manager.outputDirectory = url.path
            folderField.stringValue = url.path
        }
    }

    @objc private func cookiesChanged() {
        if cookiesPopup.indexOfSelectedItem == 5 {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.prompt = "Выбрать"
            if panel.runModal() == .OK, let url = panel.url {
                cookiesFilePath = url.path
                cookiesPathField.stringValue = url.path
                return
            }
            cookiesPopup.selectItem(at: 0)
        }
        cookiesFilePath = nil
        cookiesPathField.stringValue = ""
    }

    private func currentCookiesOption() -> CookiesOption {
        let index = cookiesPopup.indexOfSelectedItem
        if index == 5, let path = cookiesFilePath { return .file(path) }
        if index == 1 {
            // Сохранённый файл cookies работает без Full Disk Access и не сбрасывается
            // при пересборке приложения. Если файла нет — пробуем прочитать браузер напрямую.
            let saved = NSHomeDirectory() + "/Library/Application Support/VideoGrabber/cookies.txt"
            if FileManager.default.fileExists(atPath: saved) { return .file(saved) }
            return .browser("chrome")
        }
        if index > 1 && index < 5 {
            return .browser(["safari", "firefox", "edge"][index - 2])
        }
        return .none
    }

    @objc private func refreshCookiesTapped() {
        let index = cookiesPopup.indexOfSelectedItem
        let browsers = ["chrome", "safari", "firefox", "edge"]
        guard index >= 1 && index <= 4 else {
            logText = ""
            logView.string = ""
            manager.note("ℹ️ Выберите браузер в списке Cookies, затем нажмите «Обновить»")
            return
        }
        logText = ""
        logView.string = ""
        manager.refreshCookies(browser: browsers[index - 1])
    }

    @objc private func downloadTapped() {
        let option = QualityOption.allCases[qualityPopup.indexOfSelectedItem]
        let allowPlaylist = playlistCheckbox.state == .on
        logText = ""
        logView.string = ""
        let format = VideoFormatOption.allCases[formatPopup.indexOfSelectedItem]
        manager.start(url: urlField.stringValue, quality: option,
                      allowPlaylist: allowPlaylist, cookies: currentCookiesOption(),
                      format: format)
    }

    @objc private func cancelTapped() {
        manager.stop()
    }

    @objc private func openFolderTapped() {
        NSWorkspace.shared.open(URL(fileURLWithPath: manager.outputDirectory))
    }
}

// MARK: - Делегат загрузки

extension MainViewController: DownloadManagerDelegate {
    func downloadManager(_ manager: DownloadManager, didUpdateStatus status: String, progress: Double) {
        statusField.stringValue = status
        progressBar.doubleValue = progress
    }

    func downloadManager(_ manager: DownloadManager, didAppendLine line: String) {
        logText += line + "\n"
        logView.string = logText
        logView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        logView.textColor = .secondaryLabelColor
        logView.scrollToEndOfDocument(nil)
    }

    func downloadManager(_ manager: DownloadManager, didChangeRunning running: Bool) {
        downloadButton.isHidden = running
        cancelButton.isHidden = !running
        urlField.isEnabled = !running
        qualityPopup.isEnabled = !running
        let option = QualityOption.allCases[qualityPopup.indexOfSelectedItem]
        formatPopup.isEnabled = !running && !option.isAudioOnly
        chooseButton.isEnabled = !running
        cookiesPopup.isEnabled = !running
        refreshCookiesButton.isEnabled = !running
        playlistCheckbox.isEnabled = !running
    }
}

// MARK: - Точка входа

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "О VideoGrabber",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Выйти",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Правка")
        func addEdit(_ title: String, _ action: Selector, _ key: String) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = [.command]
            editMenu.addItem(item)
        }
        addEdit("Вырезать", #selector(NSText.cut(_:)), "x")
        addEdit("Копировать", #selector(NSText.copy(_:)), "c")
        addEdit("Вставить", #selector(NSText.paste(_:)), "v")
        addEdit("Выделить всё", #selector(NSText.selectAll(_:)), "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Окно")
        windowMenu.addItem(withTitle: "Свернуть",
                           action: #selector(NSWindow.miniaturize(_:)),
                           keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Закрыть",
                           action: #selector(NSWindow.performClose(_:)),
                           keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "VideoGrabber"
        window.center()
        window.setFrameAutosaveName("VideoGrabberWindow")
        window.contentViewController = MainViewController()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
