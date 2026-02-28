//+------------------------------------------------------------------+
//|                                         FudgeSpread.mq5 v0.5     |
//|                                                                   |
//|  Fudge Spread — conviction oscillator                             |
//|                                                                   |
//|  Spread = Fudge(Price A) − Fudge(Price B)                        |
//|                                                                   |
//|  Both sides independently configurable from the full price menu. |
//|  Default: Fudge(Trend Price) − Fudge(Close)                      |
//|                                                                   |
//|  Signal line smoothing options:                                   |
//|    SMA       — simple moving average (baseline)                   |
//|    EMA       — exponential, recency weighted                      |
//|    Alpha-EMA — EMA + Alpha Gain slope correction (original)       |
//|    KAMA      — ER-adaptive (Perry Kaufman)                        |
//|    VIDYA     — CMO-adaptive (calmest)                             |
//|    Fudge     — full adaptive + Alpha Gain on spread series        |
//|                                                                   |
//|  v0.5 changes:                                                    |
//|    - Six signal line smoothing options                            |
//|    - Alpha-EMA: EMA with Alpha Gain slope correction              |
//|    - KAMA, VIDYA, Fudge applied to spread series                 |
//|    - Signal smoother shown in Data Window short name              |
//+------------------------------------------------------------------+
#property copyright   ""
#property link        ""
#property version     "1.4"
#property description "Fudge Spread v0.5 — conviction oscillator"
#property description " "
#property description "Spread = Fudge(Price A) − Fudge(Price B)"
#property description " "
#property description "Positive: Price A filter above Price B filter."
#property description "Negative: Price A filter below Price B filter."
#property description "Divergence from price direction = weak or false move."

#property indicator_separate_window
#property indicator_buffers 3
#property indicator_plots   2

#property indicator_label1  "Spread"
#property indicator_type1   DRAW_COLOR_HISTOGRAM
#property indicator_style1  STYLE_SOLID
#property indicator_width1  2

#property indicator_label2  "Signal"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrGold
#property indicator_style2  STYLE_SOLID
#property indicator_width2  1

#property indicator_level1     0.0
#property indicator_levelcolor clrDimGray
#property indicator_levelstyle STYLE_DOT
#property indicator_levelwidth 1

//+------------------------------------------------------------------+
//| Enums                                                              |
//+------------------------------------------------------------------+
enum ENUM_SPREAD_PRICE
  {
   SP_CLOSE      = 0,  // Close
   SP_OPEN       = 1,  // Open
   SP_HIGH       = 2,  // High
   SP_LOW        = 3,  // Low
   SP_MEDIAN     = 4,  // Median        (High+Low)/2
   SP_TYPICAL    = 5,  // Typical       (High+Low+Close)/3
   SP_WEIGHTED   = 6,  // Weighted      (High+Low+2×Close)/4
   SP_TRENDPRICE = 7,  // Trend Price   Close + K×(Close−Median)
  };

enum ENUM_SIGNAL_SMOOTHER
  {
   SIG_SMA       = 0,  // SMA        — simple moving average
   SIG_EMA       = 1,  // EMA        — exponential, recency weighted
   SIG_ALPHAEMA  = 2,  // Alpha-EMA  — EMA + Alpha Gain slope correction
   SIG_KAMA      = 3,  // KAMA       — ER-adaptive (Kaufman)
   SIG_VIDYA     = 4,  // VIDYA      — CMO-adaptive, calmest
   SIG_FUDGE     = 5,  // Fudge      — full adaptive + Alpha Gain on spread
  };

//+------------------------------------------------------------------+
//| Inputs                                                             |
//+------------------------------------------------------------------+

input group "━━━ Efficiency Ratio (shared by both instances) ━━━━━━━━"
input int    ER_Window   = 35;  // Window │ Forex:25-35 │ Indices/Gold:35-50 │ SOL:50-75 │ BTC:100-150
input double ER_Exponent = 2.0; // Exponent │ 1.0=gentle 1.5=soft 2.0=standard 2.5=firm 3.0=hard

input group "━━━ Price A — Fudge instance A (numerator) ━━━━━━━━━━━━"
input ENUM_SPREAD_PRICE PriceType_A = SP_TRENDPRICE; // Price type for instance A
input double            TrendMult_A = 1.0;
//   Trend Price multiplier for side A — only active when Trend Price selected
//   Formula: Close + K × (Close − (High+Low)/2)
//   0.0=plain Close  0.5=subtle  1.0=original  2.0=amplified  3.0=maximum

