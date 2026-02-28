# Fudge Filter

**ER-adaptive Holt-enhanced IIR smoother for MetaTrader 5**

Two indicators:
- **FudgeFilter** — adaptive trend filter, plotted on the price chart
- **FudgeSpread** — conviction oscillator, plotted in a separate subwindow

---

## What is it?

Fudge is a self-adjusting trend filter. Unlike a standard moving average where you set a fixed period and it applies the same smoothing to every bar, Fudge measures the quality of the current trend on each bar and adjusts its own behaviour accordingly.

In a strong trend it tracks price closely. In chop and consolidation it freezes and ignores the noise. It does this automatically — no manual switching, no regime detection, no second indicator required.

The result is a line that stays calm when the market is going nowhere and responds decisively when it actually commits to a direction.

---

## How it works — the layers

Fudge is built from four self-adjusting layers stacked on top of each other. Each layer reads the current market conditions and modifies its own behaviour. No layer uses fixed parameters that need to be hand-tuned per instrument.

### Layer 1 — Efficiency Ratio (ER)

The Efficiency Ratio, originally from Perry Kaufman's KAMA indicator, measures how efficiently price is moving. It compares the net displacement over a lookback window against the total path travelled:

```
ER = |Close[i] - Close[i-period]| / Sum(|Close[j] - Close[j-1]|)
```

- `ER = 1.0` — price moved perfectly in one direction, maximum trend efficiency
- `ER = 0.0` — price went nowhere despite a lot of movement, pure chop

### Layer 2 — Adaptive Alpha

The ER is raised to a user-defined exponent and used as the smoothing coefficient (alpha) for the EMA step:

```
alpha = ER ^ Exponent
```

- High ER → alpha approaches 1.0 → EMA tracks price closely
- Low ER  → alpha approaches 0.0 → EMA freezes

The exponent controls the sharpness of the transition between tracking and freezing. Higher values make the filter more selective.

### Layer 3 — Trend Price

Instead of feeding raw Close into the EMA, Fudge optionally uses a conviction-weighted price input:

```
Trend Price = Close + K × (Close − (High+Low)/2)
```

This measures where the close landed relative to the bar's midpoint and projects that same displacement beyond the close. A bar that closes near its high pushes the input above close — bullish conviction. A bar that closes near its low pushes it below — bearish conviction. A doji where close equals the midpoint adds nothing.

The multiplier K controls the strength of this effect. At K=0 it reduces to plain Close. At K=1 it is the original formula. Above K=1 the conviction weighting is amplified.

Eight price types are available: Close, Open, High, Low, Median, Typical, Weighted, and Trend Price.

### Layer 4 — Alpha Gain (Holt slope correction)

A standard Holt exponential smoother applies a fixed slope correction coefficient to reduce lag. Fudge replaces the fixed coefficient with one that is derived from alpha each bar:

```
AlphaGain = -0.125 + 1.125 / (1 + alpha/0.125)
```

Behaviour:
- `alpha → 0` (chop)  : gain → 1.0 — correction at maximum, lag fully removed
- `alpha = 0.125`     : gain = 0.5 — classic Holt coefficient
- `alpha → 1` (trend) : gain → 0.0 — correction switches off, filter tracks freely

In a strong trend the filter doesn't need lag compensation because alpha is already high and the EMA is tracking closely. In chop the filter has effectively stopped and the slope correction keeps it pointing in the right direction without overshooting.

Alpha Gain is an original concept inspired by Holt exponential smoothing.

---

## FudgeSpread

FudgeSpread plots the difference between two independent Fudge instances with different price inputs:

```
Spread = Fudge(Price A) − Fudge(Price B)
```

Both sides are independently configurable from the full price menu. The default comparison is Trend Price vs Close, which measures bar-level directional conviction:

- **Spread > 0** — bars consistently closing near their highs — bullish conviction
- **Spread < 0** — bars consistently closing near their lows — bearish conviction
- **Spread ≈ 0** — closes near bar midpoint — no meaningful conviction
- **Divergence** — price moving in one direction while spread moves the other — potential false or exhausted move

A gold signal line (SMA of the spread) is overlaid. Crossings of the signal line through zero are conviction flip signals.

---

## Gain Killers

