import Foundation

/// 저장해 두는 값. 설정, 마지막 대본, 창 자리, 점검 기록이 여기에 있다.
enum Prefs {
    /// 시험할 때는 CUECARD_DEFAULTS=<이름> 으로 다른 저장소를 쓴다. 사용자의 진짜 설정을 건드리지 않기 위해서다.
    static let store: UserDefaults = {
        if let name = ProcessInfo.processInfo.environment["CUECARD_DEFAULTS"], !name.isEmpty, let other = UserDefaults(suiteName: name) { return other }
        return .standard
    }()

    enum Key: String {
        case fontSize, opacity, charsPerMinute, previewCount
        /// 고른 언어. 없으면 macOS 언어를 따른다.
        case language
        /// 마지막으로 연 대본.
        case scriptPath
        /// 창이 있던 모니터와, 그 모니터 왼쪽 위에서 잰 자리와 너비.
        case panelDisplay, panelX, panelTop, panelWidth
        /// 점검을 통과했을 때의 macOS·OBS·앱 판.
        case stampOS, stampOBS, stampApp
        /// 마지막 점검에서 녹화에 보였으면 true.
        case checkFailed
    }

    static func double(_ key: Key) -> Double? { (store.object(forKey: key.rawValue) as? NSNumber)?.doubleValue }
    static func int(_ key: Key) -> Int? { (store.object(forKey: key.rawValue) as? NSNumber)?.intValue }
    static func string(_ key: Key) -> String? { store.string(forKey: key.rawValue) }
    /// nil 을 넣으면 지운다.
    static func set(_ value: Any?, _ key: Key) {
        if let value { store.set(value, forKey: key.rawValue) } else { store.removeObject(forKey: key.rawValue) }
    }
}

// MARK: 작은 도구

extension Timer {
    /// 한 번만 울리는 타이머. 단추를 누르고 있거나 창을 끄는 중에도 울린다(.common).
    @MainActor static func after(_ seconds: TimeInterval, _ body: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: max(seconds, 0), repeats: false) { _ in MainActor.assumeIsolated { body() } }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}

/// 시험할 때만 쓰는 기록. CUECARD_LOG=<파일> 이 있을 때만 그 파일 끝에 한 줄씩 적는다.
enum DebugLog {
    private static let path: String? = {
        let p = ProcessInfo.processInfo.environment["CUECARD_LOG"]
        return (p?.isEmpty ?? true) ? nil : p
    }()
    static var on: Bool { path != nil }
    static func write(_ line: @autoclosure () -> String) {
        guard let path, let data = (line() + "\n").data(using: .utf8) else { return }
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}
