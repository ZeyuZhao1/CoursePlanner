import Foundation

struct Bookmark: Codable, Equatable, Identifiable, Sendable {
    var config: Config
    var active: Int
    var key: String
    var titles: [String]
    var credits: Double
    var id: String { key }
}

struct Archive: Codable, Equatable, Sendable {
    var catalogID: String
    var config = Config()
    var active = 0
    var stars: [Bookmark] = []
    var chosen: String?

    static func load(_ data: Data, catalog: Catalog) throws -> Self {
        var file = try JSONDecoder().decode(Archive.self, from: data)
        let error = DataError.invalid("备份的课程库、教学班或收藏记录不匹配。")
        guard file.catalogID == catalog.identifier, (0...40).contains(file.active),
            Set(file.stars.map(\.key)).count == file.stars.count
        else { throw error }
        try file.config.validate(catalog)
        if let chosen = file.chosen, file.plan(for: chosen, catalog: catalog) == nil { throw error }
        for i in file.stars.indices {
            let star = file.stars[i]
            try star.config.validate(catalog)
            guard let p = file.plan(for: star.key, config: star.config, catalog: catalog),
                star.credits == p.credits, p.count > 0
            else { throw error }
            file.stars[i].titles = p.picked(catalog).map(\.title)
        }
        return file
    }

    // Store the actual offering IDs to restore a favorite even after optimizer changes.
    func plan(for key: String, config other: Config? = nil, catalog: Catalog) -> Plan? {
        let c = other ?? config
        let ids = key.split(separator: ",").compactMap { Int($0) }
        guard ids.allSatisfy({ catalog.sections.indices.contains($0) }) else { return nil }
        let mapped = c.groups.map { g in ids.first { g.codes.contains(catalog.sections[$0].code) } }
        guard let p = Plan.checked(mapped, config: c, catalog: catalog), p.key == key else {
            return nil
        }
        return p
    }
    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
