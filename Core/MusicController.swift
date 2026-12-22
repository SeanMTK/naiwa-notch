import AppKit

enum MusicPlayer: String, CaseIterable {
    case apple = "com.apple.Music"
    case netease = "com.netease.163music"
    case qq = "com.tencent.QQMusicMac"

    var name: String {
        switch self {
        case .apple: return "Apple Music"
        case .netease: return tr("网易云音乐", "NetEase Music")
        case .qq: return tr("QQ 音乐", "QQ Music")
        }
    }

    var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
}

enum MusicAction: Equatable {
    case previous, toggle, next, shuffle, cycle, seek(Double)
}

struct MusicTrack {
    enum Loop: String { case off, all, one }
    let player: MusicPlayer
    let title: String
    var artist = ""
    var album = ""
    var playing: Bool
    var duration: Double = 0
    var elapsed: Double = 0
    var date = Date()
    var rate: Double = 1
    var shuffled = false
    var loop: Loop = .off
    var artwork: Data?
    var commands: Set<Int>?
    var preciseSeek = false

    func sameSong(as other: MusicTrack?) -> Bool {
        player == other?.player && title == other?.title && artist == other?.artist && album == other?.album
    }

    func position(at now: Date) -> Double {
        let value = elapsed + (playing ? max(0, now.timeIntervalSince(date)) * rate : 0)
        return min(max(0, value), duration > 0 ? duration : 864000)
    }

    func remoteCommand(_ action: MusicAction) -> Int? {
        let id: Int
        switch action {
        case .toggle:
            let explicit = playing ? 1 : 0
            if let commands {
                if commands.contains(explicit) { id = explicit }
                else if commands.contains(2) { id = 2 }
                else { return nil }
            } else {
                id = 2
            }
        case .previous: id = 5
        case .next: id = 4
        case .shuffle: return commands?.contains(6) == true ? 6 : nil
        case .cycle: return commands?.contains(7) == true ? 7 : nil
        case .seek: return nil
        }
        return commands?.contains(id) == false ? nil : id
    }

    func supports(_ action: MusicAction) -> Bool {
        if case .seek(let value) = action {
            return (player == .apple || preciseSeek) && duration > 0 && value >= 0 && value <= duration
                && value < Double(Int64.max) / 1_000_000
        }
        return player == .apple || remoteCommand(action) != nil
    }

    func applyingOptimistic(_ action: MusicAction, at now: Date = Date()) -> MusicTrack {
        var next = self
        switch action {
        case .toggle:
            next.elapsed = position(at: now)
            next.playing.toggle()
            next.date = now
            next.rate = next.playing ? 1 : 0
        case .seek(let seconds):
            next.elapsed = duration > 0 ? min(max(0, seconds), duration) : max(0, seconds)
            next.date = now
        case .shuffle:
            next.shuffled.toggle()
        case .cycle:
            next.loop = loop == .off ? .all : (loop == .all ? .one : .off)
        case .previous, .next:
            break
        }
        return next
    }

    static func selected(apple: MusicTrack?, remote: MusicTrack?) -> MusicTrack? {
        if remote?.playing == true || apple?.playing != true { return remote ?? apple }
        return apple
    }

    // Both the full stream envelopes and a fresh "get" use microseconds.
    static func remote(_ data: Data, now: Date = Date()) throws -> MusicTrack? {
        guard let object = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? [String: Any]
        else { return nil }
        let info = object["payload"] as? [String: Any] ?? object
        guard let player = ["bundleIdentifier", "parentApplicationBundleIdentifier"]
            .compactMap({ info[$0] as? String }).compactMap(MusicPlayer.init(rawValue:)).first,
              player != .apple, let title = info["title"] as? String, !title.isEmpty,
              let playing = info["playing"] as? Bool else { return nil }
        let rate = info["playbackRate"] as? Double ?? (playing ? 1 : 0)
        func seconds(_ key: String) -> Double { (info[key] as? Double ?? 0) / 1_000_000 }
        let stamp = info["elapsedTimeMicros"] is NSNumber ? seconds("timestampEpochMicros") : 0
        let timestamp = stamp > 0 ? Date(timeIntervalSince1970: stamp) : now
        let enabled = (info["supportedCommands"] as? [[String: Any]])?.filter { $0["enabled"] as? Bool == true }
        let supported = enabled.map { Set($0.compactMap { $0["id"] as? Int }) }
        let seek = enabled?.contains { row in
            let name = (row["name"] as? String ?? "").lowercased()
            return name.contains("changeplaybackposition") || name.contains("seektoplaybackposition")
        } == true
        let repeatMode = info["repeatMode"] as? Int
        let shuffleMode = info["shuffleMode"] as? Int ?? 1
        return MusicTrack(player: player, title: title, artist: info["artist"] as? String ?? "",
                          album: info["album"] as? String ?? "", playing: playing,
                          duration: max(0, seconds("durationMicros")), elapsed: seconds("elapsedTimeMicros"),
                          date: timestamp, rate: rate,
                          shuffled: shuffleMode > 1, loop: repeatMode == 2 ? .one : (repeatMode == 3 ? .all : .off),
                          artwork: (info["artworkData"] as? String).flatMap { Data(base64Encoded: $0) },
                          commands: supported, preciseSeek: seek)
    }
}