input group "━━━ Price B — Fudge instance B (denominator) ━━━━━━━━━━"
input ENUM_SPREAD_PRICE PriceType_B = SP_CLOSE; // Price type for instance B
input double            TrendMult_B = 1.0;
//   Trend Price multiplier for side B — only active when Trend Price selected

input group "━━━ Holt Slope Correction (shared by both instances) ━━━"
input bool   UseAlphaGain   = true; // Alpha Gain │ TRUE=self-regulating │ FALSE=use FixedGain
input double FixedGain      = 0.1;  // Fixed slope multiplier │ 0.1=subtle 0.5=classic Holt 1.0=max
input int    SlopeSmoothing = 3;    // Slope smoothing │ 1=raw 3=light(default) 5=moderate 10=heavy

input group "━━━ Signal Line ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
input bool                 ShowSignal    = true;         // Show signal line
input ENUM_SIGNAL_SMOOTHER SignalSmoother= SIG_ALPHAEMA; // Signal smoother type
input int                  SignalPeriod  = 9;            // Signal smoother period

input group "━━━ Display ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
input color  BullColor   = clrMediumSeaGreen; // Histogram colour — positive spread
input color  BearColor   = clrIndianRed;      // Histogram colour — negative spread
input color  SignalColor = clrGold;           // Signal line colour
input int    SignalWidth = 1;                 // Signal line width (1-5)

//+------------------------------------------------------------------+
//| Buffers                                                            |
//+------------------------------------------------------------------+
double SpreadBuffer[];
double SpreadColorBuffer[];
double SignalBuffer[];

//── Spread Fudge instances ────────────────────────────────────────
double _ema_a[];    double _slope_a[];
double _ema_b[];    double _slope_b[];

//── Signal smoother internal state ───────────────────────────────
double _sig_ema[];       // EMA / Alpha-EMA state
double _sig_slope[];     // Alpha-EMA slope buffer
double _sig_kama[];      // KAMA state
double _sig_vidya[];     // VIDYA state
double _sig_fudge_ema[]; // Fudge-on-spread EMA state
double _sig_fudge_sl[];  // Fudge-on-spread slope buffer

int _prev_size = 0;