Any trading strategy has structural costs that erode returns regardless of signal quality. Know these before choosing an instrument:

| Gain Killer | Description |
|---|---|
| **Gap tax** | Return lost to price gaps during market closure. Worst on indices (16hr/day dark), significant on commodities, minor on forex, zero on crypto. |
| **Spread cost** | Bid/ask spread paid on every entry and exit. Measured as % of typical move. |
| **Slippage** | Difference between expected and actual fill price. Grows with position size. |
| **Swap** | Overnight financing charge on leveraged positions. Accumulates on long holds. |
| **Volatility decay** | Drag created by volatility on leveraged or compounding strategies. |

### Instrument suitability

| Instrument | Session | Gap risk | Recommended |
|---|---|---|---|
| Crypto (BTC, SOL) | 24/7 | None | ✓ Ideal |
| Forex (GBP/JPY, EUR/USD) | 24/5 | Weekend only, small | ✓ Good |
| Gold, Crude Oil | 23hrs/5 | Daily + weekend | ⚠ Moderate |
| Indices (DAX, SPX) | ~8hrs/5 | Large daily gaps | ✗ Avoid |

Crypto's uninterrupted trading is a structural edge for a trend-following filter of this type. The filter state is never interrupted by a market closure, and gap-driven false signals are eliminated entirely.

---

## Parameters

### FudgeFilter

| Parameter | Default | Description |
|---|---|---|
| `ER_Window` | 35 | Lookback period for Efficiency Ratio. Forex: 25–35. Gold/DAX: 35–50. SOL: 50–75. BTC: 100–150. |
| `ER_Exponent` | 2.0 | Sharpness of alpha transition. 1.0=gentle 1.5=soft 2.0=standard 2.5=firm 3.0=hard. |
| `PriceType` | Trend Price | Price input fed into the adaptive EMA. |
| `TrendPrice_Multiplier` | 1.0 | Conviction projection strength. 0.0=plain Close. 1.0=original formula. 2.0=amplified. |
| `UseAlphaGain` | true | Self-regulating slope correction. FALSE uses FixedGain instead. |
| `FixedGain` | 0.1 | Fixed slope multiplier. Only active when UseAlphaGain=false. 0.5=classic Holt. |
| `SlopeSmoothing` | 3 | Bars over which slope is averaged before correction. Reduces jitter from ER spikes. 1=raw. |
| `DisplayMode` | Fudge | Show Fudge line or pre-correction EMA. Pre-correction mode useful for comparing the effect of Alpha Gain. |
| `LineColor` | White | Line colour. |
| `LineWidth` | 1 | Line width 1–5. |

### FudgeSpread

| Parameter | Default | Description |
|---|---|---|
| `ER_Window` | 35 | Shared ER lookback for both instances. |
| `ER_Exponent` | 2.0 | Shared exponent for both instances. |
| `PriceType_A` | Trend Price | Price type for instance A (numerator). |
| `TrendMult_A` | 1.0 | Trend Price multiplier for side A. |
| `PriceType_B` | Close | Price type for instance B (denominator). |
| `TrendMult_B` | 1.0 | Trend Price multiplier for side B. |
| `UseAlphaGain` | true | Shared slope correction mode. |
| `FixedGain` | 0.1 | Shared fixed gain fallback. |
| `SlopeSmoothing` | 3 | Shared slope smoothing. |
| `ShowSignal` | true | Show smoothed signal line. |
| `SignalPeriod` | 9 | SMA period for signal line. |
| `BullColor` | MediumSeaGreen | Histogram colour for positive spread. |
| `BearColor` | IndianRed | Histogram colour for negative spread. |
| `SignalColor` | Gold | Signal line colour. |

---

## Recommended starting parameters

These were derived from simulation across multiple instruments and timeframes. Use as a starting point and adjust from there.

| Instrument | ER_Window | ER_Exponent | Notes |
|---|---|---|---|
| EUR/USD | 25–35 | 1.5 | Very quiet, rare signals |
| GBP/JPY | 35 | 1.5 | Good frequency and return |
| USD/CHF | 35 | 1.5 | Active, SNB spike aware |
| Gold | 35–50 | 2.0 | Daily gap caution |
| Crude Oil | 35–50 | 2.0 | OPEC event risk |
| SOL/USD | 50–75 | 2.5 | Higher volatility |
| BTC/USD | 100–150 | 2.0 | Sniper mode — few trades, high win rate |

