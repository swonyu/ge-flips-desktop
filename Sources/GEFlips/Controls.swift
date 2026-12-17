import SwiftUI
import ExchangeCore

struct FilterPanel: View {
    @EnvironmentObject var state: Board
    @Environment(\.dismiss) var dismiss
    private var t: Words { state.text }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(t("Filters and tax", "الفلاتر والضريبة")).font(.headline)
                Spacer()
                Button(t("Done", "تم")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 13) {
                GridRow {
                    Text(t("Membership", "العضوية"))
                    Picker(t("Membership", "العضوية"), selection: $state.rules.membership) {
                        ForEach(Membership.allCases, id: \.self) { value in Text(t.membership(value)).tag(value) }
                    }.labelsHidden()
                }
                GridRow {
                    Text(t("Max trade age", "أقصى عمر للسعر"))
                    Picker(t("Max trade age", "أقصى عمر للسعر"), selection: $state.rules.maxAge) {
                        ForEach([300, 900, 3600, 10800, 86400, 0], id: \.self) { time in
                            Text(time == 0 ? t("Any age", "أي وقت") : t.age(time)).tag(time)
                        }
                    }.labelsHidden()
                }
                GridRow {
                    Text(t("Min net per item", "أدنى صافي للقطعة"))
                    Picker(t("Min net per item", "أدنى صافي للقطعة"), selection: $state.rules.minimumMargin) {
                        ForEach([1, 10, 50, 100, 1000, 10000, 100000], id: \.self) { n in Text(t.coins(n)).tag(n) }
                    }.labelsHidden()
                }
                GridRow {
                    Text(t("Min 24h volume", "أدنى حجم تداول"))
                    Picker(t("Min 24h volume", "أدنى حجم تداول"), selection: $state.rules.minimumVolume) {
                        ForEach([0, 100, 1000, 10000, 100000, 1000000], id: \.self) { n in Text(t.integer(n)).tag(n) }
                    }.labelsHidden()
                }
                price(t("Min buy price", "أدنى سعر للشراء"), $state.rules.minBuy)
                price(t("Max buy price", "أعلى سعر للشراء"), $state.rules.maxBuy)
                price(t("Max sell price", "أعلى سعر للبيع"), $state.rules.maxSell)
                GridRow {
                    Text(t("Sell tax", "ضريبة البيع"))
                    Picker(t("Sell tax", "ضريبة البيع"), selection: $state.taxPercent) {
                        ForEach(0...5, id: \.self) { n in Text(t.percent(Double(n))).tag(n) }
                    }.labelsHidden()
                }
                GridRow {
                    Text(t("Tax cap per item", "حد الضريبة للقطعة"))
                    Picker(t("Tax cap per item", "حد الضريبة للقطعة"), selection: $state.taxCap) {
                        ForEach(Board.taxCaps, id: \.self) { cap in Text(t.coins(cap)).tag(cap) }
                    }.labelsHidden()
                }
            }
            Text(t("Applies to all three views. Choose any age to include items with missing trade times.",
                   "تسري الفلاتر على الأقسام الثلاثة. اختر «أي وقت» لتضمين الأغراض التي لا يتوفر لها وقت تداول."))
                .foregroundStyle(Color.muted).font(.callout).fixedSize(horizontal: false, vertical: true)
            Button(t("Restore defaults", "استعادة الإعدادات الافتراضية")) {
                state.resetFilters()
                state.taxPercent = 2
                state.taxCap = 5_000_000
                state.sort = .adjusted
            }.buttonStyle(BoardButton()).accessibilityIdentifier("filters.reset")
        }.padding(22).frame(width: 350).background(Color.sheet).foregroundStyle(Color.strong).preferredColorScheme(.dark)
    }

    private func price(_ label: String, _ value: Binding<Int>) -> some View {
        GridRow {
            Text(label)
            Picker(label, selection: value) {
                ForEach([0, 1000, 10000, 100000, 1000000, 10000000, 100000000], id: \.self) { n in
                    Text(n == 0 ? t("No limit", "بلا حد") : t.coins(n)).tag(n)
                }
            }.labelsHidden()
        }
    }
}

