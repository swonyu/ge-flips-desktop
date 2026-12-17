import SwiftUI
import ExchangeCore
import Combine

extension Notification.Name {
    static let toggleMarketRequest = Notification.Name("GEFlips.toggleMarketRequest")
    static let toggleMarketSettings = Notification.Name("GEFlips.toggleMarketSettings")
    static let focusItemSearch = Notification.Name("GEFlips.focusItemSearch")
    static let openInstructions = Notification.Name("GEFlips.openInstructions")
}

struct MarketWindow: View {
    @EnvironmentObject var state: Board
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var confirm = false
    @State private var instructions = false
    @State private var settings = false
    @State private var findWhenVisible = false
    @FocusState private var finding: Bool
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var t: Words { state.text }

    var body: some View {
        VStack(spacing: 0) {
            top
            Rule()
            if confirm {
                priceConsent
                Rule()
            } else if let problem = state.problem {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(t.uiProblem(problem))
                    Text(state.isSample ? t("Showing sample data.", "المعروض بيانات تجريبية.") :
                          t("Showing the previous snapshot.", "المعروض آخر أسعار محفوظة."))
                    Spacer()
                }.font(.system(size: 13, weight: .medium)).foregroundStyle(Color.failure)
                    .padding(.horizontal, 22).padding(.vertical, 9).background(Color.failure.opacity(0.08))
            }
            GeometryReader { geometry in
                let side = min(424, max(346, round(geometry.size.width * 0.338)))
                HStack(alignment: .top, spacing: 0) {
                    if state.page == .plan {
                        let plan = state.plan
                        AllocationList(plan: plan)
                        divider
                        BudgetEditor(plan: plan).frame(width: side)
                    } else {
                        VStack(spacing: 0) {
                            searchBar
                            QuotesTable(rows: state.visible)
                        }.frame(maxWidth: .infinity)
                        divider
                        DetailPane().frame(width: side)
                    }
                }.frame(width: geometry.size.width, height: geometry.size.height)
            }
            Rule()
            bottom
        }
        .frame(minWidth: 960, minHeight: 646)
        .background(Color.canvas)
        .foregroundStyle(Color.strong)
        .preferredColorScheme(.dark)
        .environment(\.locale, t.locale)
        .environment(\.layoutDirection, state.arabic ? .rightToLeft : .leftToRight)
        .onReceive(timer) { _ in
            if !state.isSample || state.waitForMarket > 0 || state.waitForHistory > 0 { state.tick() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleMarketRequest)) { _ in
            if !instructions { handleRequest() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleMarketSettings)) { _ in
            if !instructions { settings.toggle() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openInstructions)) { _ in instructions = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusItemSearch)) { _ in
            if state.page == .plan {
                findWhenVisible = true
                state.page = .market
            } else {
                finding = true
            }
        }
        .onChange(of: state.page) { _, page in
            if page == .plan { finding = false }
        }
        .onDisappear { state.cancelMarket(); state.cancelHistory() }
        .sheet(isPresented: $instructions) {
            GuideView().environmentObject(state)
                .environment(\.layoutDirection, state.arabic ? .rightToLeft : .leftToRight)
                .environment(\.locale, t.locale)
        }
    }

    private var divider: some View { Rectangle().fill(Color.line).frame(width: 1) }

    private var top: some View {
        HStack(spacing: 16) {
            HStack(spacing: 9) {
                ExchangeMark().frame(width: 37, height: 37)
                Text(verbatim: "GE Flips").font(.system(size: 21, weight: .bold, design: .rounded))
            }.environment(\.layoutDirection, .leftToRight).fixedSize()
            Spacer(minLength: 1)
            HStack(spacing: 3) {
                tab(.market, "chart.bar.xaxis")
                tab(.watch, "star")
                tab(.plan, "wallet.pass")
            }.padding(4).background(Color.ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            Spacer(minLength: 1)
            HStack(spacing: 11) {
                prices
                Button {
                    state.arabic.toggle()
                } label: {
                    Text(t("عربي", "EN")).font(.system(size: 14, weight: .semibold)).frame(minWidth: 32, minHeight: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).help(t("Switch to Arabic", "التبديل إلى الإنجليزية"))
                    .accessibilityIdentifier("language")
                Button { settings.toggle() } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 16)).frame(width: 30, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).help(t("Filters and tax", "الفلاتر والضريبة"))
                    .accessibilityLabel(t("Filters and tax", "الفلاتر والضريبة")).accessibilityIdentifier("filters")
                    .overlay(alignment: .topTrailing) {
                        if state.rules != Screening() || state.taxPercent != 2 || state.taxCap != 5_000_000 {
                            Circle().fill(Color.amber).frame(width: 7, height: 7)
                        }
                    }
                    .popover(isPresented: $settings, arrowEdge: .bottom) {
                        FilterPanel().environmentObject(state)
                            .environment(\.layoutDirection, state.arabic ? .rightToLeft : .leftToRight)
                            .environment(\.locale, t.locale)
                    }
            }
        }.padding(.horizontal, 22).frame(height: 72).background(Color.sheet)
    }

    private func tab(_ page: Screen, _ icon: String) -> some View {
        let chosen = state.page == page
        return Button {
            state.page = page
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 13, weight: .medium))
                Text(t.tab(page)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }.padding(.horizontal, 13).frame(height: 32)
                .foregroundStyle(chosen ? Color.strong : Color.muted)
                .background(chosen ? Color.raised : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle()).animation(reduceMotion ? nil : .smooth(duration: 0.14), value: chosen)
        }.buttonStyle(.plain)
            .accessibilityLabel(t.tab(page)).accessibilityIdentifier("page." + page.rawValue)
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var priceConsent: some View {
        HStack(spacing: 18) {
            Image(systemName: "network").font(.title2).foregroundStyle(Color.amber)
            VStack(alignment: .leading, spacing: 5) {
                Text(t("Load prices from the OSRS Wiki?", "تحميل أسعار السوق من ويكي OSRS؟")).font(.headline)
                Text(t("The app requests public prices, names and volume. Loading a chart also sends the item ID. Your budget and watchlist stay on your Mac. Refresh is manual.",
                       "يطلب التطبيق الأسعار والأسماء وحجم التداول. عند تحميل الرسم يُرسل رقم الغرض أيضًا. تبقى الميزانية والمفضلة على جهازك. تُحدّث الأسعار يدويًا."))
                    .font(.callout).foregroundStyle(Color.muted).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(t("Cancel", "إلغاء")) { confirm = false }
                .buttonStyle(BoardButton()).accessibilityIdentifier("market.cancel")
            Button(t("Load prices", "تحميل الأسعار")) {
                confirm = false
                state.requestMarket()
            }.buttonStyle(BoardButton(primary: true)).accessibilityIdentifier("market.confirm")
        }.padding(.horizontal, 22).padding(.vertical, 15).background(Color.sheet)
    }

    private func handleRequest() {
        if confirm { confirm = false }
        else if state.loading { state.cancelMarket() }
        else if state.waitForMarket > 0 { return }
        else if state.isSample { confirm = true }
        else { state.requestMarket() }
    }

    private var prices: some View {
        let waiting = state.waitForMarket > 0 && !state.loading
        let text = state.loading ? t("Cancel", "إلغاء") : waiting
            ? t("Refresh in ", "تحديث بعد ") + t.integer(state.waitForMarket) + t("s", " ث")
            : state.isSample ? t("Get prices", "جلب الأسعار") : t("Refresh", "تحديث")
        return Button(action: handleRequest) {
            HStack(spacing: 7) {
                if state.loading { ProgressView().controlSize(.small) }
                else { Image(systemName: waiting ? "clock" : "arrow.clockwise") }
                Text(text)
            }
        }.buttonStyle(BoardButton(primary: !waiting && !state.loading && !confirm))
        .accessibilityIdentifier("market.download").disabled(waiting || confirm).opacity(confirm ? 0.52 : 1)
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
                TextField(t("Item name or ID", "اسم الغرض أو رقمه"), text: $state.search)
                    .font(.system(size: 14)).textFieldStyle(.plain).focused($finding)
                    .onAppear {
                        if findWhenVisible { finding = true; findWhenVisible = false }
                    }
                    .accessibilityIdentifier("market.search").onExitCommand { state.search = ""; finding = false }
                if !state.search.isEmpty {
                    Button { state.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted) }
                        .buttonStyle(.plain).accessibilityLabel(t("Clear search", "مسح البحث"))
                }
            }.modifier(FieldSurface()).overlay(RoundedRectangle(cornerRadius: 8).stroke(finding ? Color.amber : Color.clear))
            Picker(t("Membership", "العضوية"), selection: $state.rules.membership) {
                ForEach(Membership.allCases, id: \.self) { Text(t.membership($0)).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 174).accessibilityIdentifier("market.membership")
            SortMenu()
        }.padding(.horizontal, 19).frame(height: 69)
    }

    private var bottom: some View {
        HStack(spacing: 10) {
            Circle().fill(state.isSample || state.problem != nil ? Color.amber : Color.leaf).frame(width: 7, height: 7)
            if state.isSample {
                Text(t("Sample data", "بيانات تجريبية")).foregroundStyle(Color.amber).bold()
                Text(t("Illustrative prices and charts", "الأسعار والرسوم للتوضيح"))
            } else {
                Text(t("OSRS Wiki", "ويكي OSRS")).fontWeight(.semibold)
                Text(t("Fetched ", "وقت الجلب ") + t.day(state.snapshot.fetched) + " · " + t.clock(state.snapshot.fetched))
                Button(t("Use sample data", "العودة للتجربة")) { state.returnToSample() }
                    .buttonStyle(.plain).foregroundStyle(Color.amber).accessibilityIdentifier("market.sample")
            }
            Spacer()
            Text(t("Tax ", "الضريبة ") + t.percent(Double(state.taxPercent)))
            if state.taxCap != 5_000_000 {
                Text(t("Cap ", "حد ") + t.compact(state.taxCap)).foregroundStyle(Color.amber)
            }
            Text("·")
            Text(t("Estimates only", "تقديرات فقط"))
            Button { instructions = true } label: {
                Image(systemName: "questionmark.circle").font(.system(size: 15)).frame(width: 26, height: 27).contentShape(Rectangle())
            }.buttonStyle(.plain).help(t("How it works", "طريقة الاستخدام"))
                .accessibilityLabel(t("How it works", "طريقة الاستخدام")).accessibilityIdentifier("help")
        }.padding(.horizontal, 20).frame(height: 36)
            .font(.system(size: 12)).foregroundStyle(Color.muted).background(Color.sheet)
    }
}

struct SortMenu: View {
    @EnvironmentObject var state: Board
    var body: some View {
        Menu {
            Picker(state.text("Rank by", "ترتيب حسب"), selection: $state.sort) {
                ForEach(SortMode.allCases) { mode in Text(state.text.sorting(mode)).tag(mode) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.arrow.down")
                Text(state.text.sorting(state.sort)).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.system(size: 10))
            }.font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.strong)
                .frame(maxWidth: .infinity, minHeight: 34).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 9).frame(width: 174, height: 35).background(Color.raised, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(state.text("Rank by", "ترتيب حسب")).accessibilityIdentifier("sort")
    }
}
