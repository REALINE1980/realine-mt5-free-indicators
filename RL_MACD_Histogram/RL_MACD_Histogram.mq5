//+------------------------------------------------------------------+
//| RL_MACD_Histogram.mq5                                            |
//| MACD を「MACD線・シグナル線の2本線＋ヒストグラム（差）」で表示する |
//| 無料配布用（realine.net）。売買の指示は出さない表示用。棒は「MACD − シグナル」で、MT5 標準 MACD の棒（MACD線そのもの）とは中身が違う。     |
//+------------------------------------------------------------------+
#property copyright "realine.net"
#property link      "https://realine.net/"
#property version   "1.00"
#property description "MACD線・シグナル線の2本線と、その差（MACD−シグナル）のヒストグラム。棒の色: 0より上で拡大=濃い青・縮小=薄い青、0より下で拡大=濃い赤・縮小=薄い赤"
#property indicator_separate_window
#property indicator_buffers 4
#property indicator_plots   3

#property indicator_label1  "ヒストグラム"
#property indicator_type1   DRAW_COLOR_HISTOGRAM
#property indicator_color1  clrDodgerBlue,clrLightSkyBlue,clrTomato,clrLightSalmon
#property indicator_width1  2

#property indicator_label2  "MACD"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrDeepSkyBlue
#property indicator_width2  1

#property indicator_label3  "シグナル"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrOrange
#property indicator_style3  STYLE_DOT
#property indicator_width3  1

#include <MovingAverages.mqh>

enum ENUM_SIGNAL_METHOD { SIG_SMA = 0, SIG_EMA = 1 }; // シグナル線の平均の種類

input int                InpFast     = 12;          // 短期EMAの期間
input int                InpSlow     = 26;          // 長期EMAの期間
input int                InpSignal   = 9;           // シグナルの期間
input ENUM_SIGNAL_METHOD InpSigMode  = SIG_SMA;     // シグナルの平均（SMA=MT5標準と同じ／EMA）
input ENUM_APPLIED_PRICE InpPrice    = PRICE_CLOSE; // 計算に使う価格

double g_hist[], g_color[], g_macd[], g_signal[];
int    g_hFast = INVALID_HANDLE, g_hSlow = INVALID_HANDLE;

int OnInit()
{
   if(InpFast < 1 || InpSlow < 2 || InpSignal < 1 || InpFast >= InpSlow)
   {
      Print("RL_MACD_Histogram: 期間の指定が正しくありません（短期 < 長期、各1以上）");
      return INIT_PARAMETERS_INCORRECT;
   }
   SetIndexBuffer(0, g_hist,   INDICATOR_DATA);
   SetIndexBuffer(1, g_color,  INDICATOR_COLOR_INDEX);
   SetIndexBuffer(2, g_macd,   INDICATOR_DATA);
   SetIndexBuffer(3, g_signal, INDICATOR_DATA);

   const int beginMacd = InpSlow - 1;
   const int beginSig  = beginMacd + InpSignal - 1;
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, beginSig);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, beginMacd);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, beginSig);
   IndicatorSetInteger(INDICATOR_DIGITS, _Digits + 1);
   IndicatorSetString(INDICATOR_SHORTNAME,
      StringFormat("RL MACD(%d,%d,%d%s)", InpFast, InpSlow, InpSignal, InpSigMode == SIG_EMA ? ",EMA" : ""));

   g_hFast = iMA(_Symbol, _Period, InpFast, 0, MODE_EMA, InpPrice);
   g_hSlow = iMA(_Symbol, _Period, InpSlow, 0, MODE_EMA, InpPrice);
   if(g_hFast == INVALID_HANDLE || g_hSlow == INVALID_HANDLE)
   {
      Print("RL_MACD_Histogram: 移動平均を作れませんでした。エラー ", GetLastError());
      return INIT_FAILED;
   }
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(g_hFast != INVALID_HANDLE) IndicatorRelease(g_hFast);
   if(g_hSlow != INVALID_HANDLE) IndicatorRelease(g_hSlow);
}

int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[], const double &open[],
                const double &high[], const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
{
   if(rates_total < InpSlow + InpSignal) return 0;
   if(BarsCalculated(g_hFast) < rates_total || BarsCalculated(g_hSlow) < rates_total) return 0;

   // 再計算の量: 初回は全部、以後は最後の数本だけ
   int toCopy = (prev_calculated > rates_total || prev_calculated <= 0) ? rates_total : rates_total - prev_calculated + 1;
   double fast[], slow[]; // 古い順に入る（ArraySetAsSeries を使わない）
   if(CopyBuffer(g_hFast, 0, 0, toCopy, fast) != toCopy) return 0;
   if(CopyBuffer(g_hSlow, 0, 0, toCopy, slow) != toCopy) return 0;

   const int start = rates_total - toCopy;
   for(int i = 0; i < toCopy; i++)
      g_macd[start + i] = fast[i] - slow[i];
   for(int i = 0; i < InpSlow - 1 && i < rates_total; i++)
      g_macd[i] = 0.0; // 長期EMAが安定する前は計算に使わない

   const int beginMacd = InpSlow - 1;
   if(InpSigMode == SIG_EMA)
      ExponentialMAOnBuffer(rates_total, prev_calculated, beginMacd, InpSignal, g_macd, g_signal);
   else
      SimpleMAOnBuffer(rates_total, prev_calculated, beginMacd, InpSignal, g_macd, g_signal);

   const int beginSig = beginMacd + InpSignal - 1;
   int from = (prev_calculated > 0) ? MathMax(prev_calculated - 1, beginSig) : beginSig;
   for(int i = from; i < rates_total; i++)
   {
      g_hist[i] = g_macd[i] - g_signal[i];
      const double prev = (i > beginSig) ? g_hist[i - 1] : g_hist[i];
      if(g_hist[i] >= 0) g_color[i] = (g_hist[i] >= prev) ? 0 : 1; // 0より上: 拡大=濃い青 / 縮小=薄い青
      else               g_color[i] = (g_hist[i] <= prev) ? 2 : 3; // 0より下: 拡大（より下へ）=濃い赤 / 縮小=薄い赤
   }
   if(prev_calculated == 0)
      for(int i = 0; i < beginSig && i < rates_total; i++) { g_hist[i] = 0.0; g_color[i] = 0; }
   return rates_total;
}
//+------------------------------------------------------------------+