//+------------------------------------------------------------------+
//| OnInit                                                             |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(ER_Window < 3)
     { Alert("FudgeSpread: ER_Window must be >= 3"); return INIT_PARAMETERS_INCORRECT; }
   if(ER_Exponent <= 0.0)
     { Alert("FudgeSpread: ER_Exponent must be > 0"); return INIT_PARAMETERS_INCORRECT; }
   if(SlopeSmoothing < 1)
     { Alert("FudgeSpread: SlopeSmoothing must be >= 1"); return INIT_PARAMETERS_INCORRECT; }
   if(TrendMult_A < 0.0 || TrendMult_B < 0.0)
     { Alert("FudgeSpread: TrendPrice multipliers must be >= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(SignalPeriod < 2)
     { Alert("FudgeSpread: SignalPeriod must be >= 2"); return INIT_PARAMETERS_INCORRECT; }

   SetIndexBuffer(0, SpreadBuffer,      INDICATOR_DATA);
   SetIndexBuffer(1, SpreadColorBuffer, INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, SignalBuffer,      INDICATOR_DATA);

   ArraySetAsSeries(SpreadBuffer,      false);
   ArraySetAsSeries(SpreadColorBuffer, false);
   ArraySetAsSeries(SignalBuffer,      false);

   PlotIndexSetInteger(0, PLOT_DRAW_TYPE,  DRAW_COLOR_HISTOGRAM);
   PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 2);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 0, BullColor);
   PlotIndexSetInteger(0, PLOT_LINE_COLOR, 1, BearColor);
   PlotIndexSetDouble (0, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   PlotIndexSetInteger(1, PLOT_DRAW_TYPE,
                       ShowSignal ? DRAW_LINE : DRAW_NONE);
   PlotIndexSetInteger(1, PLOT_LINE_COLOR, SignalColor);
   PlotIndexSetInteger(1, PLOT_LINE_WIDTH, SignalWidth);
   PlotIndexSetInteger(1, PLOT_LINE_STYLE, STYLE_SOLID);
   PlotIndexSetDouble (1, PLOT_EMPTY_VALUE, EMPTY_VALUE);

   int min_bars = ER_Window + SlopeSmoothing + SignalPeriod + 2;
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, min_bars);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, min_bars);

   _prev_size = 0;
   ArrayFree(_ema_a);        ArrayFree(_slope_a);
   ArrayFree(_ema_b);        ArrayFree(_slope_b);
   ArrayFree(_sig_ema);      ArrayFree(_sig_slope);
   ArrayFree(_sig_kama);     ArrayFree(_sig_vidya);
   ArrayFree(_sig_fudge_ema);ArrayFree(_sig_fudge_sl);

   //── Short name ────────────────────────────────────────────────
   string price_labels[] = {
      "Close","Open","High","Low",
      "Median","Typical","Weighted","TrendPx"
   };
   string sig_labels[] = {
      "SMA","EMA","AlphaEMA","KAMA","VIDYA","Fudge"
   };
   string label_a = price_labels[PriceType_A];
   string label_b = price_labels[PriceType_B];
   if(PriceType_A == SP_TRENDPRICE)
      label_a = StringFormat("TrendPx×%.1f", TrendMult_A);
   if(PriceType_B == SP_TRENDPRICE)
      label_b = StringFormat("TrendPx×%.1f", TrendMult_B);

   string sname = StringFormat(
      "FudgeSpread(%s−%s ER=%d exp=%.1f %s sl=%d sig=%s(%d))",
      label_a, label_b,
      ER_Window, ER_Exponent,
      UseAlphaGain ? "AG" : StringFormat("fg=%.1f",FixedGain),
      SlopeSmoothing,
      sig_labels[SignalSmoother], SignalPeriod);
   IndicatorSetString(INDICATOR_SHORTNAME, sname);
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits + 2);

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| AlphaGain                                                          |
//+------------------------------------------------------------------+
double AlphaGain(double alpha)
  {
   return -0.125 + 1.125 / (1.0 + (alpha / 0.125));
  }

//+------------------------------------------------------------------+
//| GetPrice                                                           |
//+------------------------------------------------------------------+
double GetPrice(ENUM_SPREAD_PRICE ptype, double mult,
                const double &open[], const double &high[],
                const double &low[],  const double &close[], int i)
  {
   switch(ptype)
     {
      case SP_CLOSE:      return close[i];
      case SP_OPEN:       return open[i];
      case SP_HIGH:       return high[i];
      case SP_LOW:        return low[i];
      case SP_MEDIAN:     return (high[i] + low[i]) * 0.5;
      case SP_TYPICAL:    return (high[i] + low[i] + close[i]) / 3.0;
      case SP_WEIGHTED:   return (high[i] + low[i] + 2.0*close[i]) * 0.25;
      case SP_TRENDPRICE:
         return close[i] + mult * (close[i] - (high[i]+low[i])*0.5);
      default: return close[i];
     }
  }

//+------------------------------------------------------------------+
//| ComputeER — works on any double series                             |
//+------------------------------------------------------------------+
double ComputeER(const double &series[], int i, int period)
  {
   if(i < period) return 0.0;
   double direction = MathAbs(series[i] - series[i-period]);
   double noise     = 0.0;
   for(int j = i-period+1; j <= i; j++)
      noise += MathAbs(series[j] - series[j-1]);
   if(noise < 1e-10) return 0.0;
   return MathMin(direction/noise, 1.0);
  }

//+------------------------------------------------------------------+
//| StepFudge — advance one Fudge instance one bar                    |
//+------------------------------------------------------------------+
double StepFudge(double &ema[], double &slope_buf[],
                 double price_in, double alpha, int i)
  {
   ema[i]       = ema[i-1] + alpha * (price_in - ema[i-1]);
   slope_buf[i] = ema[i-1] - ema[i-2];

   double smoothed = 0.0; int n = 0;
   for(int k = i; k > i-SlopeSmoothing && k >= 0; k--)
     { smoothed += slope_buf[k]; n++; }
   if(n > 0) smoothed /= n;

   double gain = UseAlphaGain ? AlphaGain(alpha) : FixedGain;
   return ema[i] + gain * smoothed;
  }

