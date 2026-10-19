import SwiftUI
import EverythingFightsKit

extension AppModel {
    var book: CollectionBook { CollectionBook(catalog: catalog, cards: state.cards, ownedUnits: state.ownedUnits) }
    var scansLeftToday: Int { state.allowance.remaining(on: Date()) }
    var todaysTheme: FighterSet { DailyTheme.set(on: Date(), catalog: catalog) }

    /// Photo in, result out. A failed scan keeps nothing and doesn't use up a scan.
    func scan(_ image: UIImage) async -> ScanResult {
        let photoName = try? photos.save(image)
        let analysis: VisionScanner.Analysis
        do {
            analysis = try await scanner.analyze(image)
        } catch {
            photos.delete(photoName)
            return .unknown(topLabels: [])
        }
        let result = await apply(labels: analysis.labels, peopleOrText: analysis.peopleOrText, photo: photoName)
        if case .card = result {
            if isSignedIn { Task { await sync() } }
        } else {
            photos.delete(photoName)
        }
        return result
    }

    /// Skip the camera and feed labels straight in. For tests and the simulator.
    func scan(labels: [ClassifierLabel], peopleOrText: Bool = false) async -> ScanResult {
        await apply(labels: labels, peopleOrText: peopleOrText, photo: nil)
    }

    private func apply(labels: [ClassifierLabel], peopleOrText: Bool, photo: String?) async -> ScanResult {
        let (result, newState, rewards) = await pipeline.processWithRewards(labels: labels, containsPeopleOrText: peopleOrText,
                                                                            photoFilename: photo, state: state)
        state = newState
        lastScanRewards = rewards
        save()
        return result
    }
}
