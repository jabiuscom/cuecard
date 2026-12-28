import Foundation

/// 대본 파일 하나를 지켜본다. 편집기마다 저장하는 방식이 달라도 놓치지 않는다
/// (새 파일로 바꿔치기, 그 자리에 덮어쓰기, 지웠다 다시 만들기).
/// 폴더를 지켜보면 바꿔치기가 보이고, 파일을 지켜보면 덮어쓰기가 보인다.
/// 신호가 오면 0.12초 모았다가 파일 정보(번호·크기·고친 시각)가 정말 달라졌을 때만 알린다.
final class ScriptWatcher: @unchecked Sendable {
    struct Signature: Equatable { let inode: UInt64; let size: Int64; let mtimeSec: Int; let mtimeNsec: Int }
    private let url: URL
    private let queue = DispatchQueue(label: "local.cuecard.script-watcher")
    private var dirSource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var poll: DispatchSourceTimer?
    private var pending: DispatchWorkItem?
    private var last: Signature?
    private var stopped = false
    private let debounce: TimeInterval
    /// 내용이 바뀌면 새 내용을, 파일이 사라지면 nil 을 준다. 지켜보는 쪽 줄(queue)에서 부르니 받는 쪽이 메인으로 옮긴다.
    private let onChange: @Sendable (Data?) -> Void

    init(url: URL, debounce: TimeInterval = 0.12, onChange: @escaping @Sendable (Data?) -> Void) {
        self.url = url.standardizedFileURL; self.debounce = debounce; self.onChange = onChange
    }

    func start() { queue.async { self.armDirectory(); self.armFile(); self.check(); self.armPoll() } }

    func stop() {
        queue.sync {
            stopped = true
            dirSource?.cancel(); fileSource?.cancel(); poll?.cancel(); pending?.cancel()
            dirSource = nil; fileSource = nil; poll = nil; pending = nil
        }
    }

    // MARK: 지켜보기

    /// 폴더. 파일을 새것으로 바꿔치기하는 저장이 여기서 보인다.
    private func armDirectory() {
        let fd = open(url.deletingLastPathComponent().path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: queue)
        source.setEventHandler { [weak self] in self?.schedule() }
        source.setCancelHandler { close(fd) }
        source.resume(); dirSource = source
    }

    /// 파일. 그 자리에 덮어쓰는 저장이 여기서 보인다.
    private func armFile() {
        fileSource?.cancel(); fileSource = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }                       // 아직 없으면 폴더 쪽이 알려 준다
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename, .revoke], queue: queue)
        source.setEventHandler { [weak self] in self?.schedule() }
        source.setCancelHandler { close(fd) }
        source.resume(); fileSource = source
    }

    /// 신호가 오지 않는 저장 장치를 위해 2초마다 직접 본다.
    private func armPoll() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in self?.check() }
        timer.resume(); poll = timer
    }

    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.check() }
        pending = work
        queue.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    private func signature() -> Signature? {
        var st = stat()
        guard stat(url.path, &st) == 0 else { return nil }
        return Signature(inode: UInt64(st.st_ino), size: Int64(st.st_size), mtimeSec: st.st_mtimespec.tv_sec, mtimeNsec: st.st_mtimespec.tv_nsec)
    }

    private func check() {
        guard !stopped else { return }
        let now = signature()
        guard now != last else { return }
        if now?.inode != last?.inode { armFile() }           // 예전 손잡이는 바뀌기 전 파일을 가리킨다
        guard now != nil else { last = nil; onChange(nil); return }
        // 읽지 못했으면 기억하지 않는다. 다음 차례(2초 뒤)에 다시 해 본다.
        guard let data = try? Data(contentsOf: url) else { return }
        last = now
        onChange(data)
    }
}