enum MusicError: Error { case denied, unavailable }

protocol MusicBridge: Sendable {
    func send(_ action: MusicAction, for track: MusicTrack) throws
}

// Called only on the controller's serial worker. Never interpolate track metadata into scripts.
final class AppleMusicBridge: MusicBridge, @unchecked Sendable {
    static let readScript = """
    if application "/System/Applications/Music.app" is not running then return {}
    with timeout of 3 seconds
        tell application "/System/Applications/Music.app"
            set playback to player state
            if playback is stopped then return {}
            set selectedSongRef to current track
            set modeName to "off"
            if song repeat is one then set modeName to "one"
            if song repeat is all then set modeName to "all"
            set pos to 0
            set songLength to 0
            try
                set pos to player position
                set songLength to duration of selectedSongRef
            end try
            return {name of selectedSongRef, artist of selectedSongRef, album of selectedSongRef, playback is playing, songLength, pos, shuffle enabled, modeName}
        end tell
    end timeout
    """
    static let artScript = """
    if application "/System/Applications/Music.app" is not running then return missing value
    with timeout of 3 seconds
        tell application "/System/Applications/Music.app" to return raw data of artwork 1 of current track
    end timeout
    """
    static func commandScript(_ action: MusicAction) -> String {
        let statement: String
        switch action {
        case .toggle: statement = "playpause"
        case .previous: statement = "previous track"
        case .next: statement = "next track"
        case .seek(let value): statement = "set player position to \(value)"
        case .shuffle: statement = "set shuffle enabled to (not (shuffle enabled))"
        case .cycle:
            statement = """
            if song repeat is off then
                set song repeat to all
            else if song repeat is all then
                set song repeat to one
            else
                set song repeat to off
            end if
            """
        }
        return """
        if application "/System/Applications/Music.app" is not running then error number -600
        with timeout of 3 seconds
            tell application "/System/Applications/Music.app"
                \(statement)
            end tell
        end timeout
        """
    }

    private var last: MusicTrack?
    private var artAttempt = Date.distantPast
    private func execute(_ source: String) throws -> NSAppleEventDescriptor {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error?[NSAppleScript.errorNumber] as? Int == -1743 { throw MusicError.denied }
        guard error == nil, let result else { throw MusicError.unavailable }
        return result
    }

    func read() throws -> MusicTrack? {
        let list = try execute(Self.readScript)
        guard list.numberOfItems == 8, let title = list.atIndex(1)?.stringValue, !title.isEmpty else {
            last = nil
            return nil
        }
        var track = MusicTrack(player: .apple, title: title, artist: list.atIndex(2)?.stringValue ?? "",
            album: list.atIndex(3)?.stringValue ?? "", playing: list.atIndex(4)?.booleanValue == true,
            duration: max(0, list.atIndex(5)?.doubleValue ?? 0), elapsed: list.atIndex(6)?.doubleValue ?? 0,
            shuffled: list.atIndex(7)?.booleanValue == true,
            loop: .init(rawValue: list.atIndex(8)?.stringValue ?? "") ?? .off)
        if track.sameSong(as: last) { track.artwork = last?.artwork }
        if track.artwork == nil && (!track.sameSong(as: last) || -artAttempt.timeIntervalSinceNow > 20) {
            artAttempt = Date()
            track.artwork = try? execute(Self.artScript).data
        }
        last = track
        return track
    }

