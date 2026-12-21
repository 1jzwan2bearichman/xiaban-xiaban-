import Foundation

/// Lines from `copy/copy.json`. A stage picks one line at random and does not repeat it immediately.
struct CopyCatalog {
    private var lines: [String: [String]]
    private var eggs: [String: String]

    init(lines: [String: [String]], eggs: [String: String]) {
        self.lines = lines
        self.eggs = eggs
    }

    init(data: Data) throws {
        let file = try JSONDecoder().decode(CopyFile.self, from: data)
        var lines: [String: [String]] = [:]
        for (key, stage) in file.stages {
            lines[key] = stage.lines
        }
        self.lines = lines
        self.eggs = file.weekdayEasterEggsEarlyStage
    }

    static func load(from url: URL) -> CopyCatalog? {
        guard let data = try? Data(contentsOf: url),
              let catalog = try? CopyCatalog(data: data) else { return nil }
        return catalog
    }

    /// First lines of the approved copy, used only if the JSON cannot be read.
    static let fallback = CopyCatalog(
        lines: [
            "early": ["还早呢，先把手上的活儿理一理。"],
            "last_stage": ["最后一小时，眼睛已经开始往门口瞟了。"],
            "eight_hours_done": ["八小时满了，钟却还不放人。"],
            "offwork": ["下班！今天辛苦啦。"],
            "clocked_out_weekend": ["已下班，先躺为敬。"],
            "not_clocked_in": ["上班卡还没打哦，先戳一下。"],
            "lunch": ["午休时间到，先把饭吃好。", "工时暂停，脑子也暂停一下。"],
        ],
        eggs: ["Mon": "周一嘛，慢慢进入状态。", "Fri": "周五了，胜利就在今晚。"]
    )

    func pool(stage: Stage, weekday: Int) -> [String] {
        guard let key = stage.copyKey else { return [] }
        var pool = lines[key] ?? []
        if key == "early", let egg = eggs[Self.weekdayName(weekday)] {
            pool.append(egg)
        }
        return pool
    }

    func pick(stage: Stage, weekday: Int, avoiding: String?) -> String? {
        let all = pool(stage: stage, weekday: weekday)
        let fresh = all.filter { $0 != avoiding }
        let use = fresh.isEmpty ? all : fresh
        guard !use.isEmpty else { return nil }
        return use[Int.random(in: 0..<use.count)]
    }

    private static func weekdayName(_ weekday: Int) -> String {
        switch weekday {
        case 1: return "Mon"
        case 2: return "Tue"
        case 3: return "Wed"
        case 4: return "Thu"
        case 5: return "Fri"
        case 6: return "Sat"
        default: return "Sun"
        }
    }
}

private struct CopyFile: Decodable {
    var stages: [String: CopyStage]
    var weekdayEasterEggsEarlyStage: [String: String]

    enum CodingKeys: String, CodingKey {
        case stages
        case weekdayEasterEggsEarlyStage = "weekday_easter_eggs_early_stage"
    }
}

private struct CopyStage: Decodable {
    var lines: [String]
}
