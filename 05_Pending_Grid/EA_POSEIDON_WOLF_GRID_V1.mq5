//+------------------------------------------------------------------+
//| EA_POSEIDON_WOLF_GRID_V1                                                 |
//| วางกริด Sell Limit เหนือราคา + Buy Limit ใต้ราคา ฝั่งละ N ไม้          |
//| ราคาวิ่งไปฝั่งไหน โดนไม้ฝั่งนั้น -> TP รวมที่ราคาเฉลี่ย ± $X              |
//| ไม่มีไม้ค้าง -> วางกริดใหม่รอบราคาปัจจุบัน                            |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 99444;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 วาง Buy Limit (ใต้ราคา)
input bool   Enable_Sell        = true;   // 🔴 วาง Sell Limit (เหนือราคา)

input group "=== 2. ล็อต ==="
input bool   Lot_By_Balance     = false;  // 📈 Lot โตตาม Balance
input double Balance_Per_001    = 2000;   // 📈 Balance ทุกเท่านี้ (USC) = 0.01 Lot
input double Fixed_Lot          = 0.01;   // 📦 Lot ต่อไม้ (เมื่อไม่ใช้ตาม Balance)
input double Max_Lot            = 5.0;    // 🛑 Lot สูงสุด

input group "=== 3. กริด ==="
input int    Grid_Levels        = 5;      // 🪜 ฝั่งละกี่ไม้
input double First_Gap_USD      = 2.0;    // 📏 ไม้แรกห่างราคากี่ $
input double Step_USD           = 1.0;    // 📏 ไม้ถัดไปห่างกันกี่ $
input int    Regrid_Min         = 30;     // 🔄 ไม่มีไม้ค้าง + กริดวางนานเกินกี่นาที -> วางใหม่รอบราคาปัจจุบัน (0 = ไม่วางใหม่)

input group "=== 4. TP / SL ==="
input double TP_Avg_USD         = 1.0;    // 🎯 TP รวม = ราคาเฉลี่ยฝั่งนั้น ± $ เท่านี้
input double Side_SL_Money      = 0.0;    // 🛡️ ฝั่งไหนขาดทุนรวมถึงเท่านี้ (USC) ปิดทั้งฝั่ง (0 = ไม่ใช้)

input group "=== 4.1 กรอง RSI (ไม่บังคับ) ==="
input bool   Use_RSI_Filter     = false;  // 📊 วางกริดใหม่เฉพาะฝั่งที่ RSI ถึงเขต
input ENUM_TIMEFRAMES RSI_TF    = PERIOD_M5; // 📊 TF ของ RSI
input int    RSI_Period         = 7;      // 📊 RSI กี่แท่ง
input double RSI_Sell_Level     = 70;     // 📊 RSI ≥ เท่านี้ ถึงวาง Sell Limit
input double RSI_Buy_Level      = 30;     // 📊 RSI ≤ เท่านี้ ถึงวาง Buy Limit

input group "=== 5. ตัวกัน ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่วางกริด (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนค่อยวางออเดอร์
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ก่อนตลาดปิดพัก: ยกเลิกออเดอร์รอ + ปิดไม้
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 15;     // 🌙 ทำก่อนปิดกี่นาที

CTrade        trade;
CPositionInfo pos;
COrderInfo    ord;

datetime g_last_tick = 0, g_wait_until = 0, g_grid_time = 0;
double   g_center = 0;
int      h_rsi = INVALID_HANDLE;

//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    if(Use_RSI_Filter)
    {
        h_rsi = iRSI(_Symbol, RSI_TF, RSI_Period, PRICE_CLOSE);
        if(h_rsi == INVALID_HANDLE) { Print("❌ สร้าง RSI ไม่ได้"); return INIT_FAILED; }
    }
    Print("EA_POSEIDON_WOLF_GRID_V1 เริ่มทำงาน: ฝั่งละ ", Grid_Levels, " ไม้ Gap $", First_Gap_USD, " Step $", Step_USD, " TP เฉลี่ย ±$", TP_Avg_USD);
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    if(h_rsi != INVALID_HANDLE) IndicatorRelease(h_rsi);
    Comment("");
}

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

