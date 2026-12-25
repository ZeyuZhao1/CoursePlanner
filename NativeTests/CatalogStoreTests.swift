import Foundation
import Testing

@testable import CoursePlanner

@Test func localCatalogIsolation() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CatalogStore(directory: dir)
    #expect(try store.read() == nil)
    let bytes = try generatedData()
    let first = try store.install(bytes)
    #expect(first.identifier == db.identifier)
    #expect(try store.read()?.identifier == first.identifier)
    let backup = Archive(catalogID: first.identifier, config: testConfig)
    let data = try backup.data()
    let other = try store.install(bytes + Data([10]))
    #expect(store.archive(for: first) != store.archive(for: other))
    #expect(throws: DataError.self) { try Archive.load(data, catalog: other) }
    #expect(try Archive.load(data, catalog: store.install(bytes)) == backup)
}

@Test func invalidImportPreservesLastCatalog() throws {
    let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = CatalogStore(directory: dir)
    let base = try store.install(generatedData())
    for key in ["*", "", "  "] {
        let bad = try JSONSerialization.data(withJSONObject: [dummyRow(key)])
        #expect(throws: DataError.self) { try store.install(bad) }
    }
    #expect(throws: DataError.self) { try store.install(Data("[]".utf8)) }
    #expect(throws: DecodingError.self) { try store.install(Data("{}".utf8)) }
    #expect(try store.read()?.identifier == base.identifier)
}

@Test @MainActor func freshLibraryStartsWithoutCourses() async throws {
    let planner = Planner(db: db, location: nil)
    while planner.busy { await Task.yield() }
    #expect(planner.groups.isEmpty)
    #expect(planner.archive.stars.isEmpty)
    #expect(try Archive.load(planner.archive.data(), catalog: db) == planner.archive)
}
