//+------------------------------------------------------------------+
//| EA POSEIDON HYBRID                                                   |
//| - First order follows H1 trend + M15 pullback candle              |
//| - Unlimited averaging on both sides (grid tiers, lot x mult)      |
//| - Opposite side opens after N orders on M15 reverse candle        |
//| - Close whole basket: min profit = open orders x Per_Order_USC    |
//|   (e.g. Sell 10 + Buy 2 = 12 USC), then trail 30%                 |
//+------------------------------------------------------------------+
#property strict
#property version "1.00"
#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>

CTrade        trade;
CPositionInfo pos;

input long   Magic            = 99111;
//--- lot
input double Start_Lot        = 0.01;
input bool   Lot_By_Balance   = false;
input double Balance_Per_001  = 2000;   // balance per 0.01 start lot
input double Lot_Mult         = 1.5;    // lot = Start x Mult^n
input double Max_Lot          = 5.0;
//--- grid (unlimited orders)
input double Grid_USD         = 2.0;    // order 1-9
input int    Tier1_Order      = 10;
input double Tier1_USD        = 2.0;    // from order 10
input int    Tier2_Order      = 20;
input double Tier2_USD        = 2.0;    // from order 20
//--- entry
input ENUM_TIMEFRAMES Trend_TF = PERIOD_H1;
input int    Trend_EMA        = 50;
input ENUM_TIMEFRAMES Entry_TF = PERIOD_M15;
//--- opposite side
input bool   Use_Opposite     = true;
input int    Opp_After_Orders = 4;      // open other side after N orders on M15 reverse candle
//--- single first order
input bool   Use_Single_Rule  = true;
input double Single_Peak_USC  = 10;     // peak profit to arm hedge
input double Single_Drop_Pct  = 50;     // open opposite when profit <= peak x 50%
input double Single_TP_USC    = 20;     // close single order at this profit
//--- close
input double Per_Order_USC    = 1.0;    // min profit per open order
input double Min_Close_USC    = 1.0;
input double Trail_Pct        = 0;      // 0 = no trail: close when profit falls back to min
input double Basket_Max_USC   = 300;    // close basket at this profit
//--- guards
input double Max_Spread_USD   = 0.60;
input bool   Use_Open_Wait    = true;
input int    Open_Gap_Min     = 30;
input int    Open_Wait_Min    = 60;
input bool   Use_Stop_Hours   = true;    // no new round (Thai time)
input int    Stop_Start_Hour  = 22;
input int    Stop_End_Hour    = 8;
input bool   Use_Break_Guard  = true;   // no new round before daily break
input int    Break_Hour_Server= 23;
input int    Break_Before_Min = 30;
input int    Tester_Server_GMT= 2;

int      h_ema = INVALID_HANDLE;
double   g_peak = 0, g_single_peak = 0;
bool     g_armed = false;
datetime g_last_tick = 0, g_wait_until = 0, g_last_entry_bar = 0, g_last_opp_bar = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   trade.SetExpertMagicNumber(Magic);
   trade.SetDeviationInPoints(50);
   h_ema = iMA(_Symbol, Trend_TF, Trend_EMA, 0, MODE_EMA, PRICE_CLOSE);
   if(h_ema == INVALID_HANDLE) return INIT_FAILED;
   return INIT_SUCCEEDED;
}
void OnDeinit(const int r){ Comment(""); if(h_ema!=INVALID_HANDLE) IndicatorRelease(h_ema); }

//+------------------------------------------------------------------+
int ServerGMT()
{
   if(MQLInfoInteger(MQL_TESTER)) return Tester_Server_GMT;
   return (int)MathRound((double)(TimeTradeServer() - TimeGMT()) / 3600.0);
}
int ThaiHour()
{
   MqlDateTime t; TimeToStruct(TimeCurrent() + (7 - ServerGMT()) * 3600, t);
   return t.hour;
}
bool InStopHours()
{
   if(!Use_Stop_Hours) return false;
   int h = ThaiHour();
   if(Stop_Start_Hour > Stop_End_Hour) return (h >= Stop_Start_Hour || h < Stop_End_Hour);
   return (h >= Stop_Start_Hour && h < Stop_End_Hour);
}
bool NearBreak()
{
   if(!Use_Break_Guard) return false;
   MqlDateTime t; TimeToStruct(TimeCurrent(), t);
   int left = Break_Hour_Server * 60 - (t.hour * 60 + t.min);
   return (left > 0 && left <= Break_Before_Min);
}
void UpdateOpenWait()
{
   datetime now = TimeCurrent();
   if(g_last_tick == 0) g_last_tick = iTime(_Symbol, PERIOD_M1, 1);
   if(Use_Open_Wait && g_last_tick > 0 && now - g_last_tick >= Open_Gap_Min * 60)
      g_wait_until = now + Open_Wait_Min * 60;
   g_last_tick = now;
}
bool OpenBlocked() { return (Use_Open_Wait && TimeCurrent() < g_wait_until); }
double SpreadUSD() { return SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID); }