---


## Installation

1. Copy `FudgeFilter.mq5` and `FudgeSpread.mq5` to your MT5 Indicators folder:
   ```
   [MT5 data folder]/MQL5/Indicators/
   ```
   To find the folder: in MT5 go to **File → Open Data Folder**, then navigate to `MQL5/Indicators/`

2. In the MT5 Navigator panel, right-click **Indicators** and select **Refresh**

3. Drag onto chart — FudgeFilter onto the price chart, FudgeSpread onto any chart (creates its own subwindow automatically)

No MetaEditor or manual compilation required. MT5 compiles on first use.

---

## Porting to other platforms

Both indicators are self-contained. All logic is in a single file with no external dependencies.

The core algorithm in pseudocode:

```
For each bar i (oldest to newest):

  1. ER = |close[i] - close[i-window]| / sum(|close[j]-close[j-1]|, window)
  2. alpha = ER ^ exponent
  3. price_in = close[i] + K * (close[i] - (high[i]+low[i])/2)
  4. ema[i] = ema[i-1] + alpha * (price_in - ema[i-1])
  5. slope = mean(ema[i-1]-ema[i-2], ..., smoothing bars back)
  6. gain = -0.125 + 1.125 / (1 + alpha/0.125)
  7. output[i] = ema[i] + gain * slope
```

Key implementation note for MQL5 ports: use `ArraySetAsSeries(array, false)` on all input and output arrays so that index 0 = oldest bar throughout. Mixing series conventions (newest-first vs oldest-first) is the most common source of lookahead bugs in MQL5 indicators.

---

## Credits

- **Efficiency Ratio and KAMA** — Perry Kaufman, *Smarter Trading* (1995)
- **Holt exponential smoothing** — Charles Holt (1957) — inspiration for the slope correction concept
- **Alpha Gain** — original concept by the author. Derives the slope correction coefficient dynamically from alpha each bar rather than using a fixed value.
- **Trend Price** — original concept by the author. Conviction-weighted price input based on close position relative to bar midpoint.

---

## License

MIT License. Free to use, modify, and distribute. Attribution appreciated but not required.

If you port this to TradingView Pine Script, Python, NinjaTrader, or any other platform, a link back to this repository would be welcome.

---

## Signal line smoothers (FudgeSpread)

The gold signal line on FudgeSpread can be smoothed six different ways. Each has a distinct character suited to different trading styles.

| Smoother | Character | Best for |
|---|---|---|
| **SMA** | Equal weight, sluggish, familiar | Baseline reference |
| **EMA** | Recency weighted, standard | General use |
| **Alpha-EMA** | EMA + Alpha Gain slope correction — reduces lag using the same self-regulating gain formula as the main filter | Responsive but smooth |
| **KAMA** | ER-adaptive, freezes in chop, tracks in trends | Ranging markets |
| **VIDYA** | CMO-adaptive, calmest of the adaptive smoothers | Noisy spreads |
| **Fudge** | Full Fudge logic on the spread series — ER measured on spread itself, Alpha Gain applied | Most self-consistent |

**Alpha-EMA** is the default. It applies the Alpha Gain slope correction to a standard EMA, giving a signal line that is faster than plain EMA without the choppiness of a raw spread. The gain is derived from the fixed EMA alpha (period-based) rather than the live ER, making it predictable and stable.

**Fudge on spread** is the most philosophically consistent option — the same adaptive logic that filters price also filters the signal. In practice it produces the calmest signal line during consolidation and the most responsive during conviction moves.

---

## Disclaimer

This software is provided for educational and informational purposes only. It is not financial advice and should not be treated as such.

Trading financial instruments including forex, cryptocurrencies, and commodities involves substantial risk of loss and is not suitable for all investors. Past performance, including any backtest results shown or referenced, is not indicative of future results. Simulated results have inherent limitations and do not represent actual trading.

The authors of this software accept no responsibility for any financial losses incurred through its use. You are solely responsible for your own trading decisions.

Always test thoroughly on a demo account before risking real capital.
