import SwiftUI
import ExchangeCore

struct AllocationList: View {
    @EnvironmentObject var state: Board
    let plan: Plan
    private var t: Words { state.text }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(t("Allocation", "توزيع الميزانية")).font(.system(size: 20, weight: .bold, design: .rounded))
                Spacer()
                SortMenu()
            }.padding(.horizontal, 22).frame(height: 69)
            HStack(spacing: 10) {
                Text(t("Item", "الغرض")).frame(maxWidth: .infinity, alignment: .leading)
                Text(t("Quantity", "الكمية")).frame(width: 74, alignment: .trailing)
                Text(t("Cost", "التكلفة")).frame(width: 122, alignment: .trailing)
                Text(t("Net profit", "صافي الربح")).frame(width: 111, alignment: .trailing)
            }.font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.muted)
                .padding(.horizontal, 24).frame(height: 33).background(Color.sheet)
            Rule()
            if plan.allocations.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "wallet.pass").font(.system(size: 32)).foregroundStyle(Color.amber)
                    Text(t("No allocation yet", "لم تُوزّع الميزانية بعد")).font(.headline)
                    Text(t("Check the budget, filters and spending cap. Items need a known buy limit and enough gold for at least one unit.",
                           "تحقق من الميزانية والفلاتر والحد الأقصى للإنفاق. يلزم أن يكون حد الشراء معروفًا وأن تكفي الميزانية لقطعة واحدة."))
                        .foregroundStyle(Color.muted).lineSpacing(2).multilineTextAlignment(.center).frame(maxWidth: 345)
                    if state.favoritesOnly {
                        Button(t("Use all matching items", "استخدم كل النتائج")) { state.favoritesOnly = false }.buttonStyle(BoardButton())
                    }
                }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(plan.allocations) { row in
                            AllocationRow(row: row)
                            Rule().opacity(0.6)
                        }
                    }
                }
            }
            Rule()
            HStack {
                Text(t("Items funded", "عدد الأغراض") + " · " + t.integer(plan.allocations.count))
                Spacer()
                Text(t("4h buy limits · gp", "حدود الشراء خلال ٤ ساعات · ق.ذ"))
            }.padding(.horizontal, 22).frame(height: 36).font(.system(size: 12)).foregroundStyle(Color.muted)
        }.frame(maxWidth: .infinity)
    }
}

private struct AllocationRow: View {
    @EnvironmentObject var state: Board
    let row: Allocation
    @State private var hover = false
    var body: some View {
        let t = state.text
        Button {
            state.search = ""
            state.page = .market
            state.select(row.id)
            state.quantity = String(row.quantity)
        } label: {
            HStack(spacing: 10) {
                ItemArt(item: row.flip.quote)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: row.flip.quote.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Caption(t.coins(row.flip.quote.buy) + t(" each", " للقطعة"))
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(t.integer(row.quantity)).frame(width: 74, alignment: .trailing)
                Text(t.integer(row.cost)).frame(width: 122, alignment: .trailing)
                Text(t.integer(row.profit)).frame(width: 111, alignment: .trailing).foregroundStyle(Color.leaf)
            }.font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
                .padding(.horizontal, 24).frame(height: 61).contentShape(Rectangle())
                .background(hover ? Color.raised : Color.clear)
        }.buttonStyle(.plain).onHover { hover = $0 }.accessibilityIdentifier("allocation." + String(row.id))
            .help(t("Open in market", "عرض في السوق"))
            .accessibilityLabel([row.flip.quote.name, t("Quantity ", "الكمية ") + t.integer(row.quantity),
                                 t("Cost ", "التكلفة ") + t.coins(row.cost),
                                 t("Net profit ", "صافي الربح ") + t.coins(row.profit)].joined(separator: " · "))
            .accessibilityHint(t("Open in market", "عرض في السوق"))
    }
}

