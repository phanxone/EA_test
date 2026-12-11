//+------------------------------------------------------------------+
//| EA_POSEIDON_M1_SCALP_V3                                                |
//| สกัลป์ตามเทรนด์ M1: EMA เร็ว/ช้า + ADX                              |
//| เปิดไม้เล็กได้หลายไม้ (จำกัดจำนวน) แต่ละไม้มี SL/TP + ไล่ SL ของตัวเอง   |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 97777;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 อนุญาต Buy
input bool   Enable_Sell        = true;   // 🔴 อนุญาต Sell

input group "=== 2. ล็อต ==="
input bool   Lot_By_Balance     = true;   // 📈 Lot โตตาม Balance
input double Balance_Per_001    = 2000;   // 📈 Balance ทุกเท่านี้ (USC) = 0.01 Lot
input double Fixed_Lot          = 0.01;   // 📦 Lot คงที่ (เมื่อไม่ใช้ตาม Balance)
input double Max_Lot            = 5.0;    // 🛑 Lot สูงสุดต่อไม้

input group "=== 3. สัญญาณ (M1) ==="
input ENUM_TIMEFRAMES Signal_TF = PERIOD_M1; // 🕒 TF สัญญาณ
input int    EMA_Fast           = 20;     // 📈 EMA เร็ว
input int    EMA_Slow           = 50;     // 📈 EMA ช้า
input int    ADX_Period         = 14;     // 💪 ADX
input double ADX_Min            = 20.0;   // 💪 ADX ต้องมากกว่าเท่านี้ (ตลาดมีแรง)
input bool   Need_DI            = true;   // 💪 Buy ต้อง +DI > -DI / Sell ต้อง -DI > +DI

input group "=== 4. จำนวนไม้ ==="
input int    Max_Positions      = 3;      // 🔢 ถือพร้อมกันได้สูงสุดกี่ไม้
input double Min_Gap_USD        = 0.50;   // 📏 ไม้ใหม่ต้องห่างไม้ล่าสุดอย่างน้อยกี่ $
input bool   One_Per_Bar        = true;   // 🕯️ เปิดได้ 1 ไม้ต่อ 1 แท่ง

input group "=== 5. SL / TP ต่อไม้ ==="
input double SL_USD             = 1.5;    // 🛡️ SL ($)
input double TP_USD             = 3.0;    // 🎯 TP ($)
input bool   Use_Trail          = true;   // 🏃 ไล่ SL
input double Trail_Start_USD    = 1.5;    // 🏃 กำไรถึงกี่ $ ถึงเริ่มไล่
input double Trail_Dist_USD     = 1.0;    // 🏃 SL ตามหลังราคากี่ $

input group "=== 6. ตัวกัน ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อน
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ก่อนตลาดปิดพัก: ปิดทุกไม้ ไม่ถือข้ามช่วงปิด
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 15;     // 🌙 ทำก่อนปิดกี่นาที
input bool   Use_Trade_Hours    = false;  // 🕗 เปิดไม้ใหม่เฉพาะช่วงเวลา (เวลาไทย)
input int    Trade_Start_Hour   = 8;      // 🕗 เริ่ม (ชั่วโมง เวลาไทย)
input int    Trade_End_Hour     = 18;     // 🕗 หยุดเปิดไม้ใหม่ (ชั่วโมง เวลาไทย)
input int    Tester_Server_GMT  = 2;      // 🧪 เทสเท่านั้น: เวลาเซิร์ฟเวอร์ GMT+กี่ชม. (MetaQuotes = 2)

CTrade        trade;
CPositionInfo pos;
int      hFast = INVALID_HANDLE, hSlow = INVALID_HANDLE, hADX = INVALID_HANDLE;
datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0;
int      g_sig = 0;

int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    hFast = iMA(_Symbol, Signal_TF, EMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
    hSlow = iMA(_Symbol, Signal_TF, EMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
    hADX  = iADX(_Symbol, Signal_TF, ADX_Period);
    if(hFast == INVALID_HANDLE || hSlow == INVALID_HANDLE || hADX == INVALID_HANDLE) return INIT_FAILED;
    return INIT_SUCCEEDED;
}
void OnDeinit(const int reason) { Comment(""); }

double NP(double p) { return NormalizeDouble(p, _Digits); }
double MinDist() { return (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point + 2 * _Point; }

double CalcLot()
{
    double lot = Fixed_Lot;
    if(Lot_By_Balance && Balance_Per_001 > 0) lot = MathFloor(AccountInfoDouble(ACCOUNT_BALANCE) / Balance_Per_001) * 0.01;
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); if(step <= 0) step = 0.01;
    lot = MathFloor(lot / step + 1e-9) * step;
    lot = MathMax(lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
    lot = MathMin(lot, MathMin(Max_Lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)));
    return NormalizeDouble(lot, 2);
}

double Buf(int h, int buf, int shift)
{
    double v[1];
    if(CopyBuffer(h, buf, shift, 1, v) != 1) return 0;
    return v[0];
}

// สัญญาณจากแท่งที่ปิดแล้ว: 1 = Buy, -1 = Sell, 0 = ไม่มี
int Signal()
{
    double c  = iClose(_Symbol, Signal_TF, 1);
    double f  = Buf(hFast, 0, 1), s = Buf(hSlow, 0, 1);
    double ax = Buf(hADX, 0, 1), pdi = Buf(hADX, 1, 1), mdi = Buf(hADX, 2, 1);
    if(c <= 0 || f <= 0 || s <= 0 || ax <= 0) return 0;
    if(ax < ADX_Min) return 0;
    if(c > f && f > s && (!Need_DI || pdi > mdi)) return 1;
    if(c < f && f < s && (!Need_DI || mdi > pdi)) return -1;
    return 0;
}

int CountPos(double &last_price, datetime &last_time)
{
    int n = 0; last_price = 0; last_time = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        n++;
        if(pos.Time() >= last_time) { last_time = pos.Time(); last_price = pos.PriceOpen(); }
    }
    return n;
}

