import SwiftUI
import ExchangeCore

struct QuotesTable: View {
    @EnvironmentObject var state: Board
    let rows: [Flip]
    @State private var manageList = false
    private var t: Words { state.text }
    var body: some View {
        GeometryReader { bounds in
            let size = Columns(width: bounds.size.width)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    Text(t("Item", "الغرض")).frame(maxWidth: .infinity, alignment: .leading)
                    Text(t("Buy", "الشراء")).frame(width: size.price, alignment: .trailing)
                    Text(t("Sell", "البيع")).frame(width: size.price, alignment: .trailing)
                    Text(t("Net", "الصافي")).frame(width: size.net, alignment: .trailing)
                    Text(t("Return", "العائد")).frame(width: size.roi, alignment: .trailing)
                    if size.extra { Text(t("24h vol.", "حجم ٢٤س")).frame(width: size.volume, alignment: .trailing) }
                }.padding(.leading, 54).padding(.trailing, 26)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.muted)
                    .frame(height: 33).background(Color.sheet)
                Rule()
                if rows.isEmpty {
                    EmptyList()
                } else {
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(rows) { item in
                                    QuoteRow(flip: item, size: size, selected: state.activeID == item.id)
                                        .id(item.id)
                                }
                            }
                        }.onAppear {
                            if let active = state.activeID, active != rows.first?.id {
                                scroll.scrollTo(active, anchor: .center)
                            }
                        }.onChange(of: state.rules) { _, _ in
                            if let active = state.activeID { scroll.scrollTo(active, anchor: .center) }
                        }.onChange(of: state.sort) { _, _ in
                            if let first = rows.first { state.select(first.id); scroll.scrollTo(first.id, anchor: .top) }
                        }.onChange(of: state.page) { _, _ in
                            if let active = state.activeID { scroll.scrollTo(active, anchor: .center) }
                        }.onChange(of: state.search) { _, _ in
                            if let first = rows.first { scroll.scrollTo(first.id, anchor: .top) }
                        }.onChange(of: state.isSample) { _, _ in
                            if let active = state.activeID { scroll.scrollTo(active, anchor: .center) }
                        }
                        .onMoveCommand { direction in
                            guard !rows.isEmpty, let index = rows.firstIndex(where: { $0.id == state.activeID }) else { return }
                            let next: Int
                            switch direction {
                            case .up: next = max(0, index - 1)
                            case .down: next = min(rows.count - 1, index + 1)
                            default: return
                            }
                            let id = rows[next].id
                            state.select(id)
                            scroll.scrollTo(id)
                        }
                    }
                }
                Rule()
                HStack(spacing: 8) {
                    Text(t.integer(rows.count) + t(rows.count == 1 ? " result" : " results", " نتيجة")).fontWeight(.medium)
                    Spacer()
                    if state.page == .watch && !state.favorites.isEmpty {
                        if state.hiddenFavorites > 0 {
                            Text(t.integer(state.hiddenFavorites) + t(" unavailable or filtered", " غير متاحة أو مستبعدة بالفلاتر"))
                        }
                        Button(t("Manage watchlist", "إدارة المفضلة")) { manageList = true }
                            .buttonStyle(.plain).foregroundStyle(Color.amber)
                            .accessibilityIdentifier("watch.manage")
                    } else {
                        Text(t("After tax · per item in gp", "بعد الضريبة · للقطعة بالعملات الذهبية"))
                    }
                }.font(.system(size: 12)).foregroundStyle(Color.muted).padding(.horizontal, 20).frame(height: 36)
                    .sheet(isPresented: $manageList) {
                        SavedItems().environmentObject(state)
                            .environment(\.layoutDirection, state.arabic ? .rightToLeft : .leftToRight)
                            .environment(\.locale, t.locale)
                    }
            }
        }
    }
}

struct Columns {
    let price: CGFloat
    let net: CGFloat
    let roi: CGFloat
    let volume: CGFloat
    let extra: Bool
    init(width: CGFloat) {
        extra = width >= 760
        price = min(124, max(87, floor(width * 0.144)))
        net = min(119, max(78, floor(width * 0.121)))
        roi = min(99, max(79, floor(width * 0.113)))
        volume = min(101, floor(width * 0.11))
    }
}

struct QuoteRow: View {
    @EnvironmentObject var state: Board
    let flip: Flip
    let size: Columns
    let selected: Bool
    @State private var hovering = false
    private var q: Quote { flip.quote }
    private var t: Words { state.text }