//+------------------------------------------------------------------+
//| StepSignal — advance signal smoother one bar                      |
//| Uses SpreadBuffer[i] which must already be written before calling |
//+------------------------------------------------------------------+
double StepSignal(int i)
  {
   double s = SpreadBuffer[i];

   switch(SignalSmoother)
     {
      //── SMA ──────────────────────────────────────────────────
      case SIG_SMA:
        {
         double sum = 0.0; int n = 0;
         for(int k = i; k > i-SignalPeriod && k >= 0; k--)
           { sum += SpreadBuffer[k]; n++; }
         return (n > 0) ? sum/n : s;
        }

      //── EMA ──────────────────────────────────────────────────
      case SIG_EMA:
        {
         double alpha = 2.0 / (SignalPeriod + 1.0);
         _sig_ema[i]  = _sig_ema[i-1] + alpha * (s - _sig_ema[i-1]);
         return _sig_ema[i];
        }

      //── Alpha-EMA ─────────────────────────────────────────────
      //   EMA step with fixed alpha, then Alpha Gain slope correction.
      //   Reduces lag in the signal line the same way Fudge reduces
      //   lag in the price filter — using the same self-regulating
      //   gain formula but driven by a fixed alpha from the period.
      case SIG_ALPHAEMA:
        {
         double alpha     = 2.0 / (SignalPeriod + 1.0);
         _sig_ema[i]      = _sig_ema[i-1] + alpha * (s - _sig_ema[i-1]);
         _sig_slope[i]    = _sig_ema[i-1] - _sig_ema[i-2];
         double sm = 0.0; int n = 0;
         for(int k = i; k > i-SlopeSmoothing && k >= 0; k--)
           { sm += _sig_slope[k]; n++; }
         if(n > 0) sm /= n;
         return _sig_ema[i] + AlphaGain(alpha) * sm;
        }

      //── KAMA ─────────────────────────────────────────────────
      //   ER-adaptive alpha, squared for selectivity.
      //   Freezes strongly in chop, tracks in trends.
      case SIG_KAMA:
        {
         double fast_a = 2.0/(2.0+1.0);    // fast period = 2
         double slow_a = 2.0/(30.0+1.0);   // slow period = 30
         double er     = ComputeER(SpreadBuffer, i, SignalPeriod);
         double sc     = er*(fast_a-slow_a)+slow_a;
         double alpha  = sc*sc;
         _sig_kama[i]  = _sig_kama[i-1] + alpha*(s - _sig_kama[i-1]);
         return _sig_kama[i];
        }

      //── VIDYA ─────────────────────────────────────────────────
      //   CMO-based efficiency drives alpha.
      //   Calmer than KAMA — stays smoothed longer in mixed conditions.
      case SIG_VIDYA:
        {
         double fast_a = 2.0/(2.0+1.0);
         double slow_a = 2.0/(30.0+1.0);
         double ups=0., downs=0.;
         for(int k = i; k > i-SignalPeriod && k > 0; k--)
           {
            double diff = SpreadBuffer[k] - SpreadBuffer[k-1];
            if(diff > 0) ups   += diff;
            else         downs -= diff;
           }
         double denom = ups + downs;
         double cmo   = (denom > 1e-10) ? MathAbs(ups-downs)/denom : 0.0;
         double alpha = cmo*(fast_a-slow_a)+slow_a;
         _sig_vidya[i]= _sig_vidya[i-1]+alpha*(s-_sig_vidya[i-1]);
         return _sig_vidya[i];
        }

      //── Fudge on spread ───────────────────────────────────────
      //   Full Fudge logic applied to the spread series itself.
      //   ER is measured on the spread — adapts to spread momentum.
      //   Alpha Gain reduces lag when spread is trending.
      //   Most self-consistent option: same adaptive logic throughout.
      case SIG_FUDGE:
        {
         double er    = ComputeER(SpreadBuffer, i, SignalPeriod);
         double alpha = MathPow(er, ER_Exponent);
         _sig_fudge_ema[i]  = _sig_fudge_ema[i-1]
                               + alpha*(s - _sig_fudge_ema[i-1]);
         _sig_fudge_sl[i]   = _sig_fudge_ema[i-1] - _sig_fudge_ema[i-2];
         double sm = 0.0; int n = 0;
         for(int k = i; k > i-SlopeSmoothing && k >= 0; k--)
           { sm += _sig_fudge_sl[k]; n++; }
         if(n > 0) sm /= n;
         double gain = UseAlphaGain ? AlphaGain(alpha) : FixedGain;
         return _sig_fudge_ema[i] + gain*sm;
        }

      default: return s;
     }
  }

