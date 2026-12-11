//+------------------------------------------------------------------+
//| EA_POSEIDON_SL_TP                                                   |
//| วาง Buy Stop / Sell Stop ห่างราคา $X ทั้ง 2 ฝั่ง ตามราคาไปเรื่อยๆ     |
//| ไม้ไหนถูกเปิด -> ลบอีกฝั่ง / SL เริ่มต้น + Trailing Stop               |
//| ถือทีละ 1 ไม้ ปิดแล้ววางคู่ใหม่ / Lot โตตาม Balance                   |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 91111;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 วาง Buy Stop
input bool   Enable_Sell        = true;   // 🔴 วาง Sell Stop

input group "=== 2. ล็อต ==="
input bool   Lot_By_Balance     = true;   // 📈 Lot โตตาม Balance
input double Balance_Per_001    = 2000;   // 📈 Balance ทุกเท่านี้ (USC) = 0.01 Lot
input double Fixed_Lot          = 0.01;   // 📦 Lot คงที่ (เมื่อไม่ใช้ตาม Balance)
input double Max_Lot            = 5.0;    // 🛑 Lot สูงสุด

input group "=== 3. ออเดอร์รอ (Pending Stop) ==="
input double Entry_Gap_USD      = 3.0;    // 📏 วาง Stop ห่างราคากี่ $ (300 จุด)
input bool   Pending_Follow     = true;   // 🔄 ให้ออเดอร์รอเลื่อนตามราคา (Buy Stop เลื่อนลง / Sell Stop เลื่อนขึ้น)
input double Modify_Step_USD    = 0.10;   // 🔄 ราคาขยับเกินกี่ $ ถึงเลื่อนออเดอร์รอ (กันแก้ถี่เกิน)

input group "=== 4. SL / Trailing ==="
input double SL_USD             = 10.0;   // 🛡️ SL เริ่มต้น ($) (1000 จุด)
input double SL_Profit_USD      = 3.0;    // 🛡️ ไม้กำไรแล้ว -> ขยับ SL มาห่างราคาเข้า $ เท่านี้ (0 = ไม่ใช้)
input double SL_Profit_Trigger  = 0.0;    // 🛡️ กำไรเกินกี่ $ ถึงนับว่า "ได้กำไร" (0 = เกินทุนนิดเดียวก็นับ)
input double Trail_Start_USD    = 1.5;    // 🏃 กำไรเกินกี่ $ ถึงเริ่มไล่ SL
input double Trail_Dist_USD     = 1.0;    // 🏃 SL ตามหลังราคากี่ $ (100 จุด)
input double TP_USD             = 0.0;    // 🎯 TP ($) 0 = ไม่ตั้ง ใช้ Trailing ปิด
input bool   Use_Breakeven      = true;   // 🔒 กำไรถึงกี่ $ -> เลื่อน SL มาที่ทุน
input double BE_Start_USD       = 1.0;    // 🔒 กำไรเกินกี่ $ ถึงเลื่อน SL มาทุน
input double BE_Lock_USD        = 0.20;   // 🔒 SL เลยทุนไปอีกกี่ $ (กัน spread)

input group "=== 4.1 เข้าตามเทรนด์ (ยอด/ก้น) ==="
input bool   Use_Trend          = true;   // 🧭 เทรนด์ขึ้น = วางแค่ Buy Stop / เทรนด์ลง = วางแค่ Sell Stop
input ENUM_TIMEFRAMES Trend_TF  = PERIOD_M15; // 🧭 TF ที่ดูยอด/ก้น
input int    Swing_Bars         = 3;      // 🧭 ยอด/ก้น ต้องสูง/ต่ำกว่าแท่งข้างๆ ฝั่งละกี่แท่ง
input int    Swing_Lookback     = 200;    // 🧭 ดูย้อนหลังกี่แท่ง
input bool   Sideways_Both      = false;  // 🧭 เทรนด์ไม่ชัด: true = วางทั้ง 2 ฝั่ง / false = ไม่เทรด

input group "=== 5. ตัวกัน ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่วาง/ไม่เลื่อนออเดอร์รอ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนค่อยวางออเดอร์
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ก่อนตลาดปิดพัก: ยกเลิกออเดอร์รอ + ปิดไม้ ไม่ถือข้ามช่วงปิด
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์ MetaQuotes = 23)
input int    Break_Before_Min   = 15;     // 🌙 ทำก่อนปิดกี่นาที

CTrade        trade;
CPositionInfo pos;
COrderInfo    ord;

datetime g_last_tick = 0, g_wait_until = 0;
int      g_trades_today = 0, g_day = -1;
int      g_trend = 0;