void CloseAll(string why)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            if(trade.PositionClose(pos.Ticket())) Print(why, " ปิด #", pos.Ticket());
}

// เวลาไทย (GMT+7): เทรดจริงใช้ TimeGMT / ใน Tester ใช้เวลาเซิร์ฟเวอร์ - Tester_Server_GMT
datetime ThaiTime()
{
    if(MQLInfoInteger(MQL_TESTER)) return TimeCurrent() - Tester_Server_GMT * 3600 + 7 * 3600;
    return TimeGMT() + 7 * 3600;
}

bool InTradeHours()
{
    if(!Use_Trade_Hours) return true;
    MqlDateTime t; TimeToStruct(ThaiTime(), t);
    return (Trade_Start_Hour <= Trade_End_Hour) ? (t.hour >= Trade_Start_Hour && t.hour < Trade_End_Hour)
                                                : (t.hour >= Trade_Start_Hour || t.hour < Trade_End_Hour);
}

bool NearBreak()
{
    if(!Use_Break_Guard) return false;
    MqlDateTime t; TimeToStruct(TimeCurrent(), t);
    int sec = t.hour * 3600 + t.min * 60 + t.sec, brk = Break_Hour_Server * 3600, pre = Break_Before_Min * 60;
    if(sec >= brk - pre && sec < brk) return true;
    datetime from, to;
    for(uint i = 0; i < 10; i++)
    {
        if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)t.day_of_week, i, from, to)) break;
        int f = (int)(from % 86400), e = (int)(to % 86400); if(e == 0) e = 86400;
        if(sec >= f && sec < e && e < 86400 && e - sec <= pre) return true;
    }
    return false;
}

void TrailAll()
{
    if(!Use_Trail) return;
    double md = MinDist();
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        double open = pos.PriceOpen(), sl = pos.StopLoss(), tp = pos.TakeProfit();
        if(pos.PositionType() == POSITION_TYPE_BUY)
        {
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            if(bid - open < Trail_Start_USD) continue;
            double nsl = NP(MathMin(bid - Trail_Dist_USD, bid - md));
            if(nsl > sl + _Point) trade.PositionModify(pos.Ticket(), nsl, tp);
        }
        else
        {
            double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            if(open - ask < Trail_Start_USD) continue;
            double nsl = NP(MathMax(ask + Trail_Dist_USD, ask + md));
            if(sl == 0 || nsl < sl - _Point) trade.PositionModify(pos.Ticket(), nsl, tp);
        }
    }
}

void OnTick()
{
    datetime now = TimeCurrent();
    bool open_block = false;
    if(Use_Open_Wait)
    {
        datetime last = (g_last_tick > 0) ? g_last_tick : iTime(_Symbol, PERIOD_M1, 1);
        if(last > 0 && now - last >= Open_Gap_Min * 60) { g_wait_until = now + Open_Wait_Min * 60; Print("⏸️ ตลาดเพิ่งเปิด -> รอ ", Open_Wait_Min, " นาที"); }
        g_last_tick = now;
        open_block = (now < g_wait_until);
    }

    if(NearBreak()) { CloseAll("🌙 ใกล้ตลาดปิดพัก"); Comment("EA_POSEIDON_M1_SCALP_V3  🌙 ใกล้ตลาดปิดพัก ไม่เทรด"); return; }

    TrailAll();

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (Max_Spread_USD <= 0 || ask - bid <= Max_Spread_USD);
    g_sig = Signal();

    double last_price; datetime last_time;
    int n = CountPos(last_price, last_time);
    datetime bar = iTime(_Symbol, Signal_TF, 0);

    bool in_hours = InTradeHours();
    bool can = !open_block && spread_ok && in_hours && g_sig != 0 && n < Max_Positions;
    if(can && One_Per_Bar && bar == g_last_bar) can = false;
    if(can && n > 0)
    {
        double px = (g_sig > 0) ? ask : bid;
        if(MathAbs(px - last_price) < Min_Gap_USD) can = false;
    }
    if(can)
    {
        double lot = CalcLot();
        bool ok = false;
        if(g_sig > 0 && Enable_Buy)
            ok = trade.Buy(lot, _Symbol, 0, NP(ask - SL_USD), NP(ask + TP_USD), "M1 Buy");
        else if(g_sig < 0 && Enable_Sell)
            ok = trade.Sell(lot, _Symbol, 0, NP(bid + SL_USD), NP(bid - TP_USD), "M1 Sell");
        if(ok) g_last_bar = bar;
    }

    string sg = (g_sig > 0) ? "Buy" : (g_sig < 0 ? "Sell" : "รอ");
    Comment(StringFormat("EA_POSEIDON_M1_SCALP_V3  %s\nสัญญาณ: %s   ADX: %.1f\nไม้: %d / %d   Lot: %.2f   Spread: %.2f\nSL $%.2f  TP $%.2f  ไล่ SL $%.2f",
            open_block ? "⏸️ รอตลาดเปิด" : (!in_hours ? "🕗 นอกเวลาเทรด" : (spread_ok ? "TRADING" : "Spread กว้าง")),
            sg, Buf(hADX, 0, 1), n, Max_Positions, CalcLot(), ask - bid, SL_USD, TP_USD, Trail_Dist_USD));
}
//+------------------------------------------------------------------+