    func send(_ action: MusicAction, for track: MusicTrack) throws {
        guard track.player == .apple, track.supports(action) else { throw MusicError.unavailable }
        if case .seek = action, !track.sameSong(as: try read()) { throw MusicError.unavailable }
        _ = try execute(Self.commandScript(action))
    }
}

struct RemoteMusicBridge: MusicBridge {
    private let paths: [String]

    init(bundle: Bundle = .main) {
        paths = [bundle.resourceURL!.appendingPathComponent("mediaremote-adapter.pl").path,
                 bundle.bundleURL.appendingPathComponent("Contents/Frameworks/MediaRemoteAdapter.framework").path]
    }

    private func launch(_ arguments: [String]) throws -> (Process, FileHandle) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = paths + arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        return (process, output.fileHandleForReading)
    }

    func listen(_ update: @escaping (MusicTrack?) -> Void, ended: @escaping () -> Void) throws -> Process {
        let (process, handle) = try launch(["stream", "--micros", "--no-diff", "--debounce=50"])
        DispatchQueue.global(qos: .utility).async {
            defer { DispatchQueue.main.async { ended() } }
            var buffer = Data()
            while let chunk = try? handle.read(upToCount: 65536), !chunk.isEmpty {
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    let track = try? MusicTrack.remote(buffer[..<end])
                    buffer.removeSubrange(...end)
                    DispatchQueue.main.async { update(track) }
                }
            }
        }
        return process
    }

    private func run(_ arguments: [String]) throws -> Data {
        let (process, handle) = try launch(arguments)
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: timeout)
        defer { timeout.cancel() }
        let data = try handle.readToEnd()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw MusicError.unavailable }
        return data ?? Data()
    }

    func readCurrent(includeArtwork: Bool = false) throws -> MusicTrack? {
        let args = includeArtwork ? ["get", "--micros"] : ["get", "--no-artwork", "--micros"]
        return try MusicTrack.remote(run(args))
    }

    func send(_ action: MusicAction, for track: MusicTrack) throws {
        guard track.player != .apple, track.supports(action) else { throw MusicError.unavailable }
        if case .seek(let seconds) = action {
            _ = try run(["seek", String(Int64((seconds * 1_000_000).rounded()))])
        } else if let command = track.remoteCommand(action) {
            _ = try run(["send", "--force", String(command)])
        } else {
            throw MusicError.unavailable
        }
    }
}

@MainActor
final class MusicController: NSObject {
    var onChange: ((MusicTrack?, String?) -> Void)?
    var visible = false {
        didSet {
            guard oldValue != visible, running else { return }
            refreshPlayers()
            if visible && (MusicPlayer.netease.running || MusicPlayer.qq.running) {
                syncRemoteNow()
            }
        }
    }

    private let worker = DispatchQueue(label: "room.music.appleEvents", qos: .userInitiated)
    private let apple = AppleMusicBridge()
    private let remote = RemoteMusicBridge()
    private var stream: Process?
    private var streamID = UUID()
    private var timer: Timer?
    private var remotePollTimer: Timer?
    private var hintTimer: Timer?
    private var appleTrack: MusicTrack?
    private var remoteTrack: MusicTrack?
    private var reading = false
    private var readAgain = false
    private var syncingRemote = false
    private var denied = false
    private var remoteFailed = false
    private var running = false
    private var registered = false
    private var requestedApple = false
    private var actionSeq: UInt64 = 0
    private var optimisticUntil: Date = .distantPast
    private var optimisticAction: MusicAction?
    private var current: MusicTrack? { MusicTrack.selected(apple: appleTrack, remote: remoteTrack) }
    private let connectedKey = "music.apple.connected"