double MinDist()
{
    double lvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
    return lvl + 2 * _Point;
}

// นับไม้ฝั่งนั้น + ราคาเฉลี่ย + กำไรรวม
int SideInfo(ENUM_POSITION_TYPE t, double &avg, double &pl)
{
    int n = 0; double vol = 0, sum = 0; pl = 0; avg = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic && pos.PositionType() == t)
        {
            n++; vol += pos.Volume(); sum += pos.Volume() * pos.PriceOpen();
            pl += pos.Profit() + pos.Swap() + pos.Commission();
        }
    if(vol > 0) avg = sum / vol;
    return n;
}

int CountPending()
{
    int n = 0;
    for(int i = OrdersTotal() - 1; i >= 0; i--)
        if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == Magic) n++;
    return n;
}

void DeleteAllPending()
{
    for(int i = OrdersTotal() - 1; i >= 0; i--)
        if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == Magic)
            trade.OrderDelete(ord.Ticket());
}

void CloseSide(ENUM_POSITION_TYPE t, string why)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic && pos.PositionType() == t)
            if(trade.PositionClose(pos.Ticket()))
                Print(why, " -> ปิดไม้ #", pos.Ticket());
}

//+------------------------------------------------------------------+
// 🌙 ใกล้ตลาดปิดพักไหม
bool NearBreak()
{
    if(!Use_Break_Guard) return false;
    datetime now = TimeCurrent();
    MqlDateTime t; TimeToStruct(now, t);
    int sec = t.hour * 3600 + t.min * 60 + t.sec;
    int brk = Break_Hour_Server * 3600;
    int pre = Break_Before_Min * 60;
    if(sec >= brk - pre && sec < brk) return true;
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

double GetRSI()
{
    if(h_rsi == INVALID_HANDLE) return 50;
    double b[1];
    if(CopyBuffer(h_rsi, 0, 1, 1, b) != 1) return 50;
    return b[0];
}

//+------------------------------------------------------------------+
// 🪜 วางกริดใหม่รอบราคาปัจจุบัน
void PlaceGrid()
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double mid = (bid + ask) / 2.0;
    double lot = CalcLot();
    double md  = MinDist();

    bool doSell = Enable_Sell, doBuy = Enable_Buy;
    if(Use_RSI_Filter)
    {
        double r = GetRSI();
        doSell = doSell && r >= RSI_Sell_Level;
        doBuy  = doBuy  && r <= RSI_Buy_Level;
    }

    int placed = 0;
    for(int i = 0; i < Grid_Levels; i++)
    {
        double d = First_Gap_USD + i * Step_USD;
        if(doSell)
        {
            double p = NP(mid + d);
            if(p > ask + md && trade.SellLimit(lot, p, _Symbol, 0, 0, ORDER_TIME_GTC, 0, "WOLF1 S" + IntegerToString(i + 1))) placed++;
        }
        if(doBuy)
        {
            double p = NP(mid - d);
            if(p < bid - md && trade.BuyLimit(lot, p, _Symbol, 0, 0, ORDER_TIME_GTC, 0, "WOLF1 B" + IntegerToString(i + 1))) placed++;
        }
    }
    g_center = mid;
    g_grid_time = TimeCurrent();
    if(placed > 0) Print("🪜 วางกริดรอบ ", DoubleToString(mid, _Digits), " (", placed, " ออเดอร์, lot ", lot, ")");
}

