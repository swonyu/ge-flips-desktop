import SwiftUI
import ExchangeCore

struct DetailPane: View {
    @EnvironmentObject var state: Board
    private var t: Words { state.text }
    var body: some View {
        Group {
            if let flip = state.active {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header(flip)
                        spread(flip)
                        Rule()
                        PriceChart(flip: flip)
                        Rule()
                        calculator(flip)
                        Rule()
                        stats(flip)
                    }.padding(22)
                }.id(flip.id)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "chart.xyaxis.line").font(.system(size: 28))
                    Text(t("Select an item to see its prices", "اختر غرضًا لعرض أسعاره")).multilineTextAlignment(.center)
                }.foregroundStyle(Color.muted).padding()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.sheet)
    }

    private func header(_ flip: Flip) -> some View {
        HStack(spacing: 12) {
            ItemArt(item: flip.quote, size: 48)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: flip.quote.name).font(.system(size: 21, weight: .bold, design: .rounded))
                    .lineLimit(2).minimumScaleFactor(0.8).textSelection(.enabled).accessibilityHeading(.h2)
                Caption(t.access(flip.quote.members) + " · " + t("ID ", "رقم ") + String(flip.id))
            }
            Spacer(minLength: 0)
            FavoriteButton(item: flip.quote, large: true)
        }
    }

    private func spread(_ flip: Flip) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Caption(t("Net per item", "الصافي لكل قطعة"))
                    Text(t.coins(flip.net)).font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit().foregroundStyle(Color.leaf).lineLimit(1).minimumScaleFactor(0.66)
                }
                Spacer()
                Text(t.percent(flip.roi)).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.leaf).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.leaf.opacity(0.09), in: Capsule())
                    .accessibilityLabel(t("Return ", "العائد ") + t.percent(flip.roi))
            }
            HStack(spacing: 12) {
                quoteCell(t("Buy", "الشراء"), flip.quote.buy)
                quoteCell(t("Sell", "البيع"), flip.quote.sell)
                quoteCell(Exchange.taxExemptIDs.contains(flip.id) ? t("Exempt", "معفى") : t("Tax", "الضريبة"), flip.tax)
            }
        }
    }

    private func quoteCell(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Caption(label)
            Text(t.integer(value)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65).help(t.coins(value)).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func calculator(_ flip: Flip) -> some View {
        let limit = flip.quote.limit
        let maximum = limit > 0 ? limit : 1_000_000
        let units = Coins.parse(state.quantity, maximum: maximum)
        let estimate = units.flatMap { Coins.estimate(unitCost: flip.quote.buy, unitNet: flip.net, quantity: $0) }
        VStack(spacing: 11) {
            HStack {
                Text(t("Quantity", "الكمية")).font(.system(size: 14, weight: .semibold))
                Spacer()
                if limit > 0 {
                    Button(t("Use limit", "استخدم الحد")) { state.quantity = String(limit) }
                        .buttonStyle(.plain).foregroundStyle(Color.amber)
                        .accessibilityIdentifier("quantity.maximum")
                }
                TextField(t("Units", "العدد"), text: $state.quantity)
                    .multilineTextAlignment(.trailing).monospacedDigit().textFieldStyle(.plain)
                    .modifier(FieldSurface()).frame(width: 85).accessibilityIdentifier("quantity")
                Stepper(t("Quantity", "الكمية"), value: Binding(
                    get: { units ?? 1 }, set: { state.quantity = String($0) }), in: 1...maximum)
                    .labelsHidden().fixedSize()
            }
            if let estimate {
                DetailLine(label: t("Cost", "التكلفة"), value: t.coins(estimate.cost))
                DetailLine(label: t("Estimated profit", "الربح المتوقع"), value: t.coins(estimate.profit), accent: true)
            } else {
                Text(t("Enter a whole quantity from 1 to ", "أدخل عددًا صحيحًا من ١ إلى ") + t.integer(maximum))
                    .foregroundStyle(Color.failure).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func stats(_ flip: Flip) -> some View {
        let quote = flip.quote
        let unknown = t("Unknown", "غير معروف")
        return VStack(spacing: 11) {
            DetailLine(label: t("Older trade", "عمر أقدم سعر"), value: t.age(flip.age))
            DetailLine(label: t("4h buy limit", "حد الشراء كل ٤ ساعات"), value: quote.limit > 0 ? t.integer(quote.limit) : unknown)
            DetailLine(label: t("24h volume", "حجم تداول ٢٤ ساعة"), value: t.integer(quote.volume))
            if flip.thinVolume {
                Label(t("Low volume. The reported day’s trades are below three times the buy limit.",
                        "حجم تداول منخفض. التداول المسجّل خلال اليوم أقل من ثلاثة أضعاف حد الشراء."),
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.amber).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if let time = state.snapshot.volumeBucket, !state.isSample {
                DetailLine(label: t("Volume period", "فترة التداول"), value: t.day(time))
            }
            if quote.limit > 0 {
                DetailLine(label: t("Profit at limit", "الربح عند الحد"), value: t.coins(flip.potential))
                DetailLine(label: t("Adjusted per hour", "ربح الساعة المعدّل"), value: t.coins(Int(flip.adjusted.rounded())))
            }
            if let alch = flip.alchProfit {
                DetailLine(label: t("High Alchemy per cast", "ربح التعويذة الواحدة"), value: t.coins(alch))
                if let hourly = flip.alchHourly, hourly < Double(Int.max), quote.limit > 0 {
                    DetailLine(label: t("High Alchemy per hour", "ربح التعويذات في الساعة"), value: t.coins(Int(hourly.rounded())))
                }
            }
        }
    }
}

struct DetailLine: View {
    var label: String
    var value: String
    var accent = false
    var body: some View {
        HStack(spacing: 12) {
            Text(label).foregroundStyle(Color.muted).lineLimit(2)
            Spacer(minLength: 0)
            Text(value).monospacedDigit().fontWeight(accent ? .bold : .semibold).foregroundStyle(accent ? Color.leaf : Color.strong)
                .lineLimit(1).minimumScaleFactor(0.76).textSelection(.enabled)
        }.font(.system(size: accent ? 15 : 13)).accessibilityElement(children: .combine)
    }
}

struct PriceChart: View {
    @EnvironmentObject var state: Board
    let flip: Flip
    @State private var hovering: CGFloat?
    private var t: Words { state.text }
    private var points: [PricePoint] { state.history }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(t("Price history", "سجل الأسعار")).font(.system(size: 14, weight: .semibold))
                Spacer()
                if state.isSample {
                    Caption(t("24h sample", "مثال ٢٤ ساعة"))
                } else if let end = points.last?.id {
                    Caption(t("Through ", "حتى ") + t.day(end) + " · " + t.clock(end))
                } else {
                    Caption(t("24 hours", "٢٤ ساعة"))
                }
            }
            if let first = points.first, let last = points.last {
                chart(first, last)
            } else {
                VStack(spacing: 10) {
                    if state.loadingHistory {
                        ProgressView().controlSize(.small)
                        Button(t("Cancel", "إلغاء")) { state.cancelHistory() }.buttonStyle(.plain)
                    } else {
                        if let problem = state.historyProblem {
                            Text(t.uiProblem(problem)).foregroundStyle(Color.failure).font(.caption)
                        }
                        let wait = state.waitForHistory
                        Button(wait > 0 ? t("Retry in ", "أعد المحاولة بعد ") + t.integer(wait) + t("s", " ث") :
                                t("Load 24h chart", "عرض رسم ٢٤ ساعة")) { state.requestHistory() }
                            .buttonStyle(BoardButton()).disabled(wait > 0 || state.loading)
                            .accessibilityIdentifier("chart.load")
                        Caption(t("Requests this item’s ID from the Wiki", "يُرسل رقم الغرض إلى الويكي"))
                    }
                }.frame(maxWidth: .infinity, minHeight: 125)
                    .background(Color.ink.opacity(0.55), in: RoundedRectangle(cornerRadius: 9))
            }
        }
    }

    @ViewBuilder private func chart(_ first: PricePoint, _ last: PricePoint) -> some View {
        let all = points.flatMap { [$0.high, $0.low].compactMap { $0 } }
        let low = all.min() ?? 0
        let high = all.max() ?? 0
        let span = Double(max(1, last.id - first.id))
        let pad = max(0.5, (high - low) * 0.12)
        let floor = low - pad
        let height = max(1, high - low + pad * 2)
        let focus = hovering.map { Double(first.id) + Double($0) * span }
        let value = focus.flatMap { time in points.min { abs(Double($0.id) - time) < abs(Double($1.id) - time) } }
        let highlight = value ?? last
        HStack(spacing: 12) {
            legend(t("Buy", "شراء"), highlight.low, .blueGrey)
            legend(t("Sell", "بيع"), highlight.high, .leaf)
            Spacer(minLength: 0)
            Caption(t.clock(highlight.id))
        }
        GeometryReader { proxy in
            Canvas { context, size in
                func x(_ p: PricePoint) -> CGFloat { size.width * CGFloat(Double(p.id - first.id) / span) }
                func y(_ v: Double) -> CGFloat { size.height * CGFloat(1 - (v - floor) / height) }
                for i in 0...3 {
                    var grid = Path()
                    let ypos = size.height * CGFloat(i) / 3.0
                    grid.move(to: .init(x: 0, y: ypos))
                    grid.addLine(to: .init(x: size.width, y: ypos))
                    context.stroke(grid, with: .color(Color.line), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                }
                for upper in [false, true] {
                    let color = upper ? Color.leaf : Color.blueGrey
                    var path = Path()
                    var drawing = false
                    var before: PricePoint?
                    for p in points {
                        guard let v = upper ? p.high : p.low else { drawing = false; continue }
                        let pt = CGPoint(x: x(p), y: y(v))
                        if drawing, let before, Double(p.id - before.id) <= 3.0 * span / Double(points.count - 1) {
                            path.addLine(to: pt)
                        } else {
                            path.move(to: pt)
                            context.fill(Path(ellipseIn: .init(x: pt.x - 1, y: pt.y - 1, width: 2, height: 2)), with: .color(color))
                        }
                        before = p
                        drawing = true
                    }
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                    if let v = upper ? highlight.high : highlight.low {
                        context.fill(Path(ellipseIn: CGRect(x: x(highlight) - 3, y: y(v) - 3, width: 6, height: 6)), with: .color(color))
                    }
                }
                if let value {
                    var marker = Path()
                    marker.move(to: .init(x: x(value), y: 0))
                    marker.addLine(to: .init(x: x(value), y: size.height))
                    context.stroke(marker, with: .color(Color.muted.opacity(0.75)), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovering = min(1, max(0, p.x / max(1, proxy.size.width)))
                case .ended: hovering = nil
                }
            }
        }
        .frame(height: 99).padding(.horizontal, 3)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("24 hour price range", "نطاق أسعار ٢٤ ساعة"))
        .accessibilityValue(t.integer(Int(low)) + " – " + t.integer(Int(high)))
        HStack { Caption(t.clock(first.id)); Spacer(); Caption(t.clock(first.id + (last.id - first.id) / 2)); Spacer(); Caption(t.clock(last.id)) }
            .environment(\.layoutDirection, .leftToRight)
    }

    private func legend(_ label: String, _ amount: Double?, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label + " " + (amount.map { t.integer(Int($0.rounded())) } ?? "—"))
                .font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}
