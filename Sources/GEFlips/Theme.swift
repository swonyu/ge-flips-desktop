import SwiftUI
import ExchangeCore

struct Words {
    let ar: Bool
    func callAsFunction(_ english: String, _ arabic: String) -> String { ar ? arabic : english }
    var locale: Locale { Locale(identifier: ar ? "ar_SA" : "en_US") }
    func integer(_ n: Int) -> String { n.formatted(.number.locale(locale)) }
    func compact(_ n: Int) -> String {
        if abs(Double(n)) < 10_000 { return integer(n) }
        return n.formatted(.number.locale(locale).notation(.compactName).precision(.fractionLength(0...1)))
    }
    func percent(_ amount: Double) -> String {
        (amount / 100).formatted(.percent.locale(locale).precision(.fractionLength(0...2)))
    }
    func coins(_ n: Int) -> String { integer(n) + (ar ? " ق.ذ" : " gp") }
    func clock(_ seconds: Int) -> String {
        Date(timeIntervalSince1970: Double(seconds)).formatted(.dateTime.hour().minute().locale(locale))
    }
    func day(_ seconds: Int) -> String {
        Date(timeIntervalSince1970: Double(seconds)).formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }
    func age(_ seconds: Int?) -> String {
        guard let a = seconds else { return self("Unknown", "غير معروف") }
        if a < 60 { return self("Under 1 min", "أقل من دقيقة") }
        if a < 3600 { return integer(a / 60) + self(" min", " د") }
        if a < 86400 { return integer(a / 3600) + self(" hr", " س") }
        return integer(a / 86400) + self(" d", " ي")
    }
    func tab(_ screen: Screen) -> String {
        switch screen {
        case .market: return self("Market", "السوق")
        case .watch: return self("Watchlist", "المفضلة")
        case .plan: return self("Budget", "الميزانية")
        }
    }
    func sorting(_ mode: SortMode) -> String {
        switch mode {
        case .potential: return self("Profit at limit", "الربح عند الحد")
        case .margin: return self("Net per item", "صافي القطعة")
        case .roi: return self("Return", "العائد")
        case .hourly: return self("Profit per hour", "ربح الساعة")
        case .adjusted: return self("Age-adjusted profit", "الربح حسب حداثة السعر")
        case .volume: return self("24h volume", "حجم التداول")
        }
    }
    func membership(_ mode: Membership) -> String {
        switch mode {
        case .all: return self("All", "الكل")
        case .free: return self("Free", "مجاني")
        case .members: return self("Members", "الأعضاء")
        }
    }
    func access(_ members: Bool) -> String { members ? self("Members", "للأعضاء") : self("Free to play", "مجاني") }
    func uiProblem(_ state: RequestProblem) -> String {
        switch state {
        case .empty: return self("No usable data from the Wiki.", "لم تصل بيانات صالحة من الويكي.")
        case .limited: return self("The Wiki is limiting requests.", "طلبات كثيرة على الويكي حاليًا.")
        case .unavailable: return self("Couldn’t reach the Wiki.", "تعذر الاتصال بالويكي.")
        }
    }
}

extension Board {
    var text: Words { Words(ar: arabic) }
}

struct BoardButton: ButtonStyle {
    var primary = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary ? Color.ink : Color.strong)
            .padding(.horizontal, 12).frame(height: 34)
            .background(primary ? Color.amber : Color.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.76 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1)
            .animation(reduceMotion ? nil : .smooth(duration: 0.12), value: configuration.isPressed)
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Color.line).frame(height: 1) }
}

struct Caption: View {
    var title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}

struct FieldSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 11).frame(height: 35)
            .background(Color.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.line))
    }
}

struct ItemArt: View {
    let item: Quote
    var size: CGFloat = 32
    private var design: (String, Color) {
        let s = item.name.lowercased()
        if ["ore","gem","diamond","ruby","necklace","amulet","stone","crystal"].contains(where: s.contains) {
            return ("diamond.fill", Color(hex: 0xC39BFB))
        }
        if ["food","pie","lobster","shark","tuna","fish","salmon","meat"].contains(where: s.contains) {
            return ("fish.fill", Color(hex: 0x74C5EE))
        }
        if ["potion","brew","mix","flask"].contains(where: s.contains) { return ("flask.fill", Color(hex: 0xF494AE)) }
        if ["plate","armour","helm","body","shield","boots","chest"].contains(where: s.contains) {
            return ("shield.lefthalf.filled", Color(hex: 0x99AFD4))
        }
        if ["logs","leaf","seed","herb","weed"].contains(where: s.contains) { return ("leaf.fill", .leaf) }
        if s.contains("bones") { return ("pawprint.fill", Color(hex: 0xE1D5C9)) }
        if s.contains("rune") { return ("sparkle", Color(hex: 0x97CBFC)) }
        if ["whip","scimitar","sword","dagger","crossbow","axe","arrow","maul"].contains(where: s.contains) {
            return ("bolt.fill", Color(hex: 0xF2BA80))
        }
        return ("shippingbox.fill", .amber)
    }
    var body: some View {
        let (symbol, color) = design
        ZStack {
            RoundedRectangle(cornerRadius: max(8, size / 4), style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.23), color.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: max(8, size / 4), style: .continuous).stroke(color.opacity(0.18))
            Image(systemName: symbol).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(color)
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct FavoriteButton: View {
    @EnvironmentObject var state: Board
    let item: Quote
    var large = false
    var body: some View {
        let selected = state.favorites.contains(item.id)
        let label = selected ? state.text("Remove from watchlist", "إزالة من المفضلة") : state.text("Add to watchlist", "أضف إلى المفضلة")
        Button { state.star(item.id) } label: {
            Image(systemName: selected ? "star.fill" : "star")
                .font(.system(size: large ? 17 : 14, weight: .medium))
                .foregroundStyle(selected ? Color.amber : Color.muted)
                .frame(width: large ? 36 : 30, height: large ? 36 : 32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label + " · " + item.name)
        .accessibilityIdentifier((large ? "detail.favorite." : "row.favorite.") + String(item.id))
    }
}
