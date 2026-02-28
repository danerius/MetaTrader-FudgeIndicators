//+------------------------------------------------------------------+
//|                                           FudgeFilter.mq5 v0.7   |
//|                                                                   |
//|  Fudge — ER-adaptive Holt-enhanced IIR smoother                  |
//|                                                                   |
//|  v0.7 changes:                                                    |
//|    - Dynamic C2 renamed to Alpha Gain throughout                  |
//|    - Alpha Gain: slope correction coefficient derived from        |
//|      alpha each bar — self-regulating, original concept           |
//|    - Formula: AlphaGain = -0.125 + 1.125 / (1 + alpha/0.125)    |
//|      alpha→0 (chop):   gain→1.0  correction at maximum           |
//|      alpha=0.125:      gain=0.5  classic Holt coefficient         |
//|      alpha=0.5:        gain≈0.1  light touch                      |
//|      alpha→1 (trend):  gain→0.0  correction switches off          |
//+------------------------------------------------------------------+
#property copyright   ""
#property link        ""
#property version     "1.7"
#property description "Fudge Filter v0.7 — ER-adaptive Holt-enhanced IIR smoother"
#property description " "
#property description "Adaptive line that freezes in chop, snaps in trends."
#property description "Toggle DisplayMode to compare Fudge vs raw EMA."
#property description "Gap between the two = how much Fudge is contributing."

#property indicator_chart_window
#property indicator_buffers 2
#property indicator_plots   2

#property indicator_label1  "Fudge"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrWhite
#property indicator_style1  STYLE_SOLID
#property indicator_width1  1

#property indicator_label2  "EMA (pre-Holt)"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrMediumBlue
#property indicator_style2  STYLE_SOLID
#property indicator_width2  2

//+------------------------------------------------------------------+
//| Enums                                                              |
//+------------------------------------------------------------------+
enum ENUM_FUDGE_PRICE
  {
   PRICE_CLOSE_      = 0,  // Close
   PRICE_OPEN_       = 1,  // Open
   PRICE_HIGH_       = 2,  // High
   PRICE_LOW_        = 3,  // Low
   PRICE_MEDIAN_     = 4,  // Median        (High+Low)/2
   PRICE_TYPICAL_    = 5,  // Typical       (High+Low+Close)/3
   PRICE_WEIGHTED_   = 6,  // Weighted      (High+Low+2×Close)/4
   PRICE_TRENDPRICE  = 7,  // Trend Price   Close + K×(Close-Median)
  };

enum ENUM_FUDGE_DISPLAY
  {
   DISPLAY_FUDGE    = 0,  // Fudge (Alpha Gain corrected output)
   DISPLAY_PREHOLT  = 1,  // Pre-Holt EMA (raw adaptive EMA)
  };

//+------------------------------------------------------------------+
//| Inputs                                                             |
//+------------------------------------------------------------------+

input group "━━━ Efficiency Ratio ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
input int    ER_Window   = 35;  // Window │ Forex:25-35 │ Indices/Gold:35-50 │ SOL:50-75 │ BTC:100-150
input double ER_Exponent = 2.0; // Exponent │ 1.0=gentle 1.5=soft 2.0=standard 2.5=firm 3.0=hard

input group "━━━ Price Input ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
input ENUM_FUDGE_PRICE PriceType = PRICE_TRENDPRICE; // Price type fed into the adaptive EMA

input double TrendPrice_Multiplier = 1.0;
//   Trend Price multiplier — only active when Trend Price is selected
//   Formula: Close + K × (Close - (High+Low)/2)
//   ┌─ 0.0  Plain Close (same as selecting Close above)
//   ├─ 0.5  Half projection — subtle directional bias
//   ├─ 1.0  Original formula — default and recommended
//   ├─ 2.0  Double projection — stronger conviction weighting
//   └─ 3.0  Maximum — very aggressive, test on volatile instruments