// 🎯 ตั้ง TP ทุกไม้ของฝั่งนั้น = ราคาเฉลี่ย ± TP_Avg_USD
void ManageSideTP(ENUM_POSITION_TYPE t)
{
    double avg, pl;
    int n = SideInfo(t, avg, pl);
    if(n == 0) return;

    if(Side_SL_Money > 0 && pl <= -Side_SL_Money)
    {
        CloseSide(t, "🛡️ ขาดทุนรวมถึง " + DoubleToString(-pl, 2));
        return;
    }

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double md  = MinDist();
    double tp  = (t == POSITION_TYPE_BUY) ? NP(avg + TP_Avg_USD) : NP(avg - TP_Avg_USD);

    // ราคาเลย TP ไปแล้ว -> ปิดเลย
    if((t == POSITION_TYPE_BUY && bid >= tp - md) || (t == POSITION_TYPE_SELL && ask <= tp + md))
    {
        CloseSide(t, "🎯 ถึง TP เฉลี่ย กำไร " + DoubleToString(pl, 2));
        return;
    }

    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic && pos.PositionType() == t)
            if(MathAbs(pos.TakeProfit() - tp) > _Point / 2)
                trade.PositionModify(pos.Ticket(), pos.StopLoss(), tp);
}

//+------------------------------------------------------------------+
void OnTick()
{
    datetime now = TimeCurrent();

    // ⏸️ ตลาดเพิ่งเปิด
    if(Use_Open_Wait)
    {
        if(g_last_tick > 0 && now - g_last_tick > Open_Gap_Min * 60)
        {
            g_wait_until = now + Open_Wait_Min * 60;
            DeleteAllPending();
            g_center = 0;
            Print("⏸️ ตลาดเพิ่งเปิด -> รอ ", Open_Wait_Min, " นาที");
        }
        g_last_tick = now;
    }

    double bavg, bpl, savg, spl;
    int nb = SideInfo(POSITION_TYPE_BUY,  bavg, bpl);
    int ns = SideInfo(POSITION_TYPE_SELL, savg, spl);

    // 🌙 ก่อนตลาดปิดพัก
    if(NearBreak())
    {
        if(CountPending() > 0) DeleteAllPending();
        if(nb > 0) CloseSide(POSITION_TYPE_BUY,  "🌙 ใกล้ตลาดปิดพัก");
        if(ns > 0) CloseSide(POSITION_TYPE_SELL, "🌙 ใกล้ตลาดปิดพัก");
        g_center = 0;
        Comment("🌙 ใกล้ตลาดปิดพัก หยุดเทรด");
        return;
    }

    ManageSideTP(POSITION_TYPE_BUY);
    ManageSideTP(POSITION_TYPE_SELL);
    nb = SideInfo(POSITION_TYPE_BUY,  bavg, bpl);
    ns = SideInfo(POSITION_TYPE_SELL, savg, spl);

    bool algo = TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && MQLInfoInteger(MQL_TRADE_ALLOWED);
    double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
    bool spread_ok = (Max_Spread_USD <= 0 || spread <= Max_Spread_USD);
    bool waiting = (now < g_wait_until);

    // 🔄 ไม่มีไม้ค้าง -> ดูแลกริด
    if(nb == 0 && ns == 0 && algo && spread_ok && !waiting)
    {
        int np = CountPending();
        bool stale = (Regrid_Min > 0 && g_grid_time > 0 && now - g_grid_time >= Regrid_Min * 60);
        if(np == 0 || g_center == 0 || stale)
        {
            if(np > 0) DeleteAllPending();
            PlaceGrid();
        }
    }

    string st = !algo ? "⛔ Algo Trading ปิด" : waiting ? "⏸️ รอตลาดเปิด" : !spread_ok ? "💱 Spread กว้าง" : "✅ ทำงาน";
    Comment("EA_POSEIDON_WOLF_GRID_V1  ", st,
            "\nกริดรอบ: ", DoubleToString(g_center, _Digits), "  ออเดอร์รอ: ", CountPending(),
            "\nBuy: ", nb, " ไม้  เฉลี่ย ", DoubleToString(bavg, _Digits), "  P/L ", DoubleToString(bpl, 2),
            "\nSell: ", ns, " ไม้  เฉลี่ย ", DoubleToString(savg, _Digits), "  P/L ", DoubleToString(spl, 2));
}
//+------------------------------------------------------------------+
