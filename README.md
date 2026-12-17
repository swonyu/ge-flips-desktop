# GE Flips for Mac

[العربية](README.ar.md)

Compare Grand Exchange prices, save a watchlist and plan a budget in gold pieces. GE Flips runs on its own. It needs no RuneLite installation, Java runtime or game login.

![GE Flips in English showing sample item prices, tax, the chart and the quantity calculator](Artwork/market.png)

## Build and open

Use macOS 14 or later and a Swift 6 toolchain with the macOS SDK. The package uses Apple frameworks and has no third-party build dependencies. Run these commands from the project root.

```sh
swift test
sh Tools/build-app.sh
open "artifacts/GE Flips.app"
```

The script builds a native app for your Mac and signs it locally. You can move it into Applications. Move the previous app out of the artifacts folder before rebuilding. A local signature does not provide Developer ID notarization.

## Try the sample

The first screen uses made-up prices. Find item **4151** or **٤١٥١**, then choose **Use limit**. The sample buy price is 1,426,000 gp and the sell price is 1,472,000 gp. After 29,440 gp of tax, that leaves 16,560 gp per item. At 70 items the estimated total is 1,159,200 gp.

Select a star to save an item. **Manage watchlist** includes saved IDs even when a quote is missing. **Budget** allocates funds in the current sort order, applying the market filters, the four-hour buy limit and your spending cap for each item. The smallest per-item cap is one gold piece. The plan ignores search text. Select an allocation to check the quantity in the calculator.

## Read the estimates

- **Buy** and **sell** are the latest reported low and high trades. They may have happened at different times. A spread can disappear before either order fills.
- **Net** subtracts the buy price and estimated tax from the sale. **Return** divides net by buy price. The [tax model](Sources/ExchangeCore/Model.swift) starts at 2%, rounded down and capped at 5 million gp per item. The model excludes sales below 50 gp and the listed [exemptions](https://oldschool.runescape.wiki/w/Grand_Exchange#Exempt_from_tax). Check the rate, cap and exemption list when game rules change.
- **Age-adjusted profit** starts with net at the buy limit divided by four hours. The multiplier is 100% for the first 90 seconds. It falls linearly to 25% over the next 10,710 seconds. The older trade controls the age. The default filter excludes quotes older than an hour and those with unknown times. Choose **Any age** to see them. Missing times use a 25% weight.
- A triangle marks reported daily volume below three buy limits. The budget skips unknown limits. Concentration adds up the squared shares of the amount spent. A single item scores 100%. This greedy plan does not predict demand or guarantee the best allocation.
- A positive High Alchemy comparison subtracts the buy price and the quoted price of one nature rune. The hourly model assumes at most 1,200 casts or a quarter of the buy limit, whichever is smaller. It excludes the value of your time and assumes a free source of fire runes.

## Network and storage

Every launch starts offline. **Get prices** asks for confirmation before requesting item metadata, recent prices and daily volumes from the [OSRS Wiki price service](https://oldschool.runescape.wiki/w/RuneScape:Real-time_Prices). Manual refresh has a one-minute cooldown after success. Loading a chart makes a separate request with the selected item ID. The service receives normal HTTPS connection information. There is no background polling, analytics, trading, game interaction or player-account access.

Quotes and charts live in memory. Favorites, budget, language, sort order and tax and spending settings stay in local preferences. A failed refresh keeps the previous snapshot and shows a warning. **Use sample data** discards downloaded prices and chart data.

| Action | Shortcut |
| :--- | :--- |
| Market, Watchlist, Budget | ⌘1, ⌘2, ⌘3 |
| Find an item | ⌘F |
| Get prices, refresh or cancel | ⌘R |
| Filters and tax | ⌘, |
| Guide | ⌘/ |

## Origins

This SwiftUI app adapts the calculations from the [original GE Flips plugin](https://github.com/swonyu/salehman-ai-desktop/tree/main/runelite-plugin). Its [BSD 2-Clause notice](Notices/GE-Flips-BSD.txt) is included in the app bundle. The standalone app has its own interface and icon. It is independent of Jagex, RuneLite and the OSRS Wiki. Tests use generated quotes and isolated settings.
