import Foundation

/// These prices, volumes, times and curves are invented examples. Item IDs let a
/// favorite from the sandbox carry over to a snapshot from the OSRS Wiki.
public enum Sample {
    public static func market(at now: Int) -> PriceSnapshot {
        func q(_ id: Int, _ name: String, _ members: Bool, _ buy: Int, _ sell: Int, _ limit: Int,
               _ volume: Int, _ seconds: Int, _ alch: Int? = nil) -> Quote {
            Quote(id: id, name: name, members: members, buy: buy, sell: sell, limit: limit, volume: volume,
                  lowTime: now - seconds, highTime: now - seconds / 2, highAlch: alch)
        }
        let quotes: [Quote] = [
            q(4151, "Abyssal whip", true, 1_426_000, 1_472_000, 70, 16_482, 54, 72_000),
            q(536, "Dragon bones", true, 3_225, 3_350, 7_500, 1_304_852, 206, 96),
            q(385, "Shark", true, 801, 853, 10_000, 2_706_920, 83, 102),
            q(1127, "Rune platebody", false, 38_125, 39_260, 70, 82_501, 41, 39_000),
            q(379, "Lobster", false, 172, 189, 6_000, 309_475, 313, 42),
            q(1333, "Rune scimitar", false, 14_625, 15_122, 70, 9_406, 502, 15_360),
            q(11832, "Bandos chestplate", true, 23_360_000, 23_905_500, 8, 3_958, 130, 174_006),
            q(1513, "Magic logs", true, 1_012, 1_068, 12_000, 950_218, 71, 192),
            q(1515, "Yew logs", false, 238, 259, 12_000, 837_618, 83, 96),
            q(1603, "Ruby", false, 887, 933, 13_000, 745_221, 412, 600),
            q(1601, "Diamond", false, 1_764, 1_839, 11_000, 98_463, 116, 1_200),
            q(6739, "Dragon axe", true, 63_725, 67_250, 40, 5_705, 62, 33_000),
            q(257, "Ranarr weed", true, 6_945, 7_122, 11_000, 569_013, 82, 15),
            q(2434, "Prayer potion(4)", true, 8_964, 9_357, 2_000, 342_150, 140, 114),
            q(9185, "Rune crossbow", true, 9_050, 9_740, 70, 5_702, 593, 9_720),
            q(444, "Gold ore", false, 182, 196, 30_000, 7_240_118, 33, 90),
            q(451, "Runite ore", false, 10_992, 11_375, 4_500, 544_879, 149, 1_920),
            q(11840, "Dragon boots", true, 137_800, 144_935, 70, 9_239, 281, 12_000),
            q(4153, "Granite maul", true, 556_000, 578_000, 70, 7_896, 540, 30_000),
            q(453, "Coal", false, 140, 150, 13_000, 4_728_731, 69, 27),
            q(565, "Blood rune", true, 181, 196, 25_000, 11_153_026, 73, 240),
            q(561, "Nature rune", false, 98, 99, 18_000, 8_842_984, 11, 108),
            q(1777, "Bow string", true, 87, 95, 13_000, 495_112, 4_537, 6),
            q(13190, "Old school bond", false, 13_825_800, 13_990_000, 100, 9_526, 14_764)
        ]
        return PriceSnapshot(quotes: quotes, fetched: now, volumeBucket: now - 86_400, sample: true)
    }

    public static func history(_ quote: Quote, at timestamp: Int) -> [PricePoint] {
        (0...48).map { i in
            let phase = Double(quote.id % 16)
            let x = Double(i)
            let trend = 0.985 + (x / 48) * 0.016
            let wave = sin(phase + x / 3.4) * 0.007 + sin(x * 1.8) * 0.0025 + sin(phase * 1.4 + x * 0.35) * 0.005
            let high = Double(quote.sell) * (trend + wave)
            let low = min(high, Double(quote.buy) * (trend + wave + sin(x * 0.75 + phase) * 0.002))
            return PricePoint(id: timestamp - (48 - i) * 1_800, high: high, low: low)
        }
    }
}
