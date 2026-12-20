import AVFoundation
import Foundation
import LyriaCore
import UniformTypeIdentifiers

struct AgentCommandResult: Sendable {
    var snapshot: TransportSnapshot
    var errorCode: String?
    var message: String?
    var notice: String?
}

final class PlaybackSessionCache: @unchecked Sendable {
    private let lock = NSLock()
    private var session = PlaybackSession.empty
    private let persist: @Sendable (PlaybackSession) -> Void

    init(persist: @escaping @Sendable (PlaybackSession) -> Void) {
        self.persist = persist
    }

    func update(_ session: PlaybackSession, write: Bool) {
        lock.lock()
        self.session = session
        lock.unlock()
        if write { persist(session) }
    }

    func flush() {
        lock.lock()
        let session = self.session
        lock.unlock()
        persist(session)
    }
}

/// Serial playback writer. Views enqueue work here and only read `TransportState`.
actor PlaybackEngine {
    nonisolated let events: AsyncStream<EngineEvent>
    /// System Control Center / menu-bar Now Playing. Safe to `clear()` from terminate.
    nonisolated let systemNowPlaying = NowPlayingRemote()
    private let continuation: AsyncStream<EngineEvent>.Continuation
    private let host = PlayerHost()
    private var queue = PlaybackQueue()
    /// List the current playback was started from. In memory only, so nil after launch.
    private var playbackOrigin: String?
    private var rng = SystemRandomNumberGenerator()
    private var catalog: [String: ResolvedTrack] = [:]
    private var volume = VolumeSession()
    private var playing = false
    private var positionMs = 0
    private var durationMs = 0
    private var generation = 0
    private var ignoreClock = false
    private var flacPlayable = false
    private var audioPrepared = false
    private var remoteInstalled = false
    private var lastError: String?
    private var commandFailed = false
    private var commandNotice: String?
    private let persistPreferences: @Sendable (PlaybackPreferences) -> Void
    nonisolated let sessionCache: PlaybackSessionCache
    private var lastPositionPersist = Date.distantPast
    private var volumeRampTask: Task<Void, Never>?

    init(
        preferences: PlaybackPreferences = .default,
        persist: @escaping @Sendable (PlaybackPreferences) -> Void = { _ in },
        persistSession: @escaping @Sendable (PlaybackSession) -> Void = { _ in }
    ) {
        var continuation: AsyncStream<EngineEvent>.Continuation!
        let stream = AsyncStream<EngineEvent>(bufferingPolicy: .bufferingNewest(16)) { continuation = $0 }
        events = stream
        self.continuation = continuation
        self.persistPreferences = persist
        self.sessionCache = PlaybackSessionCache(persist: persistSession)
        queue = PlaybackQueue(shuffle: preferences.shuffle, repeatMode: preferences.repeatMode)
        volume = VolumeSession(level: preferences.volume, speakerMemory: preferences.speakerMemory)
        let level = volume.level
        host.install(owner: self)
        host.player.volume = Float(level)
    }

    private func writePreferences() {
        persistPreferences(
            PlaybackPreferences(
                shuffle: queue.shuffle,
                repeatMode: queue.repeatMode,
                volume: volume.level,
                speakerMemory: volume.speakerMemory
            )
        )
    }

    private func touchSession(write: Bool) {
        sessionCache.update(PlaybackSession(queue: queue, positionMs: positionMs), write: write)
        if write {
            lastPositionPersist = Date()
        }
    }

    /// Rebuild the queue without starting playback. Unplayable current stays put.
    func restore(_ session: PlaybackSession, tracks: [ResolvedTrack], shuffle: Bool, repeatMode: RepeatMode) async {
        remember(tracks)
        prepareAudio()
        let existing = Set(tracks.map(\.id))
        let adopted = session.adopted(existingIDs: existing, isPlayable: { self.blocker(forID: $0) == nil })
        queue = adopted.queue(shuffle: shuffle, repeatMode: repeatMode)
        playing = false
        lastError = nil
        guard let track = currentTrack() else {
            positionMs = 0
            durationMs = 0
            touchSession(write: true)
            publish()
            return
        }
        positionMs = adopted.positionMs
        durationMs = max(0, track.durationMs)
        if blocker(for: track) != nil {
            if durationMs > 0 {
                positionMs = min(positionMs, durationMs)
            }
            touchSession(write: true)
            publish()
            return
        }
        let token = nextGeneration()
        let loaded = await loadPaused(track, token: token, positionMs: adopted.positionMs)
        if !loaded {
            durationMs = max(0, track.durationMs)
            positionMs = durationMs > 0 ? min(adopted.positionMs, durationMs) : adopted.positionMs
            playing = false
        }
        touchSession(write: true)
        publish()
    }

    /// Shared play path: try the current item, then skip forward (wrapping) until something starts.
    func beginPlayback() async {
        prepareAudio()
        var rejected: Set<QueueItem> = []
        var skippedTotal = 0
        func isCandidate(_ item: QueueItem) -> Bool {
            if rejected.contains(item) { return false }
            return itemPlayable(item)
        }
        while true {
            switch PlaybackQueueRules.startPlayback(queue: queue, isPlayable: isCandidate) {
            case .stop(let next):
                queue = next
                host.player.pause()
                playing = false
                touchSession(write: true)
                publish()
                return
            case .play(let next, let skipped):
                queue = next
                skippedTotal += skipped
                guard let track = currentTrack() else {
                    host.player.pause()
                    playing = false
                    touchSession(write: true)
                    publish()
                    return
                }
                let token = nextGeneration()
                if await start(track, token: token) {
                    if skippedTotal > 0 {
                        announce(PlaybackCopy.skipped(skippedTotal))
                    }
                    touchSession(write: true)
                    publish()
                    return
                }
                if let current = queue.current {
                    rejected.insert(current)
                }
            }
        }
    }

    func play(list: [ResolvedTrack], startID: String, intent: RowPlayIntent, origin: String?) async {
        prepareAudio()
        remember(list)
        let block = list.first { $0.id == startID }.flatMap { blocker(for: $0) }
        switch PlaybackQueueRules.plan(
            intent: intent,
            trackID: startID,
            list: list.map(\.id),
            listOrigin: origin,
            currentID: comparisonCurrentID,
            block: block,
            shuffle: queue.shuffle,
            repeatMode: queue.repeatMode,
            rng: &rng
        ) {
        case .refuse(let reason):
            refuse(reason)
        case .toggle:
            await applyPlayPause(restartAtEnd: false)
        case .restart:
            await restartCurrent()
        case .replace(let proposed):
            playbackOrigin = origin
            await commitAndPlay(proposed, tracks: list)
        }
    }

    func playAll(_ list: [ResolvedTrack], origin: String?) async {
        prepareAudio()
        remember(list)
        guard let result = PlaybackQueueRules.playAll(
            ids: list.map(\.id),
            isPlayable: { self.blocker(forID: $0) == nil },
            shuffle: queue.shuffle,
            repeatMode: queue.repeatMode,
            rng: &rng
        ) else {
            announce(PlaybackCopy.nothingPlayable)
            return
        }
        playbackOrigin = origin
        guard await commitAndPlay(result.queue, tracks: list) else { return }
        if result.skipped > 0 {
            announce(PlaybackCopy.skipped(result.skipped))
        }
    }

    func playShuffled(_ list: [ResolvedTrack], origin: String?) async {
        prepareAudio()
        remember(list)
        guard let result = PlaybackQueueRules.playShuffled(
            ids: list.map(\.id),
            isPlayable: { self.blocker(forID: $0) == nil },
            repeatMode: queue.repeatMode,
            rng: &rng
        ) else {
            announce(PlaybackCopy.nothingPlayable)
            return
        }
        playbackOrigin = origin
        guard await commitAndPlay(result.queue, tracks: list) else { return }
        if result.skipped > 0 {
            announce(PlaybackCopy.skipped(result.skipped))
        }
    }

    func playNext(_ list: [ResolvedTrack]) async {
        remember(list)
        queue = PlaybackQueueRules.playNext(ids: list.map(\.id), queue: queue)
        touchSession(write: true)
        publish()
    }

    func enqueue(_ list: [ResolvedTrack]) async {
        remember(list)
        let result = PlaybackQueueRules.enqueue(ids: list.map(\.id), queue: queue)
        if result.alreadyAllPresent {
            announce(PlaybackCopy.alreadyQueued)
            return
        }
        queue = result.queue
        touchSession(write: true)
        publish()
        emit(.showQueue)
    }

    /// Library id. Does not check whether the file can play; a missing row still joins the queue.
    func agentQueueAdd(track: ResolvedTrack, item: QueueItem, position: QueueAddPosition) async -> AgentCommandResult {
        beginCommand()
        insert(track, item: item, position: position)
        return finishCommand()
    }

    /// File URI. The same playability check as `play(uri:)` runs before the queue changes.
    func agentQueueAdd(uri: URL, position: QueueAddPosition) async -> AgentCommandResult {
        beginCommand()
        prepareAudio()
        let track = oneShotTrack(uri)
        if let block = blocker(for: track) {
            refuse(block)
            return finishCommand()
        }
        insert(track, item: .oneShot(uri.absoluteString), position: position)
        return finishCommand()
    }

    func agentQueueClear() async -> AgentCommandResult {
        beginCommand()
        clearQueue()
        return finishCommand()
    }

    /// Stops playback, unloads the current item, and empties both queue orders.
    /// Shuffle and repeat stay. Does not toggle the queue panel.
    func clearQueue() {
        playbackOrigin = nil
        playing = false
        _ = nextGeneration()
        host.unloadCurrentItem()
        queue = PlaybackQueueRules.cleared(queue)
        positionMs = 0
        durationMs = 0
        lastError = nil
        touchSession(write: true)
        publish()
    }

    func playQueueIndex(_ index: Int) async {
        guard queue.items.indices.contains(index) else { return }
        queue.currentIndex = index
        await beginPlayback()
    }

    func toggleTransport() async {
        await applyPlayPause(restartAtEnd: true)
    }

    /// System Now Playing / headset play. No-op when already playing or no current item.
    func remotePlay() async {
        guard queue.current != nil, !playing else { return }
        await applyPlayPause(restartAtEnd: true)
    }

    /// System Now Playing / headset pause.
    func remotePause() async {
        guard playing else { return }
        host.player.pause()
        playing = false
        touchSession(write: true)
        publish()
    }

    func next() async {
        await step(PlaybackQueueRules.next(queue: queue, isPlayable: itemPlayable, rng: &rng))
    }

    func previous() async {
        await step(PlaybackQueueRules.previous(queue: queue, positionMs: positionMs, isPlayable: itemPlayable))
    }

    func toggleShuffle() {
        queue = PlaybackQueueRules.toggleShuffle(queue: queue, rng: &rng)
        writePreferences()
        touchSession(write: true)
        publish()
    }

    func toggleRepeat() {
        queue = PlaybackQueueRules.toggleRepeat(queue: queue)
        writePreferences()
        publish()
    }

    func seek(by deltaMs: Int) async {
        guard queue.current != nil else { return }
        await seek(to: positionMs + deltaMs)
    }

    func seek(to ms: Int) async {
        guard queue.current != nil else { return }
        let upper = max(durationMs, 0)
        let clamped = min(max(0, ms), upper)
        positionMs = clamped
        ignoreClock = true
        publish()
        let time = CMTime(seconds: Double(clamped) / 1000, preferredTimescale: 600)
        await host.seek(to: time)
        ignoreClock = false
        touchSession(write: true)
        publish()
    }

    func setVolume(_ value: Double) async {
        volume.setSlider(value)
        applyPlaybackVolume(ramp: false)
        writePreferences()
        continuation.yield(.volume(volume.level))
    }

    func toggleSpeaker() async {
        volume.toggleSpeaker()
        applyPlaybackVolume(ramp: false)
        writePreferences()
        continuation.yield(.volume(volume.level))
    }

    func updateLoudness(trackID: String, integratedLUFS: Double?) {
        let previous = catalog[trackID]?.integratedLUFS
        catalog[trackID]?.integratedLUFS = integratedLUFS
        if currentTrack()?.id == trackID, previous != integratedLUFS {
            applyPlaybackVolume(ramp: previous == nil && integratedLUFS != nil)
        }
    }

    func syncLoudness(from tracks: [Track]) {
        var currentChanged = false
        var ramp = false
        let currentID = currentTrack()?.id
        for track in tracks {
            guard catalog[track.id] != nil else { continue }
            let previous = catalog[track.id]?.integratedLUFS
            catalog[track.id]?.integratedLUFS = track.integratedLUFS
            if track.id == currentID, previous != track.integratedLUFS {
                currentChanged = true
                ramp = previous == nil && track.integratedLUFS != nil
            }
        }
        if currentChanged {
            applyPlaybackVolume(ramp: ramp)
        }
    }

    func removeFromQueue(_ ids: Set<String>) async {
        switch PlaybackQueueRules.remove(ids: ids, from: queue, isPlayable: itemPlayable) {
        case .kept(let next):
            queue = next
            touchSession(write: true)
            publish()
        case .stopped(let next):
            queue = next
            host.player.pause()
            playing = false
            positionMs = 0
            durationMs = 0
            touchSession(write: true)
            publish()
        case .play(let next, _):
            queue = next
            await beginPlayback()
        }
    }

    /// Later MCP/one-shot entry. No Open Panel in this slice.
    func play(uri: URL) async {
        prepareAudio()
        let track = oneShotTrack(uri)
        if let block = blocker(for: track) {
            refuse(block)
            return
        }
        catalog[track.id] = track
        let proposed = PlaybackQueue(
            items: [.oneShot(uri.absoluteString)],
            currentIndex: 0,
            shuffle: queue.shuffle,
            repeatMode: queue.repeatMode
        )
        queue = proposed
        await beginPlayback()
    }

    func agentSnapshot() -> TransportSnapshot {
        makeSnapshot()
    }

    func agentResume() async -> AgentCommandResult {
        switch AgentContract.resumePlan(
            hasCurrent: queue.current != nil,
            playing: playing,
            positionMs: positionMs,
            durationMs: durationMs
        ) {
        case .notReady:
            return notReadyResult()
        case .stay:
            return AgentCommandResult(snapshot: makeSnapshot(), errorCode: nil, message: nil, notice: nil)
        case .resume, .restartFromEnd:
            beginCommand()
            await applyPlayPause(restartAtEnd: true)
            return finishCommand()
        }
    }

    func agentPause() async -> AgentCommandResult {
        if playing {
            host.player.pause()
            playing = false
            touchSession(write: true)
            publish()
        }
        return AgentCommandResult(snapshot: makeSnapshot(), errorCode: nil, message: nil, notice: nil)
    }

    func agentToggle() async -> AgentCommandResult {
        guard queue.current != nil else { return notReadyResult() }
        beginCommand()
        await toggleTransport()
        return finishCommand()
    }

    /// Same as the row's Play command: the queue becomes the library table, starting at `startID`.
    func agentPlay(list: [ResolvedTrack], startID: String) async -> AgentCommandResult {
        beginCommand()
        await play(list: list, startID: startID, intent: .menuPlay, origin: PlaybackListOrigin.library)
        return finishCommand()
    }

    func agentPlay(uri: URL) async -> AgentCommandResult {
        beginCommand()
        await play(uri: uri)
        return finishCommand()
    }

    func agentNext() async -> AgentCommandResult {
        guard queue.current != nil else { return notReadyResult() }
        beginCommand()
        await next()
        return finishCommand()
    }

    func agentPrevious() async -> AgentCommandResult {
        guard queue.current != nil else { return notReadyResult() }
        beginCommand()
        await previous()
        return finishCommand()
    }

    func agentSeek(ms: Int) async -> AgentCommandResult {
        guard queue.current != nil else { return notReadyResult() }
        beginCommand()
        await seek(to: ms)
        return finishCommand()
    }

    func agentSetShuffle(_ enabled: Bool) async -> AgentCommandResult {
        let updated = PlaybackQueueRules.setShuffle(enabled: enabled, queue: queue, rng: &rng)
        if updated != queue {
            queue = updated
            writePreferences()
            touchSession(write: true)
            publish()
        }
        return AgentCommandResult(snapshot: makeSnapshot(), errorCode: nil, message: nil, notice: nil)
    }

    func agentSetRepeat(_ mode: RepeatMode) async -> AgentCommandResult {
        let updated = PlaybackQueueRules.setRepeat(mode: mode, queue: queue)
        if updated != queue {
            queue = updated
            writePreferences()
            publish()
        }
        return AgentCommandResult(snapshot: makeSnapshot(), errorCode: nil, message: nil, notice: nil)
    }

    func noteClock(_ ms: Int) {
        guard playing, !ignoreClock else { return }
        positionMs = max(0, ms)
        continuation.yield(.position(positionMs))
        systemNowPlaying.tickElapsed(
            hasCurrent: queue.current != nil,
            playing: playing,
            positionMs: positionMs,
            durationMs: durationMs
        )
        if Date().timeIntervalSince(lastPositionPersist) >= 2 {
            touchSession(write: true)
        } else {
            touchSession(write: false)
        }
    }

    func noteEnded(token: Int) async {
        guard token == generation else { return }
        playing = false
        let move = PlaybackQueueRules.naturalEnd(queue: queue, isPlayable: itemPlayable, rng: &rng)
        switch move {
        case .start, .restart:
            await step(move)
        case .pauseAtEnd, .stay, .none:
            host.player.pause()
            if durationMs > 0 { positionMs = durationMs }
            touchSession(write: true)
            publish()
        }
    }

    func noteFailedMidPlay(token: Int) async {
        guard token == generation else { return }
        host.player.pause()
        playing = false
        announce(PlaybackCopy.failed)
        lastError = PlaybackErrorCode.failed
        await step(PlaybackQueueRules.advanceAfterFailure(queue: queue, isPlayable: itemPlayable))
        publish()
    }

    /// Adopts `proposed`, then starts playback through the shared skip path.
    private func commitAndPlay(_ proposed: PlaybackQueue, tracks: [ResolvedTrack]) async -> Bool {
        remember(tracks)
        queue = proposed
        await beginPlayback()
        return playing
    }

    private func step(_ move: PlaybackMove) async {
        guard queue.current != nil else { return }
        switch move {
        case .none:
            return
        case .restart:
            await restartCurrent()
        case .stay(let fullCircle):
            if fullCircle { announce(PlaybackCopy.nothingMore) }
        case .pauseAtEnd:
            host.player.pause()
            playing = false
            if durationMs > 0 { positionMs = durationMs }
            touchSession(write: true)
            publish()
        case .start(let nextQueue, let skipped):
            guard let index = nextQueue.currentIndex else { return }
            let previous = queue
            queue = nextQueue
            guard let track = currentTrack(at: index) else {
                queue = previous
                publish()
                return
            }
            let token = nextGeneration()
            guard await start(track, token: token) else {
                queue = previous
                if host.player.currentItem == nil { playing = false }
                publish()
                return
            }
            touchSession(write: true)
            publish()
            if skipped > 0 { announce(PlaybackCopy.skipped(skipped)) }
        }
    }

    private func restartCurrent() async {
        guard currentTrack() != nil else { return }
        await beginPlayback()
    }

    private func applyPlayPause(restartAtEnd: Bool) async {
        let plan = PlaybackQueueRules.playPause(
            hasCurrent: queue.current != nil,
            playing: playing,
            positionMs: positionMs,
            durationMs: durationMs
        )
        switch plan {
        case .noop:
            return
        case .pause:
            host.player.pause()
            playing = false
            touchSession(write: true)
            publish()
        case .resume:
            if canResumeCurrent {
                host.player.play()
                playing = true
                touchSession(write: true)
                publish()
            } else {
                await beginPlayback()
            }
        case .restartFromEnd:
            if canResumeCurrent {
                if restartAtEnd {
                    await seek(to: 0)
                }
                host.player.play()
                playing = true
                touchSession(write: true)
                publish()
            } else {
                await beginPlayback()
            }
        }
    }

    private var canResumeCurrent: Bool {
        guard let track = currentTrack(), blocker(for: track) == nil else { return false }
        guard let item = host.player.currentItem, item.status != .failed else { return false }
        return true
    }

    private func start(_ track: ResolvedTrack, token: Int) async -> Bool {
        switch await prepareCurrentItem(track, token: token) {
        case .blocked(let block):
            refuse(block)
            return false
        case .rejected(let owns, let unsupported):
            if owns {
                refuse(unsupported ? .unsupportedFormat : .failed)
            }
            return false
        case .ready(let item):
            durationMs = measuredDurationMs(item, fallback: 0)
            positionMs = 0
            applyPlaybackVolume(for: track, ramp: false)
            host.player.play()
            playing = true
            lastError = nil
            return true
        }
    }

    private func loadPaused(_ track: ResolvedTrack, token: Int, positionMs saved: Int) async -> Bool {
        switch await prepareCurrentItem(track, token: token) {
        case .blocked(let block):
            lastError = PlaybackErrorCode.code(for: block)
            return false
        case .rejected(let owns, let unsupported):
            if owns {
                lastError = PlaybackErrorCode.code(for: unsupported ? .unsupportedFormat : .failed)
            }
            return false
        case .ready(let item):
            durationMs = measuredDurationMs(item, fallback: max(0, track.durationMs))
            positionMs = durationMs > 0 ? min(max(0, saved), durationMs) : max(0, saved)
            applyPlaybackVolume(for: track, ramp: false)
            host.player.pause()
            playing = false
            lastError = nil
            if durationMs > 0, positionMs > 0 {
                ignoreClock = true
                let time = CMTime(seconds: Double(positionMs) / 1000, preferredTimescale: 600)
                await host.seek(to: time)
                ignoreClock = false
            }
            return true
        }
    }

    private enum PreparedItem {
        case blocked(PlaybackBlock)
        case ready(AVPlayerItem)
        case rejected(owns: Bool, unsupported: Bool)
    }

    /// Installs the current item when this token still owns the generation. Blocked and rejected paths stay with the caller: play announces, restore only records the error.
    private func prepareCurrentItem(_ track: ResolvedTrack, token: Int) async -> PreparedItem {
        if let block = blocker(for: track) {
            return .blocked(block)
        }
        let item = AVPlayerItem(url: URL(fileURLWithPath: track.path))
        host.player.replaceCurrentItem(with: item)
        let ready = await host.waitUntilReady(item)
        let owns = token == generation
        guard owns, ready else {
            if host.player.currentItem === item {
                host.player.replaceCurrentItem(with: nil)
            }
            let unsupported = item.status == .failed && Self.isUnsupportedFormat(item.error)
            return .rejected(owns: owns, unsupported: unsupported)
        }
        host.observeEnd(of: item, owner: self, token: token)
        return .ready(item)
    }

    private func measuredDurationMs(_ item: AVPlayerItem, fallback: Int) -> Int {
        let seconds = item.duration.seconds
        guard seconds.isFinite, seconds > 0 else { return fallback }
        return Int((seconds * 1000).rounded())
    }

    private func prepareAudio() {
        if !remoteInstalled {
            remoteInstalled = true
            systemNowPlaying.install(engine: self)
        }
        guard !audioPrepared else { return }
        audioPrepared = true
        if let flac = UTType(filenameExtension: "flac") {
            let flacType = AVFileType(flac.identifier)
            flacPlayable = AVURLAsset.audiovisualTypes().contains(flacType)
        }
    }

    private func nextGeneration() -> Int {
        generation += 1
        return generation
    }

    private func oneShotTrack(_ uri: URL) -> ResolvedTrack {
        ResolvedTrack(
            id: uri.absoluteString,
            path: uri.path,
            missing: false,
            title: uri.lastPathComponent,
            artist: "",
            album: "",
            artworkPath: nil
        )
    }

    /// `end` opens the queue only when something new was appended. An item already queued toasts and leaves the session alone.
    private func insert(_ track: ResolvedTrack, item: QueueItem, position: QueueAddPosition) {
        remember([track])
        switch position {
        case .next:
            queue = PlaybackQueueRules.playNext(items: [item], queue: queue)
            touchSession(write: true)
            publish()
        case .end:
            let result = PlaybackQueueRules.enqueue(items: [item], queue: queue)
            if result.alreadyAllPresent {
                announce(PlaybackCopy.alreadyQueued)
                return
            }
            queue = result.queue
            touchSession(write: true)
            publish()
            emit(.showQueue)
        }
    }

    private func remember(_ tracks: [ResolvedTrack]) {
        for track in tracks {
            catalog[track.id] = track
        }
    }

    private func blocker(for track: ResolvedTrack) -> PlaybackBlock? {
        TrackPlayability.assess(
            missing: track.missing,
            path: track.path,
            fileExists: FileManager.default.fileExists(atPath: track.path),
            ubiquitousNotDownloaded: Self.ubiquitousNotDownloaded(track.path),
            flacPlayable: flacPlayable
        )
    }

    private func blocker(forID id: String) -> PlaybackBlock? {
        guard let track = catalog[id] else { return .missingFile }
        return blocker(for: track)
    }

    private func itemPlayable(_ item: QueueItem) -> Bool {
        guard let id = item.trackID else { return true }
        return blocker(forID: id) == nil
    }

    private func playbackVolume(for track: ResolvedTrack? = nil) -> Float {
        let lufs = (track ?? currentTrack())?.integratedLUFS
        return Float(Loudness.effectiveVolume(slider: volume.level, integratedLUFS: lufs))
    }

    private func applyPlaybackVolume(for track: ResolvedTrack? = nil, ramp: Bool) {
        volumeRampTask?.cancel()
        volumeRampTask = nil
        let target = playbackVolume(for: track)
        if !ramp {
            host.player.volume = target
            return
        }
        let start = host.player.volume
        if abs(start - target) < 0.0005 {
            host.player.volume = target
            return
        }
        volumeRampTask = Task { [start, target] in
            let steps = 15
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: 20_000_000)
                if Task.isCancelled { return }
                let t = Float(step) / Float(steps)
                self.host.player.volume = start + (target - start) * t
            }
        }
    }

    private func currentTrack() -> ResolvedTrack? {
        currentTrack(at: queue.currentIndex)
    }

    private func currentTrack(at index: Int?) -> ResolvedTrack? {
        guard let index, let item = queue.items[safe: index] else { return nil }
        switch item {
        case .track(let id):
            return catalog[id]
        case .oneShot(let uri):
            return catalog[uri]
        }
    }

    private func refuse(_ block: PlaybackBlock) {
        lastError = PlaybackErrorCode.code(for: block)
        commandFailed = true
        announce(PlaybackCopy.message(for: block))
        publish()
    }

    private func announce(_ message: String) {
        commandNotice = message
        emit(.toast(message))
    }

    private func beginCommand() {
        commandFailed = false
        commandNotice = nil
    }

    private func notReadyResult() -> AgentCommandResult {
        AgentCommandResult(
            snapshot: makeSnapshot(),
            errorCode: PlaybackErrorCode.notReady,
            message: AgentCopy.notReady,
            notice: nil
        )
    }

    private func finishCommand() -> AgentCommandResult {
        let snapshot = makeSnapshot()
        if commandFailed {
            return AgentCommandResult(
                snapshot: snapshot,
                errorCode: lastError ?? PlaybackErrorCode.failed,
                message: commandNotice ?? PlaybackCopy.failed,
                notice: nil
            )
        }
        return AgentCommandResult(snapshot: snapshot, errorCode: nil, message: nil, notice: commandNotice)
    }

    private func publish() {
        let snapshot = makeSnapshot()
        continuation.yield(.state(snapshot))
        systemNowPlaying.apply(snapshot)
    }

    /// Comparison id `playbackOrigin+trackID` of the current library track.
    private var comparisonCurrentID: String? {
        guard case .track(let id) = queue.current else { return nil }
        return PlaybackListOrigin.comparisonID(origin: playbackOrigin, trackID: id)
    }

    /// The origin list no longer exists, so no list shows the playing mark.
    func clearPlaybackOrigin(_ origin: String) {
        guard playbackOrigin == origin else { return }
        playbackOrigin = nil
        publish()
    }

    private func makeSnapshot() -> TransportSnapshot {
        let current = currentTrack()
        let currentTrackID: String? = {
            if case .track(let id) = queue.current { return id }
            return nil
        }()
        let rows = queue.items.map { item -> QueueRowSnapshot in
            if let id = item.trackID, let track = catalog[id] {
                return QueueRowSnapshot(item: item, title: track.title, artist: track.artist, missing: track.missing || blocker(for: track) == .missingFile)
            }
            if case .oneShot(let uri) = item {
                return QueueRowSnapshot(item: item, title: URL(string: uri)?.lastPathComponent ?? uri, artist: "", missing: false)
            }
            return QueueRowSnapshot(item: item, title: "文件缺失", artist: "", missing: true)
        }
        return TransportSnapshot(
            currentTrackID: currentTrackID,
            currentID: PlaybackListOrigin.comparisonID(origin: playbackOrigin, trackID: currentTrackID),
            title: current?.title ?? "",
            artist: current?.artist ?? "",
            album: current?.album ?? "",
            artworkPath: current?.artworkPath,
            hasCurrent: current != nil && queue.current != nil,
            playing: playing,
            positionMs: positionMs,
            durationMs: durationMs,
            volume: volume.level,
            queueCount: queue.items.count,
            currentIndex: queue.currentIndex,
            rows: rows,
            shuffle: queue.shuffle,
            repeatMode: queue.repeatMode,
            lastError: lastError
        )
    }

    private func emit(_ event: EngineEvent) {
        continuation.yield(event)
    }

    /// Format failures only. Permission and I/O errors stay `.failed`.
    private static func isUnsupportedFormat(_ error: Error?) -> Bool {
        guard let error = error as NSError? else { return false }
        if error.domain == AVFoundationErrorDomain {
            switch AVError.Code(rawValue: error.code) {
            case .fileFormatNotRecognized, .decoderNotFound, .undecodableMediaData:
                return true
            default:
                break
            }
        }
        if error.domain == NSOSStatusErrorDomain {
            switch error.code {
            case 1_954_115_647, 1_718_449_215:
                return true
            default:
                break
            }
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error {
            return isUnsupportedFormat(underlying)
        }
        return false
    }

    private static func ubiquitousNotDownloaded(_ path: String) -> Bool {
        guard !path.isEmpty else { return false }
        let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
        ])
        guard values?.isUbiquitousItem == true else { return false }
        return values?.ubiquitousItemDownloadingStatus == .notDownloaded
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private final class PlayerHost: @unchecked Sendable {
    let player: AVPlayer = {
        let player = AVPlayer()
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        return player
    }()
    private var timeToken: Any?
    private var endToken: NSObjectProtocol?
    private var failToken: NSObjectProtocol?

    deinit {
        if let timeToken { player.removeTimeObserver(timeToken) }
        if let endToken { NotificationCenter.default.removeObserver(endToken) }
        if let failToken { NotificationCenter.default.removeObserver(failToken) }
    }

    func unloadCurrentItem() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let endToken {
            NotificationCenter.default.removeObserver(endToken)
            self.endToken = nil
        }
        if let failToken {
            NotificationCenter.default.removeObserver(failToken)
            self.failToken = nil
        }
    }

    func install(owner: PlaybackEngine) {
        if let timeToken {
            player.removeTimeObserver(timeToken)
            self.timeToken = nil
        }
        let interval = CMTime(seconds: 0.3, preferredTimescale: 600)
        timeToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak owner] time in
            guard let owner else { return }
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            let ms = Int((seconds * 1000).rounded())
            Task { await owner.noteClock(ms) }
        }
    }

    func observeEnd(of item: AVPlayerItem, owner: PlaybackEngine, token: Int) {
        if let endToken { NotificationCenter.default.removeObserver(endToken) }
        if let failToken { NotificationCenter.default.removeObserver(failToken) }
        endToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak owner] _ in
            guard let owner else { return }
            Task { await owner.noteEnded(token: token) }
        }
        failToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak owner] _ in
            guard let owner else { return }
            Task { await owner.noteFailedMidPlay(token: token) }
        }
    }

    func seek(to time: CMTime) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                continuation.resume()
            }
        }
    }

    func waitUntilReady(_ item: AVPlayerItem) async -> Bool {
        if item.status == .readyToPlay { return true }
        if item.status == .failed { return false }
        let box = ReadyBox()
        return await withCheckedContinuation { continuation in
            box.start(item: item, continuation: continuation)
        }
    }
}

private final class ReadyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var observation: NSKeyValueObservation?

    func start(item: AVPlayerItem, continuation: CheckedContinuation<Bool, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
        observation = item.observe(\.status) { [weak self] item, _ in
            switch item.status {
            case .readyToPlay: self?.finish(true)
            case .failed: self?.finish(false)
            default: break
            }
        }
        switch item.status {
        case .readyToPlay: finish(true)
        case .failed: finish(false)
        default: break
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            self?.finish(false)
        }
    }

    private func finish(_ value: Bool) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        guard let continuation else { return }
        observation?.invalidate()
        observation = nil
        continuation.resume(returning: value)
    }
}
