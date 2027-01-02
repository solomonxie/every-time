import Foundation

/// One food on the baby food list (mock 61).
struct BabyFood: Identifiable, Equatable {
    enum Group: String, CaseIterable { case fruit, veg, grains, protein, dairy, drinks, added }

    let name: String
    let emoji: String
    /// Fills the bowl, as 0xRRGGBB.
    let color: Int
    let group: Group
    var isAllergen = false

    var id: String { name.lowercased() }

    static let water = "Water"
    static let customEmoji = "🍽️"

    static let base: [BabyFood] =
        list(.fruit, 0xF5E08A, "🍌|Banana,🥑|Avocado,🍎|Apple,🍐|Pear,🥭|Mango,🍑|Peach,🫐|Blueberry,🍓|Strawberry,🍉|Watermelon,🍊|Orange,🥝|Kiwi")
        + list(.veg, 0xF4A259, "🥕|Carrot,🍠|Sweet potato,🥦|Broccoli,🎃|Pumpkin,🫛|Peas,🥔|Potato,🥬|Spinach,🍅|Tomato,🌽|Corn")
        + list(.grains, 0xDCC79A, "🌾|Oats,🍚|Rice,🍞|Bread|1,🍜|Noodles|1,🥣|Congee")
        + list(.protein, 0xD9A066, "🥚|Egg|1,🍗|Chicken,🥩|Beef,🐟|Fish|1,🥜|Peanut|1,🌰|Tree nuts|1,🫘|Lentils,🧊|Tofu|1,🦐|Shrimp|1,🫙|Sesame|1")
        + list(.dairy, 0xF5F1E6, "🥛|Yogurt|1,🧀|Cheese|1")
        + list(.drinks, 0x38BDF8, "💧|Water,🥛|Cow's milk|1,🍲|Soup")

    private static let byID = Dictionary(uniqueKeysWithValues: base.map { ($0.id, $0) })
    fileprivate static let starters = ["Banana", "Oats", "Water", "Avocado", "Egg", "Carrot", "Congee", "Apple", "Chicken", "Rice", "Yogurt", "Peas"]

    private static func list(_ group: Group, _ color: Int, _ text: String) -> [BabyFood] {
        text.split(separator: ",").map { item in
            let parts = item.split(separator: "|").map(String.init)
            return BabyFood(name: parts[1], emoji: parts[0], color: color, group: group, isAllergen: parts.count > 2)
        }
    }

    static func named(_ name: String) -> BabyFood {
        byID[name.lowercased()] ?? BabyFood(name: name, emoji: customEmoji, color: 0xF4A259, group: .added)
    }

    /// Without the marks the CSV splits on; nil when nothing is left.
    static func clean(_ typed: String) -> String? {
        let words = typed.map { ",·\n".contains($0) ? " " : $0 }.split(separator: " ").map { String($0) }
        let name = words.joined(separator: " ")
        guard let first = name.first else { return nil }
        return byID[name.lowercased()]?.name ?? first.uppercased() + name.dropFirst()
    }
}

/// The list to choose from: the built-in foods, plus every other name in the log.
struct BabyFoodBook {
    /// Latest first, each food once.
    let given: [BabyFood]
    private let hidden: Set<String>

    init(events: [LaborEvent], added: [String] = [], hidden: [String] = []) {
        self.hidden = Set(hidden.map { $0.lowercased() }).subtracting(added.map { $0.lowercased() })
        var seen = self.hidden
        given = (added + events.filter { $0.kind == .fed }.sorted { $0.time > $1.time }.flatMap { $0.foods ?? [] })
            .map(BabyFood.named).filter { seen.insert($0.id).inserted }
    }

    var own: [BabyFood] { given.filter { $0.group == .added } }
    private var all: [BabyFood] { own.sorted { $0.name < $1.name } + BabyFood.base }

    var groups: [BabyFood.Group] { BabyFood.Group.allCases.filter { $0 != .added || !own.isEmpty } }

    func recent(limit: Int = 12) -> [BabyFood] {
        var seen: Set<String> = []
        return Array((given + BabyFood.starters.map(BabyFood.named)).filter { seen.insert($0.id).inserted }.prefix(limit))
    }

    func foods(in group: BabyFood.Group) -> [BabyFood] { all.filter { $0.group == group } }

    func search(_ text: String) -> [BabyFood] { all.filter { $0.name.localizedCaseInsensitiveContains(text) } }

    func exact(_ name: String) -> BabyFood? { all.first { $0.id == name.lowercased() } }
}