//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    Print("EA_POSEIDON_SL_TP เริ่มทำงาน: Gap $", Entry_Gap_USD, " SL $", SL_USD, " Trail $", Trail_Dist_USD);
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { Comment(""); }

//+------------------------------------------------------------------+
double NormLot(double lot)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    lot = MathFloor(lot / step + 1e-9) * step;
    lot = MathMax(lot, mn);
    lot = MathMin(lot, MathMin(mx, Max_Lot));
    return NormalizeDouble(lot, 2);
}

double CalcLot()
{
    if(!Lot_By_Balance || Balance_Per_001 <= 0) return NormLot(Fixed_Lot);
    double bal = AccountInfoDouble(ACCOUNT_BALANCE);
    return NormLot(MathFloor(bal / Balance_Per_001) * 0.01);
}

double NP(double p) { return NormalizeDouble(p, _Digits); }

int CountPos(ulong &ticket)
{
    int n = 0; ticket = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic) { n++; ticket = pos.Ticket(); }
    return n;
}

ulong FindPending(ENUM_ORDER_TYPE t)
{
    for(int i = OrdersTotal() - 1; i >= 0; i--)
        if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == Magic && ord.OrderType() == t)
            return ord.Ticket();
    return 0;
}

void DeleteAllPending()
{
    for(int i = OrdersTotal() - 1; i >= 0; i--)
        if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == Magic)
            trade.OrderDelete(ord.Ticket());
}

double MinDist()
{
    double lvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
    return lvl + 2 * _Point;
}

//+------------------------------------------------------------------+
// 🌙 ใกล้ตลาดปิดพักไหม: (1) เวลาเซิร์ฟเวอร์ใกล้ Break_Hour_Server  (2) ใกล้เวลาจบ session ของโบรก
bool NearBreak()
{
    if(!Use_Break_Guard) return false;
    datetime now = TimeCurrent();
    MqlDateTime t; TimeToStruct(now, t);
    int sec = t.hour * 3600 + t.min * 60 + t.sec;
    int brk = Break_Hour_Server * 3600;
    int pre = Break_Before_Min * 60;
    if(sec >= brk - pre && sec < brk) return true;
    // ตาม session ของโบรก (เช่น วันศุกร์ปิดเร็ว)
    datetime from, to;
    for(uint i = 0; i < 10; i++)
    {
        if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)t.day_of_week, i, from, to)) break;
        int f = (int)(from % 86400), e = (int)(to % 86400);
        if(e == 0) e = 86400;
        if(sec >= f && sec < e && e < 86400 && e - sec <= pre) return true;
    }
    return false;
}

void CloseAllMine()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
        {
            double pl = pos.Profit() + pos.Swap();
            if(trade.PositionClose(pos.Ticket()))
                Print("🌙 ใกล้ตลาดปิดพัก -> ปิดไม้ #", pos.Ticket(), " กำไร ", DoubleToString(pl, 2));
        }
}

// 🧭 เทรนด์จากยอด/ก้น 2 ตัวล่าสุด: ยอดยก+ก้นยก = 1 / ยอดต่ำลง+ก้นต่ำลง = -1 / อื่นๆ = 0
int SwingTrend()
{
    double hs[2], ls[2]; int nh = 0, nl = 0;
    int n = Swing_Bars;
    for(int i = n + 1; i < Swing_Lookback && (nh < 2 || nl < 2); i++)
    {
        double h = iHigh(_Symbol, Trend_TF, i), l = iLow(_Symbol, Trend_TF, i);
        if(h <= 0) break;
        bool isH = true, isL = true;
        for(int k = 1; k <= n; k++)
        {
            if(iHigh(_Symbol, Trend_TF, i - k) >= h || iHigh(_Symbol, Trend_TF, i + k) > h) isH = false;
            if(iLow(_Symbol, Trend_TF, i - k)  <= l || iLow(_Symbol, Trend_TF, i + k)  < l) isL = false;
        }
        if(isH && nh < 2) hs[nh++] = h;
        if(isL && nl < 2) ls[nl++] = l;
    }
    if(nh < 2 || nl < 2) return 0;
    // hs[0], ls[0] = ล่าสุด
    if(hs[0] > hs[1] && ls[0] > ls[1]) return 1;
    if(hs[0] < hs[1] && ls[0] < ls[1]) return -1;
    return 0;
}

void DeletePending(ENUM_ORDER_TYPE t)
{
    ulong k = FindPending(t);
    if(k > 0) trade.OrderDelete(k);
}