//+------------------------------------------------------------------+
//| OnCalculate                                                        |
//+------------------------------------------------------------------+
int OnCalculate(const int      rates_total,
                const int      prev_calculated,
                const datetime &time[],
                const double   &open[],
                const double   &high[],
                const double   &low[],
                const double   &close[],
                const long     &tick_volume[],
                const long     &volume[],
                const int      &spread[])
  {
   ArraySetAsSeries(open,        false);
   ArraySetAsSeries(high,        false);
   ArraySetAsSeries(low,         false);
   ArraySetAsSeries(close,       false);
   ArraySetAsSeries(time,        false);
   ArraySetAsSeries(tick_volume, false);
   ArraySetAsSeries(volume,      false);
   ArraySetAsSeries(spread,      false);

   int min_bars = ER_Window + SlopeSmoothing + SignalPeriod + 2;
   if(rates_total < min_bars) return 0;

   //── Grow all arrays preserving state ──────────────────────────
   if(rates_total > _prev_size)
     {
      int old = _prev_size;
      ArrayResize(_ema_a,         rates_total);
      ArrayResize(_slope_a,       rates_total);
      ArrayResize(_ema_b,         rates_total);
      ArrayResize(_slope_b,       rates_total);
      ArrayResize(_sig_ema,       rates_total);
      ArrayResize(_sig_slope,     rates_total);
      ArrayResize(_sig_kama,      rates_total);
      ArrayResize(_sig_vidya,     rates_total);
      ArrayResize(_sig_fudge_ema, rates_total);
      ArrayResize(_sig_fudge_sl,  rates_total);

      if(old == 0)
        {
         for(int i = 0; i < min_bars && i < rates_total; i++)
           {
            _ema_a[i]=close[i];   _slope_a[i]=0.0;
            _ema_b[i]=close[i];   _slope_b[i]=0.0;
            _sig_ema[i]=0.0;      _sig_slope[i]=0.0;
            _sig_kama[i]=0.0;     _sig_vidya[i]=0.0;
            _sig_fudge_ema[i]=0.0;_sig_fudge_sl[i]=0.0;
            SpreadBuffer[i]=0.0;  SpreadColorBuffer[i]=0;
           }
        }
      else
        {
         for(int i = old; i < rates_total; i++)
           {
            _ema_a[i]=_ema_a[old-1];               _slope_a[i]=0.0;
            _ema_b[i]=_ema_b[old-1];               _slope_b[i]=0.0;
            _sig_ema[i]=_sig_ema[old-1];           _sig_slope[i]=0.0;
            _sig_kama[i]=_sig_kama[old-1];         _sig_vidya[i]=_sig_vidya[old-1];
            _sig_fudge_ema[i]=_sig_fudge_ema[old-1];_sig_fudge_sl[i]=0.0;
           }
        }
      _prev_size = rates_total;
     }

   int start = (prev_calculated <= 0)
               ? min_bars
               : MathMax(prev_calculated-1, min_bars);

   for(int i = start; i < rates_total; i++)
     {
      //── Shared ER + alpha for price filtering ─────────────────
      double er    = ComputeER(close, i, ER_Window);
      double alpha = MathPow(er, ER_Exponent);

      //── Price inputs ──────────────────────────────────────────
      double price_a = GetPrice(PriceType_A, TrendMult_A,
                                open, high, low, close, i);
      double price_b = GetPrice(PriceType_B, TrendMult_B,
                                open, high, low, close, i);

      //── Both Fudge instances ──────────────────────────────────
      double fudge_a = StepFudge(_ema_a, _slope_a, price_a, alpha, i);
      double fudge_b = StepFudge(_ema_b, _slope_b, price_b, alpha, i);

      //── Spread — written before StepSignal ────────────────────
      double s             = fudge_a - fudge_b;
      SpreadBuffer[i]      = s;
      SpreadColorBuffer[i] = (s >= 0.0) ? 0 : 1;

      //── Signal — smoothed spread ──────────────────────────────
      SignalBuffer[i] = StepSignal(i);
     }

   return rates_total;
  }
//+------------------------------------------------------------------+