input group "━━━ Holt Slope Correction ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
input bool   UseAlphaGain    = true; // Alpha Gain │ TRUE=self-regulating │ FALSE=use FixedGain below
input double FixedGain       = 0.1;  // Fixed slope multiplier │ 0.1=subtle 0.5=classic Holt 1.0=max
input int    SlopeSmoothing  = 3;    // Slope smoothing │ 1=raw 3=light(default) 5=moderate 10=heavy

input group "━━━ Display ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
input ENUM_FUDGE_DISPLAY DisplayMode = DISPLAY_FUDGE; // Which line to show on chart
input color  LineColor = clrWhite; // Line colour
input int    LineWidth = 1;        // Line width (1-5)

//+------------------------------------------------------------------+
//| Buffers                                                            |
//+------------------------------------------------------------------+
double FudgeBuffer[];
double EMABuffer[];

double _ema[];
double _slope_buf[];
int    _prev_size = 0;

//+------------------------------------------------------------------+
//| OnInit                                                             |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(ER_Window < 3)
     { Alert("Fudge: ER_Window must be >= 3"); return INIT_PARAMETERS_INCORRECT; }
   if(ER_Exponent <= 0.0)
     { Alert("Fudge: ER_Exponent must be > 0"); return INIT_PARAMETERS_INCORRECT; }
   if(SlopeSmoothing < 1)
     { Alert("Fudge: SlopeSmoothing must be >= 1"); return INIT_PARAMETERS_INCORRECT; }
   if(TrendPrice_Multiplier < 0.0)
     { Alert("Fudge: TrendPrice_Multiplier must be >= 0"); return INIT_PARAMETERS_INCORRECT; }

   SetIndexBuffer(0, FudgeBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, EMABuffer,   INDICATOR_DATA);

   ArraySetAsSeries(FudgeBuffer, false);
   ArraySetAsSeries(EMABuffer,   false);

   if(DisplayMode == DISPLAY_FUDGE)
     {
      PlotIndexSetInteger(0, PLOT_DRAW_TYPE,  DRAW_LINE);
      PlotIndexSetInteger(0, PLOT_LINE_COLOR, LineColor);
      PlotIndexSetInteger(0, PLOT_LINE_WIDTH, LineWidth);
      PlotIndexSetInteger(0, PLOT_LINE_STYLE, STYLE_SOLID);
      PlotIndexSetInteger(1, PLOT_DRAW_TYPE,  DRAW_NONE);
     }
   else
     {
      PlotIndexSetInteger(0, PLOT_DRAW_TYPE,  DRAW_NONE);
      PlotIndexSetInteger(1, PLOT_DRAW_TYPE,  DRAW_LINE);
      PlotIndexSetInteger(1, PLOT_LINE_COLOR, LineColor);
      PlotIndexSetInteger(1, PLOT_LINE_WIDTH, LineWidth);
      PlotIndexSetInteger(1, PLOT_LINE_STYLE, STYLE_SOLID);
     }

   PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, 0.0);
   PlotIndexSetDouble(1, PLOT_EMPTY_VALUE, 0.0);

   int min_bars = ER_Window + SlopeSmoothing + 2;
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, min_bars);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, min_bars);

   _prev_size = 0;
   ArrayFree(_ema);
   ArrayFree(_slope_buf);

   string price_labels[] = {
      "Close","Open","High","Low",
      "Median","Typical","Weighted","TrendPx"
   };
   string tp_str = (PriceType == PRICE_TRENDPRICE)
                   ? StringFormat("×%.1f", TrendPrice_Multiplier) : "";

   string sname = StringFormat("Fudge(ER=%d exp=%.1f %s%s %s sl=%d)",
                               ER_Window, ER_Exponent,
                               price_labels[PriceType], tp_str,
                               UseAlphaGain ? "AG" :
                                 StringFormat("fg=%.1f", FixedGain),
                               SlopeSmoothing);
   IndicatorSetString(INDICATOR_SHORTNAME, sname);
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits);

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| AlphaGain                                                          |
//| Slope correction coefficient derived from alpha each bar.         |
//| Self-regulating: strongest in chop, zero in strong trends.        |
//| Original concept — inspired by Holt exponential smoothing.        |
//+------------------------------------------------------------------+
double AlphaGain(double alpha)
  {
   return -0.125 + 1.125 / (1.0 + (alpha / 0.125));
  }

