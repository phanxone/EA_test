//+------------------------------------------------------------------+
//| EA POSEIDON S2C                                                     |
//| ถัว Buy/Sell ระยะ $2 ล็อต x1.2 | ไม้แรกตามสีแท่ง M5 | เปิดได้ตลอดเวลา |
//| ปิดรวมทุกไม้เมื่อกำไร >= จำนวนไม้ x ไม้ละ 1 USC                    |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo pos;

input group "=== ล็อต / ถัว ==="
input double Start_Lot       = 0.01;   // 📦 ล็อตไม้แรก
input double Lot_Mult        = 1.2;    // ✖️ ไม้ถัวคูณ
input double Max_Lot         = 5.0;    // 📦 ล็อตสูงสุดต่อไม้
input double First_Grid_USD  = 5.0;   // 📏 ระยะถัวไม้ที่ 2 (จากไม้แรก) $5 = 500 จุด
input double Grid_USD        = 4.5;   // 📏 ระยะถัวไม้ที่ 3 เป็นต้นไป ($)

input group "=== ไม้แรก ==="
input ENUM_TIMEFRAMES Entry_TF = PERIOD_M5; // 🕯️ เช็คเปิดไม้แรกทุกกี่นาที (ทุกแท่งใหม่ของ TF นี้)
input ENUM_TIMEFRAMES Dir_TF   = PERIOD_H1; // 🕯️ ดูสีแท่งปัจจุบันของ TF นี้ (เขียว = Buy, แดง = Sell)
input int    Opp_Min_Orders  = 5;      // 🔄 เปิดไม้สวนได้เมื่ออีกฝั่งถัวถึงกี่ไม้

input group "=== ปิดกำไร ==="
input double Per_Order_USC   = 1.0;    // 💰 เป้าเริ่มเทรล: กำไรต่อไม้ (10 ไม้ -> 10) ต่อล็อตเริ่ม 0.01
input double Trail_Keep_Pct  = 70.0;   // 📉 ถึงเป้าแล้ว ปิดเมื่อกำไรย่อเหลือ % ของยอดสูงสุด

input group "=== เวลาเทรด (เวลาไทย) ==="
input bool   Use_Trade_Hours   = false; // ⏰ เปิด/ปิด ช่วงเวลาเทรด (false = เทรดได้ตลอด)
input int    Trade_Start_Hour  = 7;    // ⏰ เริ่มเปิดรอบใหม่ (ชั่วโมง)
input int    Trade_End_Hour    = 22;   // ⏰ หยุดเปิดรอบใหม่ (มีไม้ค้าง -> ถัว/ปิดต่อจนจบ)
input int    Tester_Server_GMT = 2;    // 🧪 เทสเท่านั้น: เวลาเซิร์ฟเวอร์ GMT+? (MetaQuotes-Demo = 2)

input group "=== ตัวกัน ==="
input double Max_Spread_USD  = 0.60;   // 🛡️ Spread เกินนี้ ไม่เปิดไม้ใหม่
input ulong  Magic           = 65151;  // 🔑 Magic

datetime g_last_bar = 0;
double   g_peak     = 0;
bool     g_armed    = false;

//+------------------------------------------------------------------+
int OnInit()
{
    if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
    {
        Alert("EA นี้ต้องใช้บัญชี Hedging");
        return INIT_FAILED;
    }
    trade.SetExpertMagicNumber(Magic);
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { Comment(""); }

//+------------------------------------------------------------------+
double NormLot(double v)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double mx   = MathMin(Max_Lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
    if(step <= 0) step = 0.01;
    v = MathRound(v / step) * step;
    if(v < mn) v = mn;
    if(v > mx) v = mx;
    return NormalizeDouble(v, 2);
}

bool InTradeTime()
{
    if(!Use_Trade_Hours) return true;
    datetime th = MQLInfoInteger(MQL_TESTER) ? TimeCurrent() - Tester_Server_GMT * 3600 + 7 * 3600
                                             : TimeGMT() + 7 * 3600;
    MqlDateTime t; TimeToStruct(th, t);
    if(Trade_Start_Hour <= Trade_End_Hour) return t.hour >= Trade_Start_Hour && t.hour < Trade_End_Hour;
    return t.hour >= Trade_Start_Hour || t.hour < Trade_End_Hour;
}

void CloseAll()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            trade.PositionClose(pos.Ticket());
}