// วาง/เลื่อน Buy Stop ให้ห่าง Ask = Entry_Gap_USD (เลื่อนได้แค่ลง)
void ManageBuyStop(double lot, bool can_place)
{
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double gap = MathMax(Entry_Gap_USD, MinDist());
    double want = NP(ask + gap);
    double sl   = NP(want - SL_USD);
    double tp   = (TP_USD > 0) ? NP(want + TP_USD) : 0;
    ulong t = FindPending(ORDER_TYPE_BUY_STOP);
    if(t == 0)
    {
        if(can_place && trade.BuyStop(lot, want, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "SLTP Buy Stop"))
            Print("📌 วาง Buy Stop ", DoubleToString(lot, 2), " @ ", DoubleToString(want, _Digits));
        return;
    }
    if(!Pending_Follow || !can_place) return;
    if(!ord.Select(t)) return;
    if(want < ord.PriceOpen() - Modify_Step_USD)
        trade.OrderModify(t, want, sl, tp, ORDER_TIME_GTC, 0);
}

// วาง/เลื่อน Sell Stop ให้ห่าง Bid = Entry_Gap_USD (เลื่อนได้แค่ขึ้น)
void ManageSellStop(double lot, bool can_place)
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double gap = MathMax(Entry_Gap_USD, MinDist());
    double want = NP(bid - gap);
    double sl   = NP(want + SL_USD);
    double tp   = (TP_USD > 0) ? NP(want - TP_USD) : 0;
    ulong t = FindPending(ORDER_TYPE_SELL_STOP);
    if(t == 0)
    {
        if(can_place && trade.SellStop(lot, want, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "SLTP Sell Stop"))
            Print("📌 วาง Sell Stop ", DoubleToString(lot, 2), " @ ", DoubleToString(want, _Digits));
        return;
    }
    if(!Pending_Follow || !can_place) return;
    if(!ord.Select(t)) return;
    if(want > ord.PriceOpen() + Modify_Step_USD)
        trade.OrderModify(t, want, sl, tp, ORDER_TIME_GTC, 0);
}

// 🏃 Trailing Stop ของไม้ที่เปิดอยู่
void TrailPosition(ulong ticket)
{
    if(!pos.SelectByTicket(ticket)) return;
    double open = pos.PriceOpen(), sl = pos.StopLoss(), tp = pos.TakeProfit();
    double md = MinDist();
    // 🛡️ ไม้เริ่มกำไร -> ขยับ SL จาก $SL_USD มาเหลือ $SL_Profit_USD จากราคาเข้า (ทำครั้งเดียว ไม่ถอยกลับ)
    if(SL_Profit_USD > 0)
    {
        if(pos.PositionType() == POSITION_TYPE_BUY)
        {
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            double ns  = NP(open - SL_Profit_USD);
            if(bid - open > SL_Profit_Trigger && sl < ns - _Point && bid - ns >= md)
            { if(trade.PositionModify(ticket, ns, tp)) { sl = ns; Print("🛡️ Buy เริ่มกำไร -> SL ขยับมา $", DoubleToString(SL_Profit_USD, 2), " @ ", DoubleToString(ns, _Digits)); } }
        }
        else
        {
            double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            double ns  = NP(open + SL_Profit_USD);
            if(open - ask > SL_Profit_Trigger && (sl == 0 || sl > ns + _Point) && ns - ask >= md)
            { if(trade.PositionModify(ticket, ns, tp)) { sl = ns; Print("🛡️ Sell เริ่มกำไร -> SL ขยับมา $", DoubleToString(SL_Profit_USD, 2), " @ ", DoubleToString(ns, _Digits)); } }
        }
    }
    // 🔒 Break-even: กำไรถึง BE_Start_USD -> SL มาที่ทุน + BE_Lock_USD (ทำครั้งเดียว ไม่ถอยกลับ)
    if(Use_Breakeven)
    {
        if(pos.PositionType() == POSITION_TYPE_BUY)
        {
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            double be  = NP(open + BE_Lock_USD);
            if(bid - open >= BE_Start_USD && sl < be && bid - be >= md)
            { if(trade.PositionModify(ticket, be, tp)) { sl = be; Print("🔒 Buy กำไร $", DoubleToString(bid - open, 2), " -> SL มาที่ทุน ", DoubleToString(be, _Digits)); } }
        }
        else
        {
            double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            double be  = NP(open - BE_Lock_USD);
            if(open - ask >= BE_Start_USD && (sl == 0 || sl > be) && be - ask >= md)
            { if(trade.PositionModify(ticket, be, tp)) { sl = be; Print("🔒 Sell กำไร $", DoubleToString(open - ask, 2), " -> SL มาที่ทุน ", DoubleToString(be, _Digits)); } }
        }
    }
    if(pos.PositionType() == POSITION_TYPE_BUY)
    {
        double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        if(bid - open < Trail_Start_USD) return;
        double nsl = NP(MathMin(bid - Trail_Dist_USD, bid - md));
        if(nsl > sl + _Point && nsl > open - SL_USD) trade.PositionModify(ticket, nsl, tp);
    }
    else
    {
        double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        if(open - ask < Trail_Start_USD) return;
        double nsl = NP(MathMax(ask + Trail_Dist_USD, ask + md));
        if(sl == 0 || nsl < sl - _Point) trade.PositionModify(ticket, nsl, tp);
    }
}