    private var subtitle: String { [t.access(q.members),t.age(flip.age)].joined(separator: " · ") }
    private var readout: String {
        let buy = t("Buy ", "الشراء ") + t.coins(q.buy)
        let sell = t("Sell ", "البيع ") + t.coins(q.sell)
        let net = t("Net ", "الصافي ") + t.coins(flip.net)
        let roi = t("Return ", "العائد ") + t.percent(flip.roi)
        let volume = t("24h volume ", "حجم تداول ٢٤ ساعة ") + t.integer(q.volume)
        let warning = flip.thinVolume ? t("Low volume", "حجم تداول منخفض") : ""
        return [q.name, subtitle, buy, sell, net, roi, volume, warning].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var title: some View {
        HStack(spacing: 10) {
            ItemArt(item: q)
                .overlay(alignment: .bottomTrailing) {
                    if flip.thinVolume {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                            .foregroundStyle(Color.amber).padding(2).background(Color.ink, in: Circle())
                            .offset(x: 3, y: 3)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: q.name).font(.system(size: 14, weight: .semibold))
                    .lineLimit(1).truncationMode(.tail).foregroundStyle(Color.strong)
                Text(verbatim: subtitle)
                    .font(.system(size: 11.5, weight: .regular)).lineLimit(1).foregroundStyle(Color.muted)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        HStack(spacing: 0) {
            FavoriteButton(item: q).padding(.leading, 13).padding(.trailing, 10)
            Button { state.select(q.id) } label: {
                HStack(spacing: 0) {
                    title
                    number(q.buy, width: size.price)
                    number(q.sell, width: size.price)
                    number(flip.net, width: size.net, profit: true)
                    Text(t.percent(flip.roi)).foregroundStyle(Color.leaf)
                        .padding(.leading, 9).frame(width: size.roi, alignment: .trailing)
                        .help(t.percent(flip.roi))
                    if size.extra {
                        Text(t.compact(q.volume)).foregroundStyle(Color.muted)
                            .frame(width: size.volume, alignment: .trailing).help(t.integer(q.volume))
                    }
                }
                .font(.system(size: 13.5, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.74)
                .padding(.trailing, 26).frame(height: 61).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("quote." + String(q.id))
            .accessibilityLabel(readout)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
        .frame(maxWidth: .infinity)
        .background(selected ? Color.amber.opacity(0.092) : hovering ? Color.raised.opacity(0.60) : .clear)
        .overlay(alignment: .bottom) { Rule().opacity(selected ? 0.8 : 0.54) }
        .overlay(alignment: .leading) { if selected { Rectangle().fill(Color.amber).frame(width: 3) } }
        .onHover { hovering = $0 }
    }

    private func number(_ amount: Int, width: CGFloat, profit: Bool = false) -> some View {
        Text(amount >= 100_000_000 ? t.compact(amount) : t.integer(amount))
            .foregroundStyle(profit ? Color.leaf : Color.strong)
            .frame(width: width, alignment: .trailing).help(t.coins(amount))
    }
}

struct EmptyList: View {
    static var widest: Screening {
        var rules = Screening()
        rules.maxAge = 0
        return rules
    }
    @EnvironmentObject var state: Board
    private var t: Words { state.text }
    var body: some View {
        let missing = state.page == .watch && state.favorites.isEmpty
        let broad = state.search.isEmpty && state.rules == Self.widest
        let browse = state.page == .watch && (missing || broad)
        VStack(spacing: 13) {
            Image(systemName: missing ? "star" : "magnifyingglass").font(.system(size: 30)).foregroundStyle(Color.amber)
            Text(missing ? t("Your watchlist is empty", "المفضلة فارغة") : t("No matching items", "لا توجد نتائج"))
                .font(.system(size: 18, weight: .semibold))
            Text(missing ? t("Choose the star next to an item to save it here.", "اضغط على النجمة بجانب أي غرض لحفظه هنا.")
                 : broad ? t("Prices may be missing or the spread may not cover tax. Check a later snapshot.", "قد تكون الأسعار غير متاحة أو لا يكفي فرق السعر لتغطية الضريبة. جرّب التحديث لاحقًا.")
                 : t("Only profitable spreads appear. Try another name or expand the filters.", "تظهر الفروق المربحة فقط. جرّب اسمًا آخر أو وسّع نطاق الفلاتر."))
                .foregroundStyle(Color.muted).multilineTextAlignment(.center).frame(maxWidth: 310)
            if browse || !broad {
                Button(browse ? t("Browse market", "تصفح السوق") : t("Clear filters", "مسح الفلاتر")) {
                    state.resetFilters()
                    if browse { state.page = .market } else { state.rules.maxAge = 0 }
                }.buttonStyle(BoardButton()).accessibilityIdentifier("market.clear")
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SavedItems: View {
    @EnvironmentObject var state: Board
    @Environment(\.dismiss) var dismiss
    private var t: Words { state.text }

    var body: some View {
        let names = Dictionary(state.snapshot.quotes.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(t("Manage watchlist", "إدارة المفضلة")).font(.title2.bold())
                Spacer()
                Button(t("Done", "تم")) { dismiss() }.keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("watch.done")
            }
            Text(t("All saved IDs are listed here, even when prices are missing or filters hide an item.",
                   "تظهر هنا كل الأرقام المحفوظة، حتى عندما تغيب الأسعار أو تستبعد الفلاتر بعض الأغراض."))
                .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            Rule()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.favorites.sorted(), id: \.self) { id in
                        let label = names[id] ?? t("Outside this snapshot", "غير متوفر في هذه القائمة")
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: label).font(.headline).lineLimit(2)
                                Caption(t("ID ", "رقم ") + String(id))
                            }
                            Spacer()
                            Button(t("Remove", "إزالة")) {
                                state.star(id)
                                if state.favorites.isEmpty { dismiss() }
                            }.buttonStyle(BoardButton())
                                .accessibilityLabel(t("Remove ", "إزالة ") + label + " · " + String(id))
                                .accessibilityIdentifier("watch.remove." + String(id))
                        }.padding(.vertical, 10)
                        Rule()
                    }
                }
            }
        }.padding(24).frame(width: 464, height: 395).background(Color.sheet).foregroundStyle(Color.strong)
    }
}
