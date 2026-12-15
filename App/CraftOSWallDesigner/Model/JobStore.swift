import Foundation
import Observation
import CraftCore
import WallPanelEngine
import CutList

enum JobStatus: String, Codable, CaseIterable, Identifiable {
    case measuring, designing, quoted, won, lost
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// One wall's design, as saved with its job.
struct WallDesign: Codable, Hashable, Identifiable {
    var wall: WallSpec
    var extent: TreatmentExtent
    var style: StyleKind
    var boardAndBatten: BoardAndBattenOptions
    var pictureFrame: PictureFrameOptions
    var id: String { wall.id }

    var panelStyle: PanelStyle {
        style == .boardAndBatten ? .boardAndBatten(boardAndBatten) : .pictureFrame(pictureFrame)
    }
    var layout: WallLayout? { try? WallPanelEngine.layout(WallDesignRequest(wall: wall, extent: extent, style: panelStyle)) }
}

struct Job: Codable, Hashable, Identifiable {
    var id = UUID()
    var title: String
    var customer: String
    var address: String
    var status: JobStatus = .measuring
    var createdAt = Date()
    var updatedAt = Date()
    var walls: [WallDesign] = []
}

/// What a carpenter pays for a board of one profile and length.
struct StockPrice: Codable, Hashable {
    var profileId: String
    var lengthFeet: Int
    var price: Double?
}

struct AppSettings: Codable, Hashable {
    var companyName = ""
    var companyPhone = ""
    var kerfSixteenths = 2
    var sparePercent = 10
    var prices: [StockPrice] = []

    static let stockLengths = [8, 12, 16]

    func price(_ profileId: String, _ feet: Int) -> Double? {
        prices.first { $0.profileId == profileId && $0.lengthFeet == feet }?.price
    }

    mutating func setPrice(_ profileId: String, _ feet: Int, _ value: Double?) {
        prices.removeAll { $0.profileId == profileId && $0.lengthFeet == feet }
        if let value { prices.append(StockPrice(profileId: profileId, lengthFeet: feet, price: value)) }
    }

    var cutListOptions: CutListOptions {
        let priced = Set(prices.map(\.profileId))
        let stock = priced.sorted().flatMap { id in
            Self.stockLengths.map { StockOption(profileId: id, length: .feet(Double($0)), unitPrice: price(id, $0)) }
        }
        return CutListOptions(kerf: .inches(Double(kerfSixteenths) / 16), spareFactor: Double(sparePercent) / 100, stock: stock)
    }
}

/// Jobs and settings, saved as JSON in the app's Documents folder.
@Observable
final class JobStore {
    private(set) var jobs: [Job] = []
    var settings = AppSettings() { didSet { save(settings, to: "settings.json") } }

    private static var folder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    init() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: Self.folder.appending(path: "jobs.json")),
           let saved = try? decoder.decode([Job].self, from: data) {
            jobs = saved
        } else {
            jobs = [Self.sampleJob()]
            saveJobs()
        }
        if let data = try? Data(contentsOf: Self.folder.appending(path: "settings.json")),
           let saved = try? decoder.decode(AppSettings.self, from: data) {
            settings = saved
        }
    }

    func job(_ id: UUID?) -> Job? { jobs.first { $0.id == id } }

    @discardableResult
    func newJob(title: String = "", customer: String = "", address: String = "") -> Job {
        let n = jobs.count + 1
        let job = Job(title: title.isEmpty ? "Job \(n)" : title, customer: customer, address: address)
        jobs.insert(job, at: 0)
        saveJobs()
        return job
    }

    func update(_ job: Job) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        var j = job
        j.updatedAt = Date()
        jobs[i] = j
        saveJobs()
    }

    func delete(_ ids: [UUID]) {
        jobs.removeAll { ids.contains($0.id) }
        saveJobs()
    }

    /// Saves the wall open in the designer into its job.
    func record(_ design: WallDesign, in jobID: UUID?) {
        guard let i = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        if let w = jobs[i].walls.firstIndex(where: { $0.id == design.id }) {
            guard jobs[i].walls[w] != design else { return }
            jobs[i].walls[w] = design
        } else {
            jobs[i].walls.append(design)
        }
        // A wall with a real width means measuring is done.
        if jobs[i].status == .measuring, design.wall.width.source != .manual || !design.wall.id.hasPrefix(DesignSession.tappedWallID) {
            jobs[i].status = .designing
        }
        jobs[i].updatedAt = Date()
        jobs.sort { $0.updatedAt > $1.updatedAt }
        saveJobs()
    }

    func removeWall(_ wallID: String, from jobID: UUID) {
        guard let i = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        jobs[i].walls.removeAll { $0.id == wallID }
        saveJobs()
    }

    private func saveJobs() { save(jobs, to: "jobs.json") }

    private func save<T: Encodable>(_ value: T, to name: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try encoder.encode(value).write(to: Self.folder.appending(path: name), options: .atomic) }
        catch { DebugLog.write("could not save \(name): \(error)") }
    }

    static func sampleJob() -> Job {
        var job = Job(title: "Living room accent wall", customer: "Sample customer", address: "123 Main Street")
        job.status = .designing
        job.walls = [WallDesign(wall: DesignSession.demoWall, extent: TreatmentExtent(bottom: .inches(5.5)), style: .boardAndBatten,
                                boardAndBatten: DesignSession.defaultBoardAndBatten, pictureFrame: PictureFrameOptions())]
        return job
    }
}
