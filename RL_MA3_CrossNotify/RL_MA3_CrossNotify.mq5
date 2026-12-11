//+------------------------------------------------------------------+
//| RL_MA3_CrossNotify.mq5                                           |
//| 移動平均線3本（短期・中期・長期）と、クロスの知らせ               |
//| 知らせ: MT5 のアラート / スマホのプッシュ通知（MT5 の設定が必要）  |
//| 無料配布用（realine.net）。売買の指示は出さない（クロスを知らせるだけ）。     |
//+------------------------------------------------------------------+
#property copyright "realine.net"
#property link      "https://realine.net/"
#property version   "1.00"
#property description "移動平均線3本と、足が確定した時のクロスの知らせ（アラート・スマホ通知）"
#property indicator_chart_window
#property indicator_buffers 3
#property indicator_plots   3
#property indicator_label1  "短期MA"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrGold
#property indicator_width1  1
#property indicator_label2  "中期MA"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrDeepSkyBlue
#property indicator_width2  1
#property indicator_label3  "長期MA"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrMagenta
#property indicator_width3  2

enum ENUM_CROSS_PAIR
{
   CROSS_SHORT_MID  = 0, // 短期×中期
   CROSS_MID_LONG   = 1, // 中期×長期
   CROSS_SHORT_LONG = 2, // 短期×長期
   CROSS_ALL        = 3  // すべての組み合わせ
};

input int                InpShort    = 5;                // 短期の期間
input int                InpMid      = 20;               // 中期の期間
input int                InpLong     = 75;               // 長期の期間
input ENUM_MA_METHOD     InpMethod   = MODE_EMA;         // 平均の種類（SMA/EMA など）
input ENUM_APPLIED_PRICE InpPrice    = PRICE_CLOSE;      // 計算に使う価格
input ENUM_CROSS_PAIR    InpPair     = CROSS_SHORT_MID;  // 知らせるクロスの組み合わせ
input bool               InpAlert    = true;             // MT5 のアラートを出す
input bool               InpPush     = false;            // スマホにプッシュ通知を送る（MT5 で MetaQuotes ID の設定が必要）

double g_s[], g_m[], g_l[];
int    g_h[3] = { INVALID_HANDLE, INVALID_HANDLE, INVALID_HANDLE };
datetime g_lastNotified = 0; // 同じ足で2回知らせないため

int OnInit()
{
   if(InpShort < 1 || InpShort >= InpMid || InpMid >= InpLong)
   {
      Print("RL_MA3_CrossNotify: 期間は 1 ≦ 短期 < 中期 < 長期 にしてください");
      return INIT_PARAMETERS_INCORRECT;
   }
   SetIndexBuffer(0, g_s, INDICATOR_DATA);
   SetIndexBuffer(1, g_m, INDICATOR_DATA);
   SetIndexBuffer(2, g_l, INDICATOR_DATA);
   PlotIndexSetInteger(0, PLOT_DRAW_BEGIN, InpShort - 1);
   PlotIndexSetInteger(1, PLOT_DRAW_BEGIN, InpMid - 1);
   PlotIndexSetInteger(2, PLOT_DRAW_BEGIN, InpLong - 1);
   IndicatorSetString(INDICATOR_SHORTNAME, StringFormat("RL MA3(%d,%d,%d)", InpShort, InpMid, InpLong));

   const int periods[3] = { InpShort, InpMid, InpLong };
   for(int k = 0; k < 3; k++)
   {
      g_h[k] = iMA(_Symbol, _Period, periods[k], 0, InpMethod, InpPrice);
      if(g_h[k] == INVALID_HANDLE)
      {
         Print("RL_MA3_CrossNotify: 移動平均を作れませんでした。エラー ", GetLastError());
         return INIT_FAILED;
      }
   }
   // 読み込んだ時点の最後の確定足では知らせない（過去のクロスを今の知らせと誤解させないため）
   g_lastNotified = iTime(_Symbol, _Period, 1);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   for(int k = 0; k < 3; k++)
      if(g_h[k] != INVALID_HANDLE) IndicatorRelease(g_h[k]);
}

// a が b を上抜け=+1 / 下抜け=-1 / なし=0（i-1 から i の間）
int CrossDir(const double &a[], const double &b[], const int i)
{
   if(a[i - 1] == EMPTY_VALUE || b[i - 1] == EMPTY_VALUE) return 0;
   if(a[i - 1] < b[i - 1] && a[i] > b[i]) return 1;
   if(a[i - 1] > b[i - 1] && a[i] < b[i]) return -1;
   return 0;
}

string Describe(const int dir, const string name)
{
   return name + (dir > 0 ? " 上抜け" : " 下抜け");
}

int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[], const double &open[],
                const double &high[], const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
{
   const int need = MathMax(InpShort, MathMax(InpMid, InpLong)) + 2;
   if(rates_total < need) return 0;
   for(int k = 0; k < 3; k++)
      if(BarsCalculated(g_h[k]) < rates_total) return 0;

   int toCopy = (prev_calculated <= 0 || prev_calculated > rates_total) ? rates_total : rates_total - prev_calculated + 1;
   double tmp[];
   if(CopyBuffer(g_h[0], 0, 0, toCopy, tmp) != toCopy) return 0;
   ArrayCopy(g_s, tmp, rates_total - toCopy, 0, toCopy);
   if(CopyBuffer(g_h[1], 0, 0, toCopy, tmp) != toCopy) return 0;
   ArrayCopy(g_m, tmp, rates_total - toCopy, 0, toCopy);
   if(CopyBuffer(g_h[2], 0, 0, toCopy, tmp) != toCopy) return 0;
   ArrayCopy(g_l, tmp, rates_total - toCopy, 0, toCopy);

   // 知らせは「確定した足」（右から2本目 = rates_total-2）でだけ判定する。形成中の足ではクロスが消えることがあるため
   const int i = rates_total - 2;
   // 起動直後・履歴の読み込み直後（prev_calculated==0）は、その時点の最後の確定足を「知らせ済み」にする（古いクロスを今の知らせにしない）
   if(prev_calculated == 0) g_lastNotified = MathMax(g_lastNotified, time[i]);
   if(prev_calculated > 0 && time[i] > g_lastNotified && (InpAlert || InpPush))
   {
      string msg = "";
      int d;
      if(InpPair == CROSS_SHORT_MID || InpPair == CROSS_ALL)  { d = CrossDir(g_s, g_m, i); if(d != 0) msg += Describe(d, "短期×中期") + " "; }
      if(InpPair == CROSS_MID_LONG || InpPair == CROSS_ALL)   { d = CrossDir(g_m, g_l, i); if(d != 0) msg += Describe(d, "中期×長期") + " "; }
      if(InpPair == CROSS_SHORT_LONG || InpPair == CROSS_ALL) { d = CrossDir(g_s, g_l, i); if(d != 0) msg += Describe(d, "短期×長期") + " "; }
      g_lastNotified = time[i];
      if(msg != "")
      {
         const string text = StringFormat("%s %s %s", _Symbol, StringSubstr(EnumToString((ENUM_TIMEFRAMES)_Period), 7), msg);
         if(InpAlert) Alert(text);
         if(InpPush && !SendNotification(text))
            Print("RL_MA3_CrossNotify: プッシュ通知を送れませんでした（MT5 のオプション→通知の設定を確認）。エラー ", GetLastError());
      }
   }
   return rates_total;
}
//+------------------------------------------------------------------+