//+------------------------------------------------------------------+
//| GetPrice                                                           |
//+------------------------------------------------------------------+
double GetPrice(const double &open[], const double &high[],
                const double &low[],  const double &close[], int i)
  {
   switch(PriceType)
     {
      case PRICE_CLOSE_:     return close[i];
      case PRICE_OPEN_:      return open[i];
      case PRICE_HIGH_:      return high[i];
      case PRICE_LOW_:       return low[i];
      case PRICE_MEDIAN_:    return (high[i] + low[i]) / 2.0;
      case PRICE_TYPICAL_:   return (high[i] + low[i] + close[i]) / 3.0;
      case PRICE_WEIGHTED_:  return (high[i] + low[i] + 2.0 * close[i]) / 4.0;
      case PRICE_TRENDPRICE:
         return close[i] + TrendPrice_Multiplier * (close[i] - (high[i] + low[i]) / 2.0);
      default: return close[i];
     }
  }

//+------------------------------------------------------------------+
//| ComputeER                                                          |
//+------------------------------------------------------------------+
double ComputeER(const double &price[], int i, int period)
  {
   if(i < period) return 0.0;
   double direction = MathAbs(price[i] - price[i - period]);
   double noise     = 0.0;
   for(int j = i - period + 1; j <= i; j++)
      noise += MathAbs(price[j] - price[j - 1]);
   if(noise < 1e-10) return 0.0;
   return MathMin(direction / noise, 1.0);
  }

//+------------------------------------------------------------------+
//| ComputeFudge — shared calculation core                             |
//| Called from OnCalculate. Separated for reuse clarity.             |
//+------------------------------------------------------------------+
void ComputeFudge(const double &open[],  const double &high[],
                  const double &low[],   const double &close[],
                  int start, int rates_total)
  {
   for(int i = start; i < rates_total; i++)
     {
      double er    = ComputeER(close, i, ER_Window);
      double alpha = MathPow(er, ER_Exponent);

      double price_in = GetPrice(open, high, low, close, i);

      _ema[i]      = _ema[i-1] + alpha * (price_in - _ema[i-1]);
      EMABuffer[i] = _ema[i];

      _slope_buf[i] = _ema[i-1] - _ema[i-2];

      double smoothed_slope = 0.0;
      int    n_slopes       = 0;
      for(int k = i; k > i - SlopeSmoothing && k >= 0; k--)
        {
         smoothed_slope += _slope_buf[k];
         n_slopes++;
        }
      if(n_slopes > 0) smoothed_slope /= n_slopes;

      double gain    = UseAlphaGain ? AlphaGain(alpha) : FixedGain;
      FudgeBuffer[i] = _ema[i] + gain * smoothed_slope;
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

   int min_bars = ER_Window + SlopeSmoothing + 2;
   if(rates_total < min_bars) return 0;

   if(rates_total > _prev_size)
     {
      int old_size = _prev_size;
      ArrayResize(_ema,       rates_total);
      ArrayResize(_slope_buf, rates_total);

      if(old_size == 0)
        {
         for(int i = 0; i < min_bars && i < rates_total; i++)
           { _ema[i] = close[i]; _slope_buf[i] = 0.0; }
        }
      else
        {
         for(int i = old_size; i < rates_total; i++)
           { _ema[i] = _ema[old_size-1]; _slope_buf[i] = 0.0; }
        }
      _prev_size = rates_total;
     }

   int start = (prev_calculated <= 0)
               ? min_bars
               : MathMax(prev_calculated - 1, min_bars);

   ComputeFudge(open, high, low, close, start, rates_total);

   return rates_total;
  }
//+------------------------------------------------------------------+