//+------------------------------------------------------------------+
void OnTick()
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (ask - bid) <= Max_Spread_USD;

    // --- สแกนไม้ ---
    int nb = 0, ns = 0;
    double lo_buy = DBL_MAX, hi_sell = 0, profit = 0, lots = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        profit += pos.Profit() + pos.Swap() + pos.Commission();
        lots   += pos.Volume();
        if(pos.PositionType() == POSITION_TYPE_BUY) { nb++; lo_buy  = MathMin(lo_buy,  pos.PriceOpen()); }
        else                                         { ns++; hi_sell = MathMax(hi_sell, pos.PriceOpen()); }
    }
    int total = nb + ns;
    double scale  = Start_Lot / 0.01;
    double target = total * Per_Order_USC * scale;

    // --- ปิดกำไรรวม: ถึงเป้า -> เริ่มเทรล, ย่อจากยอดสูงสุดถึง Trail_Keep_Pct% -> ปิด ---
    if(total == 0) { g_peak = 0; g_armed = false; }
    else
    {
        if(!g_armed && profit >= target) { g_armed = true; g_peak = profit; Print("🎯 ถึงเป้า ", DoubleToString(target, 2), " เริ่มเทรล"); }
        if(g_armed)
        {
            if(profit > g_peak) g_peak = profit;
            double keep = g_peak * Trail_Keep_Pct / 100.0;
            if(profit <= keep)
            {
                CloseAll();
                Print("💰 ปิดทั้งหมด ", total, " ไม้ (Lot ", DoubleToString(lots, 2), ") กำไร ", DoubleToString(profit, 2),
                      " | สูงสุด ", DoubleToString(g_peak, 2), " | เก็บ ", DoubleToString(Trail_Keep_Pct, 0), "%");
                g_peak = 0; g_armed = false;
                return;
            }
        }
    }

    // --- ถัว (ไม่จำกัดไม้) ---
    if(spread_ok)
    {
        if(nb > 0 && ask <= lo_buy - (nb == 1 ? First_Grid_USD : Grid_USD))
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, nb));
            if(trade.Buy(v, _Symbol, 0, 0, 0, "S2C Grid Buy")) Print("➕ ถัว Buy ไม้ที่ ", nb + 1, " ล็อต ", DoubleToString(v, 2));
        }
        if(ns > 0 && bid >= hi_sell + (ns == 1 ? First_Grid_USD : Grid_USD))
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, ns));
            if(trade.Sell(v, _Symbol, 0, 0, 0, "S2C Grid Sell")) Print("➕ ถัว Sell ไม้ที่ ", ns + 1, " ล็อต ", DoubleToString(v, 2));
        }
    }

    // --- ไม้แรก: แท่งใหม่ ดูสีแท่งที่ปิดล่าสุด ---
    datetime bt = iTime(_Symbol, Entry_TF, 0);
    bool in_time = InTradeTime();
    if(bt != g_last_bar && spread_ok && (in_time || total > 0))
    {
        g_last_bar = bt;
        double o = iOpen(_Symbol, Dir_TF, 0), c = iClose(_Symbol, Dir_TF, 0);
        if(c > o && nb == 0 && (ns == 0 || ns >= Opp_Min_Orders))
        {
            if(trade.Buy(NormLot(Start_Lot), _Symbol, 0, 0, 0, "S2C First Buy")) Print("🟢 H1 เขียว -> เปิด Buy ไม้แรก");
        }
        else if(c < o && ns == 0 && (nb == 0 || nb >= Opp_Min_Orders))
        {
            if(trade.Sell(NormLot(Start_Lot), _Symbol, 0, 0, 0, "S2C First Sell")) Print("🔴 H1 แดง -> เปิด Sell ไม้แรก");
        }
    }

    Comment(StringFormat("EA POSEIDON S2C\n%s\nBuy %d | Sell %d | Lot %.2f\nกำไร %.2f / เป้า %.2f\n%s\nSpread %.2f%s",
                         in_time ? "⏰ ในเวลาเทรด" : (total > 0 ? "⏰ นอกเวลา: เคลียร์ไม้ค้าง" : "⏰ นอกเวลา: พัก"),
                         nb, ns, lots, profit, target,
                         g_armed ? StringFormat("เทรล: สูงสุด %.2f -> ปิดที่ %.2f", g_peak, g_peak * Trail_Keep_Pct / 100.0) : "ยังไม่ถึงเป้า",
                         ask - bid, spread_ok ? "" : " (กว้าง: หยุดเปิดไม้)"));
}
//+------------------------------------------------------------------+