    func start() {
        if !registered {
            registered = true
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appChanged), name: name, object: nil)
            }
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(appleChanged),
                name: .init("com.apple.Music.playerInfo"), object: nil)
        }
        running = true
        refreshPlayers()
    }

    func stop() {
        running = false
        timer?.invalidate()
        remotePollTimer?.invalidate()
        remotePollTimer = nil
        hintTimer?.invalidate()
        hintTimer = nil
        stopStream()
        appleTrack = nil
        publish()
    }

    @objc private func appChanged(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              MusicPlayer(rawValue: app.bundleIdentifier ?? "") != nil else { return }
        refreshPlayers()
    }

    @objc nonisolated private func appleChanged(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in self?.readApple() }
    }

    private func mergeRemote(_ incoming: MusicTrack?) -> MusicTrack? {
        guard var incoming else { return nil }
        if let existing = remoteTrack, incoming.sameSong(as: existing) {
            if incoming.artwork == nil { incoming.artwork = existing.artwork }
            if incoming.commands == nil {
                incoming.commands = existing.commands
                incoming.preciseSeek = existing.preciseSeek
            }
        }
        return incoming
    }

    private func handleStreamTrack(_ incoming: MusicTrack?) {
        let now = Date()
        if now < optimisticUntil, let pending = optimisticAction, let expected = remoteTrack {
            guard let incoming, incoming.sameSong(as: expected) else {
                // Song switched or player cleared — accept immediately.
                optimisticUntil = .distantPast
                optimisticAction = nil
                remoteTrack = mergeRemote(incoming)
                publish()
                return
            }
            switch pending {
            case .toggle:
                if incoming.playing == expected.playing {
                    optimisticUntil = .distantPast
                    optimisticAction = nil
                    remoteTrack = mergeRemote(incoming)
                    publish()
                }
                return
            case .seek(let target):
                if abs(incoming.position(at: now) - target) <= 2.5 {
                    optimisticUntil = .distantPast
                    optimisticAction = nil
                    remoteTrack = mergeRemote(incoming)
                    publish()
                }
                return
            case .shuffle:
                if incoming.shuffled == expected.shuffled {
                    optimisticUntil = .distantPast
                    optimisticAction = nil
                    remoteTrack = mergeRemote(incoming)
                    publish()
                }
                return
            case .cycle:
                if incoming.loop == expected.loop {
                    optimisticUntil = .distantPast
                    optimisticAction = nil
                    remoteTrack = mergeRemote(incoming)
                    publish()
                }
                return
            case .previous, .next:
                break
            }
        }
        remoteTrack = mergeRemote(incoming)
        publish()
    }

    private func syncRemoteNow(expectedSeq: UInt64? = nil, forceArtwork: Bool = false) {
        guard running, !syncingRemote else { return }
        if expectedSeq == nil && Date() < optimisticUntil { return }
        syncingRemote = true
        let existing = remoteTrack
        worker.async { [remote] in
            var fetched = try? remote.readCurrent(includeArtwork: forceArtwork)
            if let track = fetched, !forceArtwork {
                let needsArt = !track.sameSong(as: existing) || existing?.artwork == nil
                if needsArt, let withArt = try? remote.readCurrent(includeArtwork: true), withArt.sameSong(as: track) {
                    fetched = withArt
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.syncingRemote = false
                guard self.running else { return }
                if let expectedSeq, expectedSeq != self.actionSeq { return }
                if expectedSeq == nil && Date() < self.optimisticUntil { return }
                self.optimisticUntil = .distantPast
                self.optimisticAction = nil
                if let fetched {
                    self.remoteTrack = self.mergeRemote(fetched)
                } else if self.remoteTrack?.player.running == false {
                    self.remoteTrack = nil
                }
                self.publish()
            }
        }
    }

    private func refreshPlayers() {
        guard running else { return }
        timer?.invalidate()
        remotePollTimer?.invalidate()
        remotePollTimer = nil
        let external = MusicPlayer.netease.running || MusicPlayer.qq.running
        if !external { stopStream() }
        else {
            if stream == nil {
                let id = streamID
                do {
                    stream = try remote.listen({ [weak self] track in
                        guard let self, self.streamID == id else { return }
                        self.handleStreamTrack(track)
                    }, ended: { [weak self] in
                        guard let self, self.streamID == id else { return }
                        self.stopStream()
                        self.remoteFailed = true
                        self.publish()
                    })
                    remoteFailed = false
                } catch { remoteFailed = true }
            } else if remoteTrack?.player.running == false {
                remoteTrack = nil
            }
            if visible {
                let poll = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.syncRemoteNow() }
                }
                poll.tolerance = 0.15
                RunLoop.main.add(poll, forMode: .common)
                remotePollTimer = poll
            }
        }

        if MusicPlayer.apple.running && (visible || requestedApple || UserDefaults.standard.bool(forKey: connectedKey)) {
            if visible { denied = false }
            readApple()
            let poll = Timer(timeInterval: visible ? 4 : 25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.readApple() }
            }
            poll.tolerance = visible ? 0.5 : 4
            RunLoop.main.add(poll, forMode: .common)
            timer = poll
        } else {
            appleTrack = nil
            denied = false
        }
        publish()
    }

    private func stopStream() {
        streamID = UUID()
        if stream?.isRunning == true { stream?.terminate() }
        stream = nil
        remoteTrack = nil
        remoteFailed = false
        optimisticUntil = .distantPast
        optimisticAction = nil
    }

    private func publish(_ message: String? = nil, autoClear: Bool = false) {
        hintTimer?.invalidate()
        hintTimer = nil
        var hint = message
        if current == nil && hint == nil {
            if denied { hint = tr("请在「隐私与安全性 → 自动化」允许奶蛙控制音乐", "Allow Naifrog to control Music in Privacy & Security → Automation") }
            else if remoteFailed { hint = tr("暂时无法读取系统播放信息，请重新打开音乐页", "Can't read playback. Reopen Music Controls.") }
        }
        onChange?(current, hint)
        if autoClear && hint != nil {
            let t = Timer(timeInterval: 3.0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.publish() }
            }
            RunLoop.main.add(t, forMode: .common)
            hintTimer = t
        }
    }

    private func readApple() {
        // First permission prompt belongs to the music page, never to app launch.
        guard running, !denied, MusicPlayer.apple.running,
              visible || requestedApple || UserDefaults.standard.bool(forKey: connectedKey) else { return }
        if reading { readAgain = true; return }
        requestedApple = false
        reading = true
        worker.async { [apple] in
            let result = Result { try apple.read() }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.reading = false
                guard self.running, MusicPlayer.apple.running else { return }
                switch result {
                case .success(let track):
                    if !UserDefaults.standard.bool(forKey: self.connectedKey) {
                        UserDefaults.standard.set(true, forKey: self.connectedKey)
                    }
                    self.appleTrack = track
                    self.publish()
                case .failure(let error):
                    self.appleTrack = nil
                    self.denied = error as? MusicError == .denied
                    self.publish(self.denied ? nil : tr("暂时无法读取 Apple Music", "Can't read Apple Music right now"))
                }
                if self.readAgain { self.readAgain = false; self.readApple() }
                if self.timer?.isValid != true && !self.denied && self.appleTrack != nil {
                    self.refreshPlayers()
                }
            }
        }
    }

    func send(_ action: MusicAction) {
        guard let track = current, track.supports(action) else { return }
        actionSeq &+= 1
        let seq = actionSeq
        let updated = track.applyingOptimistic(action)
        if track.player == .apple {
            appleTrack = updated
        } else {
            remoteTrack = updated
            switch action {
            case .toggle, .seek, .shuffle, .cycle:
                optimisticAction = action
                optimisticUntil = Date().addingTimeInterval(0.75)
            case .previous, .next:
                optimisticAction = nil
                optimisticUntil = .distantPast
            }
        }
        publish()

        let bridge: MusicBridge = track.player == .apple ? apple : remote
        worker.async { [remote] in
            let result = Result { try bridge.send(action, for: track) }
            if track.player == .apple {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.running else { return }
                    if case .failure = result {
                        self.publish(tr("操作未成功，已同步播放器状态", "Action failed. Playback status refreshed."), autoClear: true)
                    }
                    self.readApple()
                }
                return
            }
            if case .failure = result {
                let fresh = try? remote.readCurrent()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.running, seq == self.actionSeq else { return }
                    self.optimisticUntil = .distantPast
                    self.optimisticAction = nil
                    if let fresh { self.remoteTrack = self.mergeRemote(fresh) }
                    self.publish(tr("操作未响应，已同步播放器状态", "No response. Playback status refreshed."), autoClear: true)
                }
                return
            }
            if action == .previous || action == .next {
                for delay in [0.22, 0.60, 1.20] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.running, seq == self.actionSeq else { return }
                        if let current = self.remoteTrack, !current.sameSong(as: track), current.artwork != nil {
                            return
                        }
                        self.syncRemoteNow(expectedSeq: seq, forceArtwork: true)
                    }
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                    guard let self, self.running, seq == self.actionSeq else { return }
                    self.syncRemoteNow(expectedSeq: seq)
                }
            }
        }
    }

    func open(_ player: MusicPlayer) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.rawValue)
        else { publish(tr("未安装\(player.name)", "\(player.name) isn't installed")); return }
        if player == .apple {
            requestedApple = true
            denied = false
            readApple()
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { self?.publish(tr("无法打开\(player.name)", "Couldn't open \(player.name)")) }
        }
    }
}