//+------------------------------------------------------------------+
double NormLot(double lot)
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx   = MathMin(Max_Lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
   lot = MathRound(lot / step) * step;
   return NormalizeDouble(MathMax(mn, MathMin(mx, lot)), 2);
}
double BaseLot()
{
   if(!Lot_By_Balance) return Start_Lot;
   double b = AccountInfoDouble(ACCOUNT_BALANCE);
   return MathMax(0.01, MathFloor(b / Balance_Per_001) * 0.01);
}
double LotFor(int n) { return NormLot(BaseLot() * MathPow(Lot_Mult, n)); }
double StepFor(int n)
{
   if(n >= Tier2_Order - 1) return Tier2_USD;
   if(n >= Tier1_Order - 1) return Tier1_USD;
   return Grid_USD;
}

struct SideInfo { int n; double far; double lots; };
void Scan(SideInfo &b, SideInfo &s, double &profit)
{
   b.n = 0; b.far = 0; b.lots = 0; s.n = 0; s.far = 0; s.lots = 0; profit = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
      profit += pos.Profit() + pos.Swap() + pos.Commission();
      double p = pos.PriceOpen();
      if(pos.PositionType() == POSITION_TYPE_BUY)
      { b.n++; b.lots += pos.Volume(); if(b.far == 0 || p < b.far) b.far = p; }
      else
      { s.n++; s.lots += pos.Volume(); if(s.far == 0 || p > s.far) s.far = p; }
   }
}
void CloseAll()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
         trade.PositionClose(pos.Ticket());
}

int TrendDir()
{
   double e[]; ArraySetAsSeries(e, true);
   if(CopyBuffer(h_ema, 0, 1, 3, e) < 3) return 0;
   double c = iClose(_Symbol, Trend_TF, 1);
   if(c > e[0] && e[0] > e[2]) return 1;
   if(c < e[0] && e[0] < e[2]) return -1;
   return 0;
}
int BarColor(int shift)
{
   double o = iOpen(_Symbol, Entry_TF, shift), c = iClose(_Symbol, Entry_TF, shift);
   return (c > o) ? 1 : (c < o ? -1 : 0);
}

