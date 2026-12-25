import Foundation

@testable import CoursePlanner

// Construct anonymous constraint graphs at test time. No external catalog is read.
func dummyRow(_ key: String) -> [String: Any] {
    [
        "code": key, "name": key, "title": key, "level": "", "category": "", "kind": "",
        "credits": 1, "hours": 1, "teachers": "", "lang": "", "note": "", "target": "",
        "limit": "", "dept": "", "english": "", "parent": false, "slots": [],
    ]
}

func mockSlot(_ day: Int, _ period: Int, _ weeks: String = "1-16周") -> [String: Any] {
    ["day": day, "start": period, "end": period, "weeks": weeks, "room": "", "task": "", "teacher": ""]
}

func generatedData() throws -> Data {
    var rows: [[String: Any]] = []
    for (i, key) in "ABCDEGHIJKLMNOX".map(String.init).enumerated() {
        for j in 0..<(i < 8 ? 4 : 2) {
            var row = dummyRow(key)
            row["title"] = "\(key)-\(j)班"
            row["teachers"] = "T\(j)"
            row["credits"] = i == 0 ? 3 : 2
            let d = j % 3
            let p = [2, 4, 6, 7, 9, 1, 3, 5, 8, 10, 11][i % 11]
            var times = [mockSlot(d, p)]
            if key == "B" && j == 0 { times = [mockSlot(0, 2)] }
            if key == "C" { times = [mockSlot(d, p, "1-15单周")] }
            if key == "D" { times.append(mockSlot(d, p + 1)) }
            if key == "E" { times = [mockSlot(d, p, "1-5周"), mockSlot(d, p, "6-16周")] }
            if key == "G" && j == 3 { times = [mockSlot(6, 1)] }
            row["slots"] = times
            rows.append(row)
        }
    }
    for (j, label) in ["甲项", "甲项", "甲项", "乙项", "丙项", "丁项"].enumerated() {
        var row = dummyRow("F")
        row["name"] = "体育"
        row["title"] = "体育-\(label)\(j)班"
        row["teachers"] = "P\(j)"
        row["slots"] = [mockSlot(j < 4 ? 3 : 5, j < 4 ? 2 + j : 4)]
        rows.append(row)
    }
    var restricted = dummyRow("Restricted")
    restricted["target"] = "restricted"
    restricted["slots"] = [mockSlot(6, 4)]
    rows += [restricted, dummyRow("Pending")]
    return try JSONSerialization.data(withJSONObject: rows, options: .sortedKeys)
}

let db = try! Catalog(data: generatedData())

var testConfig: Config {
    var c = Config(groups: "ABCDEF".map { Group(code: String($0)) })
    c.groups[5].prefs.sports = ["甲项": 1, "乙项": 2]
    return c
}
