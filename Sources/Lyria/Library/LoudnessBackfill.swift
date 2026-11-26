import Foundation

/// One-at-a-time background LUFS measurement. The current track takes the single slot.
@MainActor
final class LoudnessBackfill {
    private let database: LibraryDatabase
    private let onMeasured: (String, Double?) -> Void
    private var preferredID: String?
    private var work: Task<Void, Never>?
    private var generation = 0
    private var inFlight: String?

    init(database: LibraryDatabase, onMeasured: @escaping (String, Double?) -> Void) {
        self.database = database
        self.onMeasured = onMeasured
    }

    func prefer(_ trackID: String?) {
        if preferredID == trackID { return }
        preferredID = trackID
        if let inFlight, let trackID, inFlight != trackID {
            generation += 1
            work?.cancel()
            work = nil
            self.inFlight = nil
        }
        kick()
    }

    func kick() {
        guard work == nil else { return }
        generation += 1
        let gen = generation
        work = Task { [weak self] in
            await self?.run(generation: gen)
        }
    }

    private func run(generation gen: Int) async {
        defer {
            if generation == gen {
                work = nil
                inFlight = nil
            }
        }
        while !Task.isCancelled {
            let preferred = preferredID
            guard let item = try? await database.nextPendingLoudness(preferring: preferred) else {
                return
            }
            inFlight = item.id
            let path = item.path
            let result = await Task.detached(priority: .utility) {
                LoudnessAnalyzer.measure(path: path, isCancelled: { Task.isCancelled })
            }.value
            if Task.isCancelled { return }
            switch result {
            case .cancelled:
                return
            case .measured(let lufs):
                try? await database.saveLoudness(trackID: item.id, integratedLUFS: lufs)
                onMeasured(item.id, lufs)
            }
            inFlight = nil
        }
    }
}