//+------------------------------------------------------------------+
void OnTick()
{
   UpdateOpenWait();
   SideInfo b, s; double profit;
   Scan(b, s, profit);
   int total = b.n + s.n;

   if(total == 0) { g_peak = 0; g_armed = false; g_single_peak = 0; }

   //--- single first order: TP 20 / hedge after peak>=10 drops to 50%
   if(Use_Single_Rule && total == 1)
   {
      if(profit > g_single_peak) g_single_peak = profit;
      if(profit >= Single_TP_USC) { CloseAll(); g_single_peak = 0; return; }
      if(g_single_peak >= Single_Peak_USC && profit <= g_single_peak * Single_Drop_Pct / 100.0
         && SpreadUSD() <= Max_Spread_USD)
      {
         bool ok = (b.n == 1) ? trade.Sell(LotFor(0), _Symbol, SymbolInfoDouble(_Symbol, SYMBOL_BID), 0, 0, "HYB S0 hedge")
                              : trade.Buy (LotFor(0), _Symbol, SymbolInfoDouble(_Symbol, SYMBOL_ASK), 0, 0, "HYB B0 hedge");
         if(ok) { g_single_peak = 0; g_peak = 0; g_armed = false; }
      }
      Comment(StringFormat("EA POSEIDON HYBRID\nSingle order: profit %.2f | peak %.2f\nHedge at <= %.2f (after peak %.0f) | TP %.0f",
              profit, g_single_peak, g_single_peak * Single_Drop_Pct / 100.0, Single_Peak_USC, Single_TP_USC));

      // grid still allowed below
      double ask1 = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid1 = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(SpreadUSD() <= Max_Spread_USD && !OpenBlocked())
      {
         if(b.n > 0 && ask1 <= b.far - StepFor(b.n)) trade.Buy(LotFor(b.n), _Symbol, ask1, 0, 0, "HYB B" + IntegerToString(b.n));
         if(s.n > 0 && bid1 >= s.far + StepFor(s.n)) trade.Sell(LotFor(s.n), _Symbol, bid1, 0, 0, "HYB S" + IntegerToString(s.n));
      }
      return;
   }

   //--- basket close: min = orders x Per_Order_USC, trail
   double target = MathMax(Min_Close_USC, total * Per_Order_USC);
   if(total > 0)
   {
      if(profit >= target) { g_armed = true; if(profit > g_peak) g_peak = profit; }
      if(g_armed && profit < target)          // never close below orders x 1 USC (e.g. new order raised target / gap)
      { g_armed = false; g_peak = 0; }
      if(g_armed)
      {
         double floor_p = (Trail_Pct > 0) ? MathMax(target, g_peak * (1.0 - Trail_Pct / 100.0)) : target;
         if(Basket_Max_USC > 0 && profit >= Basket_Max_USC) floor_p = profit;
         if(profit <= floor_p)
         {
            CloseAll();
            g_peak = 0; g_armed = false;
            return;
         }
      }
   }

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   bool spread_ok = SpreadUSD() <= Max_Spread_USD;
   bool blocked = OpenBlocked();
   int trend = TrendDir();
   datetime bar = iTime(_Symbol, Entry_TF, 0);
   string sig = "wait";

   if(spread_ok && !blocked)
   {
      //--- new round
      if(total == 0 && !InStopHours() && !NearBreak() && bar != g_last_entry_bar)
      {
         int c1 = BarColor(1), c2 = BarColor(2);
         if(trend == 1 && c1 == 1 && c2 == -1)       { if(trade.Buy(LotFor(0), _Symbol, ask, 0, 0, "HYB B0")) g_last_entry_bar = bar; }
         else if(trend == -1 && c1 == -1 && c2 == 1) { if(trade.Sell(LotFor(0), _Symbol, bid, 0, 0, "HYB S0")) g_last_entry_bar = bar; }
      }
      //--- grid (unlimited)
      if(b.n > 0 && ask <= b.far - StepFor(b.n)) trade.Buy(LotFor(b.n), _Symbol, ask, 0, 0, "HYB B" + IntegerToString(b.n));
      if(s.n > 0 && bid >= s.far + StepFor(s.n)) trade.Sell(LotFor(s.n), _Symbol, bid, 0, 0, "HYB S" + IntegerToString(s.n));
      //--- opposite side
      if(Use_Opposite && bar != g_last_opp_bar)
      {
         if(b.n >= Opp_After_Orders && s.n == 0 && BarColor(1) == -1)
         { if(trade.Sell(LotFor(0), _Symbol, bid, 0, 0, "HYB S0 opp")) g_last_opp_bar = bar; }
         else if(s.n >= Opp_After_Orders && b.n == 0 && BarColor(1) == 1)
         { if(trade.Buy(LotFor(0), _Symbol, ask, 0, 0, "HYB B0 opp")) g_last_opp_bar = bar; }
      }
   }

   if(trend == 1) sig = "UP (Buy)"; else if(trend == -1) sig = "DOWN (Sell)";
   Comment(StringFormat("EA POSEIDON HYBRID\nTrend %s: %s\nBuy %d (%.2f lot) | Sell %d (%.2f lot)\nProfit %.2f | Target %.2f%s | Peak %.2f\nSpread %.2f %s\n%s%s%s",
           EnumToString(Trend_TF), sig, b.n, b.lots, s.n, s.lots, profit, target, g_armed ? " (TRAIL)" : "", g_peak,
           SpreadUSD(), spread_ok ? "" : "(HIGH)",
           blocked ? "Market open wait\n" : "", InStopHours() ? "Stop hours (no new round)\n" : "", NearBreak() ? "Near break (no new round)\n" : ""));
}
//+------------------------------------------------------------------+