struct BudgetEditor: View {
    @EnvironmentObject var state: Board
    @FocusState private var enteringAmount: Bool
    let plan: Plan
    private var t: Words { state.text }
    private func usedShare(_ total: Int) -> String {
        let pct = Double(plan.used) * 100 / Double(total)
        if plan.used < total && pct >= 99.995 { return "≈" + t.percent(100) }
        if plan.used > 0 && pct < 0.005 { return "<" + t.percent(0.01) }
        return t.percent(pct)
    }
    var body: some View {
        let budget = Coins.parse(state.budget)
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(t("Budget in gold pieces", "الميزانية بالعملات الذهبية")).font(.headline)
                    HStack {
                        TextField(t("Budget", "الميزانية"), text: Binding(
                            get: { enteringAmount ? state.budget : budget.map(t.integer) ?? state.budget },
                            set: { state.budget = $0 }))
                            .focused($enteringAmount).onSubmit { enteringAmount = false }
                            .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                            .textFieldStyle(.plain).accessibilityIdentifier("budget.amount")
                        Text(t("gp", "ق.ذ")).foregroundStyle(Color.amber).fontWeight(.semibold)
                    }.padding(.horizontal, 12).frame(height: 48).background(Color.ink, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(budget == nil ? Color.failure : Color.line))
                    if budget == nil {
                        Text(t("Enter a whole amount from 1 to 1 trillion.", "أدخل مبلغًا صحيحًا من ١ إلى تريليون."))
                            .foregroundStyle(Color.failure).font(.callout)
                    } else {
                        HStack(spacing: 7) {
                            ForEach([1,5,10,50], id: \.self) { millions in
                                Button {
                                    state.budget = String(millions * 1_000_000)
                                } label: {
                                    Text(t.compact(millions * 1_000_000)).font(.system(size: 12, weight: .semibold))
                                        .frame(maxWidth: .infinity).frame(height: 29)
                                        .background(Color.raised, in: RoundedRectangle(cornerRadius: 7))
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityIdentifier("amount." + String(millions))
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Caption(t("Max spend per item", "أقصى إنفاق على غرض واحد"))
                        Spacer(minLength: 6)
                        if let budget {
                            let coins = state.capPercent == 100 ? budget : Coins.cap(budget: budget, percent: state.capPercent)
                            Text(t.coins(coins)).monospacedDigit().font(.system(size: 12, weight: .semibold))
                                .lineLimit(1).minimumScaleFactor(0.76)
                        }
                    }
                    Picker(t("Max spend per item", "أقصى إنفاق على غرض واحد"), selection: $state.capPercent) {
                        ForEach([10,25,50,100], id: \.self) { percent in Text(t.percent(Double(percent))).tag(percent) }
                    }.labelsHidden().pickerStyle(.segmented).accessibilityIdentifier("budget.cap")
                    if let budget, budget < 10, budget * state.capPercent < 100 {
                        Text(t("The smallest possible cap is 1 gp.", "أقل حد للإنفاق هو عملة ذهبية واحدة."))
                            .font(.callout).foregroundStyle(Color.amber)
                    }
                }
                Toggle(t("Watchlist only", "المفضلة فقط"), isOn: $state.favoritesOnly).toggleStyle(.switch)
                    .accessibilityIdentifier("budget.favorites")
                Rule()
                VStack(alignment: .leading, spacing: 6) {
                    Caption(t("Estimated profit", "الربح المتوقع"))
                    Text(budget == nil ? "—" : t.coins(plan.profit)).font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit().foregroundStyle(Color.leaf).lineLimit(1).minimumScaleFactor(0.67)
                }
                if let budget {
                    VStack(spacing: 11) {
                        HStack { Caption(t("Budget used", "المبلغ المستخدم")); Spacer(); Text(usedShare(budget)).bold() }
                        GeometryReader { geo in
                            Capsule().fill(Color.line)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Color.amber)
                                        .frame(width: geo.size.width * CGFloat(plan.used) / CGFloat(budget))
                                }
                        }.frame(height: 7).accessibilityHidden(true)
                        DetailLine(label: t("Allocated", "المبلغ الموزع"), value: t.coins(plan.used))
                        DetailLine(label: t("Remaining", "المتبقي"), value: t.coins(budget - plan.used))
                        DetailLine(label: t("Adjusted per hour", "ربح الساعة المعدّل"), value: t.coins(Int(plan.adjusted.rounded())))
                        if plan.used > 0 {
                            DetailLine(label: t("Concentration", "تركّز الميزانية"), value: t.percent(plan.concentration * 100))
                                .help(t("Sum of squared shares of the allocated budget. A single item scores 100%.",
                                        "مجموع مربعات نسب المبلغ الموزع. تبلغ النسبة ١٠٠٪ عند تخصيصه لغرض واحد."))
                            if plan.concentration >= 0.5 {
                                Label(t("Most funds go to very few items.", "يتركز معظم المبلغ في عدد قليل من الأغراض."),
                                      systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(Color.amber).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                Rule()
                Text(t("The plan funds items in rank order using your filters and each item’s buy limit. Search text is ignored. Selecting a row opens the calculation. No trades are placed.",
                       "تُوزّع الميزانية بالترتيب حسب الفلاتر وحد شراء كل غرض، دون تقييدها بعبارة البحث. اختر صفًا لمراجعة الحساب. لا تُنفذ أي صفقات."))
                    .font(.system(size: 13)).lineSpacing(3).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            }.padding(22)
        }.background(Color.sheet)
    }
}
