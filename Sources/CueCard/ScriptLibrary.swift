import AppKit
import CueCore
import UniformTypeIdentifiers

/// 대본 폴더(~/Movies/CueCard)와 파일 고르는 창.
/// 폴더를 문서·바탕화면·다운로드 밖에 둔 까닭: 그 폴더들은 처음 읽을 때 macOS 가 허락을 묻는 창을 띄운다.
enum ScriptLibrary {
    /// 언어마다 다른 예시 대본의 파일 이름. Examples 폴더와 build.sh 의 이름과 같아야 한다.
    static func exampleName(_ lang: Lang) -> String {
        switch lang {
        case .ko: return "예시 대본.txt"
        case .en: return "Sample Script.txt"
        case .ja: return "サンプル台本.txt"
        case .zh: return "示例脚本.txt"
        }
    }

    /// 시험할 때는 CUECARD_LIBRARY=<폴더> 로 다른 폴더를 쓴다.
    static let folder: URL = {
        if let path = ProcessInfo.processInfo.environment["CUECARD_LIBRARY"], !path.isEmpty { return URL(fileURLWithPath: path, isDirectory: true) }
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies", isDirectory: true)
        return movies.appendingPathComponent("CueCard", isDirectory: true)
    }()

    /// 대본으로 여는 파일인가(.txt, .md).
    static func isScript(_ url: URL) -> Bool { ["txt", "md"].contains(url.pathExtension.lowercased()) }

    /// 폴더에 넣어 둔 예시 대본. 없으면 nil.
    static var example: URL? {
        // 지금 언어의 예시를 먼저 찾고, 없으면 다른 언어로 넣어 둔 것을 쓴다.
        ([L10n.lang] + Lang.allCases).map { folder.appendingPathComponent(exampleName($0)) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// 앱 묶음(Contents/Resources)에 든 예시 대본. 없으면 nil.
    /// 이름으로 찾아 주는 기능(Bundle.url)은 한글 파일 이름이 모아 쓴 꼴이면 못 찾는다. 그래서 경로로 직접 본다.
    private static var bundledExample: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent(exampleName(L10n.lang)),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// 폴더를 만들고, 대본이 하나도 없으면 앱에 든 예시 대본을 넣는다. 넣었으면 그 파일을 돌려준다.
    @MainActor @discardableResult static func prepare() -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        cache = nil
        guard files().isEmpty, let bundled = bundledExample else { return nil }
        let target = folder.appendingPathComponent(exampleName(L10n.lang))
        do { try fm.copyItem(at: bundled, to: target) } catch { return nil }
        cache = nil
        return target
    }

    /// 폴더의 .txt·.md 파일. 최근에 고친 것부터. 화면이 자주 물어도 디스크는 1초에 한 번만 읽는다.
    @MainActor static func files() -> [URL] {
        if let cache, Date().timeIntervalSince(cache.at) < 1 { return cache.list }
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let dated: [(url: URL, date: Date)] = all.compactMap { url in
            guard isScript(url), let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        let list = dated.sorted { $0.date != $1.date ? $0.date > $1.date : $0.url.lastPathComponent < $1.url.lastPathComponent }.map(\.url)
        cache = (Date(), list)
        return list
    }

    @MainActor private static var cache: (at: Date, list: [URL])?

    // MARK: 파일 고르는 창

    @MainActor private static weak var picker: NSOpenPanel?

    /// 파일 고르는 창을 녹화 숨김으로, 카드보다 위에 띄운다. 앱을 앞으로 가져오지 않고, 다른 일을 막지도 않는다.
    @MainActor static func pick(above card: NSWindow?, then open: @escaping @MainActor (URL) -> Void) {
        if let picker { picker.orderFrontRegardless(); return }
        let panel = NSOpenPanel()
        panel.sharingType = .none                               // 태어날 때 이미 숨김이지만 보이기 전에 한 번 더
        panel.level = NSWindow.Level(rawValue: (card?.level.rawValue ?? NSWindow.Level.statusBar.rawValue) + 1)
        panel.allowedContentTypes = [UTType.plainText] + [UTType(filenameExtension: "md")].compactMap { $0 }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = folder
        panel.message = tr("대본 파일(.txt, .md)을 고르세요")
        panel.prompt = tr("열기")
        panel.isRestorable = false
        picker = panel
        panel.begin { response in
            MainActor.assumeIsolated {
                if response == .OK, let url = panel.url { open(url) }
            }
        }
    }

    /// 잠그거나 숨기거나 끌 때 고르는 창이 남아 있지 않게 닫는다.
    @MainActor static func closePicker() {
        picker?.cancel(nil)
        picker = nil
    }
}