struct GuideView: View {
    @EnvironmentObject var state: Board
    @Environment(\.dismiss) var dismiss
    private var t: Words { state.text }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ExchangeMark().frame(width: 43, height: 43)
                Text(t("How GE Flips works", "كيف يعمل GE Flips؟")).font(.title2.bold())
                Spacer()
                Button(t("Done", "تم")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    paragraph(t("Read a spread", "قراءة فرق السعر"),
                              t("Buy is the latest low trade, sell is the latest high trade. Subtract buy and the estimated sell tax from sell to get net per item. Return divides that net by the buy price. A positive spread can disappear before an order fills.",
                                "سعر الشراء هو آخر سعر منخفض مسجل، وسعر البيع هو آخر سعر مرتفع. يُخصم سعر الشراء وضريبة البيع المقدّرة من سعر البيع لحساب صافي القطعة. العائد هو الصافي مقسومًا على سعر الشراء. قد يختفي فرق السعر قبل إتمام الصفقة."))
                    paragraph(t("Choose a ranking", "اختيار الترتيب"),
                              t("The default ranks estimated hourly profit by the age of the older trade. It uses a four-hour buy window and a weight that falls from 100% at 90 seconds to 25% after three hours. Unknown times get the lower weight. Unknown limits have no estimated hourly profit and are excluded from plans.",
                                "يُرتّب السوق افتراضيًا حسب ربح الساعة المقدّر مع مراعاة عمر أقدم السعرين. تعتمد الحسبة على حد شراء كل أربع ساعات. ينخفض الوزن من ١٠٠٪ عند ٩٠ ثانية إلى ٢٥٪ بعد ثلاث ساعات. يُطبّق الوزن الأدنى عند غياب الوقت وتُستبعد الأغراض بلا حد شراء معروف من خطة الميزانية."))
                    paragraph(t("Check the tax", "مراجعة الضريبة"),
                              t("The default rate is 2%, rounded down and capped at five million coins per item. Prices below 50 gp and listed exemptions are untaxed. You can change the rate and cap under Filters and tax.",
                                "النسبة الافتراضية ٢٪ مع تقريب الناتج لأسفل وبحد أقصى خمسة ملايين عملة للقطعة. لا تُفرض الضريبة على الأسعار الأقل من ٥٠ عملة أو الأغراض المعفاة. يمكنك تغيير النسبة والحد الأقصى من الفلاتر والضريبة."))
                    paragraph(t("Volume and budget", "حجم التداول والميزانية"),
                              t("A triangle marks a reported daily volume below three buy limits. A high concentration means most of the allocated budget is in just a few items. It is the sum of the squared spending shares. A single funded item scores 100%.",
                                "يشير المثلث إلى أن حجم التداول اليومي المسجّل أقل من ثلاثة أضعاف حد الشراء. ارتفاع التركّز يعني أن معظم المبلغ الموزع خُصص لعدد قليل من الأغراض. يُحسب بجمع مربعات نسب الإنفاق على الأغراض ويبلغ ١٠٠٪ إذا خُصص المبلغ لغرض واحد."))
                    paragraph(t("Your data", "بياناتك"),
                              t("Each launch starts with sample prices. Get prices downloads public quotes and volumes from the OSRS Wiki. Loading a chart sends the selected item ID. Names follow the Wiki in English. Your saved IDs, budget, language and ranking settings stay on this Mac. This tool has no game login, game controls or trading access.",
                                "يبدأ التطبيق بأسعار تجريبية. زر جلب الأسعار يحمّل بيانات عامة من ويكي OSRS. يرسل تحميل الرسم رقم الغرض المحدد. أسماء الأغراض بالإنجليزية كما وردت من الويكي. تُحفظ المفضلة والميزانية واللغة وإعدادات الترتيب على جهازك. التطبيق مستقل ولا يسجّل الدخول أو يتحكم باللعبة أو ينفّذ الصفقات."))
                    paragraph(t("Keyboard shortcuts", "اختصارات لوحة المفاتيح"),
                              t("Use ⌘1, ⌘2 and ⌘3 for Market, Watchlist and Budget. Press ⌘F to search, ⌘R to get prices or cancel a request, and ⌘, for filters.",
                                "استخدم ⌘1 و⌘2 و⌘3 للسوق والمفضلة والميزانية. للبحث استخدم ⌘F، ولجلب الأسعار أو إلغاء الطلب ⌘R، وللفلاتر اضغط ⌘ مع الفاصلة."))
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(26).frame(width: 550, height: 528).background(Color.sheet).foregroundStyle(Color.strong)
    }
    private func paragraph(_ label: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.headline).foregroundStyle(Color.amber)
            Text(body).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}