//+------------------------------------------------------------------+
void OnTick()
{
    datetime now = TimeCurrent();
    MqlDateTime dt; TimeToStruct(now, dt);
    if(dt.day_of_year != g_day) { g_day = dt.day_of_year; g_trades_today = 0; }

    // ⏸️ ตลาดเพิ่งเปิด -> รอ
    bool open_block = false;
    if(Use_Open_Wait)
    {
        datetime last = (g_last_tick > 0) ? g_last_tick : iTime(_Symbol, PERIOD_M1, 1);
        if(last > 0 && now - last >= Open_Gap_Min * 60)
        {
            g_wait_until = now + Open_Wait_Min * 60;
            Print("⏸️ ตลาดเพิ่งเปิด -> รอ ", Open_Wait_Min, " นาที");
        }
        g_last_tick = now;
        open_block = (now < g_wait_until);
    }

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double spread = ask - bid;
    bool spread_ok = (Max_Spread_USD <= 0 || spread <= Max_Spread_USD);
    bool can_place = spread_ok && !open_block;

    // 🌙 ใกล้ตลาดปิดพัก -> ยกเลิกออเดอร์รอ + ปิดไม้ แล้วไม่เทรดจนตลาดเปิดใหม่
    if(NearBreak())
    {
        DeleteAllPending();
        CloseAllMine();
        Comment("EA_POSEIDON_SL_TP  🌙 ใกล้ตลาดปิดพัก ไม่เทรด");
        return;
    }

    ulong pt;
    int np = CountPos(pt);
    double lot = CalcLot();

    if(np > 0)
    {
        // มีไม้แล้ว -> ลบออเดอร์รอทั้งหมด (ถือทีละ 1 ไม้) แล้วไล่ SL
        DeleteAllPending();
        TrailPosition(pt);
    }
    else
    {
        if(open_block) DeleteAllPending();
        bool allow_b = Enable_Buy, allow_s = Enable_Sell;
        if(Use_Trend)
        {
            g_trend = SwingTrend();
            if(g_trend == 1)       allow_s = false;
            else if(g_trend == -1) allow_b = false;
            else if(!Sideways_Both) { allow_b = false; allow_s = false; }
        }
        if(allow_b) ManageBuyStop(lot, can_place);  else DeletePending(ORDER_TYPE_BUY_STOP);
        if(allow_s) ManageSellStop(lot, can_place); else DeletePending(ORDER_TYPE_SELL_STOP);
    }

    double pl = 0;
    if(np > 0 && pos.SelectByTicket(pt)) pl = pos.Profit() + pos.Swap();
    string tr = !Use_Trend ? "ปิด" : (g_trend == 1 ? "ขึ้น (Buy)" : (g_trend == -1 ? "ลง (Sell)" : "ไม่ชัด"));
    Comment(StringFormat("EA_POSEIDON_SL_TP  %s\nTrend %s: %s\nSpread: %.2f $   Balance: %.2f\nOpen pos: %d   Lot: %.2f   Trades today: %d\nEntry gap: $%.2f   SL/Trail: $%.2f / $%.2f\nOpen P/L: %.2f",
                         open_block ? "⏸️ รอตลาดเปิด" : (spread_ok ? "TRADING ACTIVE" : "Spread กว้าง รอ"),
                         EnumToString(Trend_TF), tr,
                         spread, AccountInfoDouble(ACCOUNT_BALANCE), np, lot, g_trades_today,
                         Entry_Gap_USD, SL_USD, Trail_Dist_USD, pl));
}

// นับจำนวนไม้ที่เปิดวันนี้
void OnTradeTransaction(const MqlTradeTransaction &tr, const MqlTradeRequest &rq, const MqlTradeResult &rs)
{
    if(tr.type != TRADE_TRANSACTION_DEAL_ADD) return;
    if(!HistoryDealSelect(tr.deal)) return;
    if(HistoryDealGetInteger(tr.deal, DEAL_MAGIC) != (long)Magic) return;
    if(HistoryDealGetInteger(tr.deal, DEAL_ENTRY) == DEAL_ENTRY_IN) g_trades_today++;
}
//+------------------------------------------------------------------+
