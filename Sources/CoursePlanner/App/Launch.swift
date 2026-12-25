import AppKit
import UniformTypeIdentifiers

/// The bundle contains only code and artwork. The active catalog is a local copy.
/// Section indices refer to an exact file, so each catalog has its own archive.
struct CatalogStore {
    let directory: URL
    private var current: URL { directory.appending(path: "catalog.json") }

    func read() throws -> Catalog? {
        guard FileManager.default.fileExists(atPath: current.path) else { return nil }
        return try Catalog(data: Data(contentsOf: current))
    }

    func install(_ data: Data) throws -> Catalog {
        let db = try Catalog(data: data)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: current, options: .atomic)
        return db
    }

    func archive(for catalog: Catalog) -> URL {
        directory.appending(path: "plans/\(catalog.identifier).json")
    }
}

@MainActor struct Launch {
    private let store: CatalogStore
    private(set) var planner: Planner?
    private(set) var error: String?

    init() {
        let id = Bundle.main.bundleIdentifier ?? "app.local.CoursePlanner"
        store = CatalogStore(directory: URL.applicationSupportDirectory.appending(path: id))
        do {
            if let db = try store.read() {
                planner = Planner(db: db, location: store.archive(for: db))
            }
        } catch {
            self.error = "无法打开上次使用的课程库，请重新选择。"
        }
    }

    mutating func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "选择本地 JSON 课程库。应用将保存一份本机副本，每份课程库的排课设置都会单独保留。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let db = try store.install(Data(contentsOf: url))
            guard db.identifier != planner?.db.identifier else { return }
            planner?.stopSearch()
            error = nil
            planner = Planner(db: db, location: store.archive(for: db))
        } catch {
            let reason = error is DecodingError ? "文件格式不符合课程库要求。" : error.localizedDescription
            let alert = NSAlert()
            alert.messageText = "无法导入课程库"
            alert.informativeText = reason
            alert.runModal()
        }
    }
}
