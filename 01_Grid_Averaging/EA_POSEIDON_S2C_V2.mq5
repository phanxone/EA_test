//+------------------------------------------------------------------+
//| EA POSEIDON S2C V2                                                   |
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
input double Lot_Mult        = 1.1;   // ✖️ ไม้ถัวคูณ
input double Max_Lot         = 5.0;    // 📦 ล็อตสูงสุดต่อไม้
input double Grid_USD        = 2.0;  // 📏 ระยะถัวทุกไม้ ($)

input group "=== ไม้แรก ==="
input ENUM_TIMEFRAMES Entry_TF = PERIOD_M5; // 🕯️ เช็คเปิดไม้แรกทุกกี่นาที (ทุกแท่งใหม่ของ TF นี้)
input ENUM_TIMEFRAMES Dir_TF   = PERIOD_H1; // 🕯️ ดูสีแท่งปัจจุบันของ TF นี้ (เขียว = Buy, แดง = Sell)
input int    Opp_Min_Orders  = 5;      // 🔄 เปิดไม้สวนได้เมื่ออีกฝั่งถัวถึงกี่ไม้

input group "=== ปิดกำไร ==="
input double Single_TP_USC   = 10.0;   // 💰 ปิดทุกไม้ทันทีที่กำไรรวมถึงนี้ (ต่อล็อตเริ่ม 0.01)
input bool   Use_Trail       = false;  // 📉 true = 2 ไม้ขึ้นไปใช้เทรลแทน (ไม้เดียวยังปิดที่ Single_TP_USC)
input double Per_Order_USC   = 1.0;    // 💰 (เทรล) 2 ไม้ขึ้นไป: เป้าเริ่มเทรล กำไรต่อไม้ (10 ไม้ -> 10) ต่อล็อตเริ่ม 0.01
input double Trail_Keep_Pct  = 70.0;   // 📉 ถึงเป้าแล้ว ปิดเมื่อกำไรย่อเหลือ % ของยอดสูงสุด

input group "=== เวลาเทรด (เวลาไทย) ==="
input bool   Use_Trade_Hours   = true;  // ⏰ เปิด/ปิด ช่วงเวลาเทรด (false = เทรดได้ตลอด)
input int    Trade_Start_Hour  = 7;    // ⏰ เริ่มเปิดรอบใหม่ (ชั่วโมง)
input int    Trade_End_Hour    = 24;   // ⏰ หยุดเปิดรอบใหม่ (24 = เที่ยงคืน; มีไม้ค้าง -> ถัว/ปิดต่อจนจบ)
input int    Tester_Server_GMT = 2;    // 🧪 เทสเท่านั้น: เวลาเซิร์ฟเวอร์ GMT+? (MetaQuotes-Demo = 2)

input group "=== ล็อกไม้ ==="
input bool   Use_Lock          = true;  // 🔒 เปิด/ปิด ระบบล็อกไม้
input double Lock_Trigger_USD  = 60.0;  // 🔒 ราคาวิ่งสวนจากไม้แรกของฝั่งนั้นถึง $ นี้ -> เปิดไม้ล็อกล็อตเท่ากัน + หยุดถัว
input double Unlock_Retrace_USD = 3.0;  // 🔓 ปลดล็อกเมื่อราคาเด้งกลับจากจุดสุดทาง $ นี้ (และไม้ล็อกยังกำไร)
input double Relock_USD        = 0.0;   // 🔒 ปลดแล้ว ราคาวิ่งเลยจุดสุดทางเดิมอีก $ นี้ -> ล็อกใหม่
input bool   Stop_Grid_After_Lock = true;  // ⛔ ฝั่งที่เคยล็อกแล้ว ปลดล็อกก็ไม่ถัวเพิ่ม (จนกว่าจะปิดรอบ)
input bool   Cut_With_Lock_Profit = true;  // ✂️ ปลดล็อกได้กำไร -> เอาไปปิดไม้ฝั่งนั้นที่ลบมากสุด

input group "=== ตัวกัน ==="
input double Max_Spread_USD  = 0.60;   // 🛡️ Spread เกินนี้ ไม่เปิดไม้ใหม่
input ulong  Magic           = 65152;  // 🔑 Magic (ไม้ล็อกใช้ Magic + 7)

datetime g_last_bar = 0;
bool     g_unlB     = false; // ฝั่ง Buy เคยปลดล็อกแล้ว (รอบนี้)
bool     g_unlS     = false; // ฝั่ง Sell เคยปลดล็อกแล้ว (รอบนี้)
double   g_lowB     = 0;     // ราคาต่ำสุดตั้งแต่ล็อกฝั่ง Buy
double   g_highS    = 0;     // ราคาสูงสุดตั้งแต่ล็อกฝั่ง Sell
ulong LockMagic() { return Magic + 7; }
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
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && (pos.Magic() == Magic || pos.Magic() == LockMagic()))
            trade.PositionClose(pos.Ticket());
}

// ปิดไม้ล็อกของฝั่งหนึ่ง (ไม้ล็อกฝั่ง Buy = Sell, ฝั่ง Sell = Buy)
void CloseLock(ENUM_POSITION_TYPE lock_type)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == LockMagic() && pos.PositionType() == lock_type)
            trade.PositionClose(pos.Ticket());
}

// เอากำไรไม้ล็อกไปปิดไม้ฝั่งที่ติด เริ่มจากไม้ที่ลบมากสุด (ปิดบางส่วนได้ถ้างบไม่พอทั้งไม้)
void CutLosers(ENUM_POSITION_TYPE side, double budget)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); if(step <= 0) step = 0.01;
    double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double used = 0; int cut = 0;
    while(budget > 0)
    {
        ulong worst = 0; double wpf = 0, wvol = 0;
        for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
            if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic || pos.PositionType() != side) continue;
            double pf = pos.Profit() + pos.Swap() + pos.Commission();
            if(pf < wpf) { wpf = pf; worst = pos.Ticket(); wvol = pos.Volume(); }
        }
        if(worst == 0) break;                       // ไม่มีไม้ติดลบแล้ว
        double loss = -wpf;
        if(loss <= budget)
        {
            if(!trade.PositionClose(worst)) break;
            budget -= loss; used += loss; cut++;
        }
        else
        {
            double v = MathFloor(wvol * budget / loss / step) * step;
            if(v >= mn && v < wvol && trade.PositionClosePartial(worst, NormalizeDouble(v, 2)))
            { used += loss * v / wvol; cut++; }
            break;
        }
    }
    if(cut > 0) Print("✂️ ใช้กำไรไม้ล็อก ", DoubleToString(used, 2), " ตัดไม้ ", (side == POSITION_TYPE_BUY ? "Buy" : "Sell"), " ที่ลบมากสุด ", cut, " ไม้");
}

// เปิดไม้ล็อก (แบ่งเป็นหลายไม้ถ้าเกินล็อตสูงสุดของโบรก)
bool SendLock(bool sell, double vol)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); if(step <= 0) step = 0.01;
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    vol = MathRound(vol / step) * step;
    bool ok = false;
    trade.SetExpertMagicNumber(LockMagic());
    while(vol >= step - 1e-9)
    {
        double v = NormalizeDouble(MathMin(vol, mx), 2);
        bool r = sell ? trade.Sell(v, _Symbol, 0, 0, 0, "S2C2 Lock Buy") : trade.Buy(v, _Symbol, 0, 0, 0, "S2C2 Lock Sell");
        if(!r) break;
        ok = true; vol -= v;
    }
    trade.SetExpertMagicNumber(Magic);
    return ok;
}

//+------------------------------------------------------------------+
void OnTick()
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (ask - bid) <= Max_Spread_USD;

    // --- สแกนไม้ ---
    int nb = 0, ns = 0;
    double lo_buy = DBL_MAX, hi_sell = 0, hi_buy = 0, lo_sell = DBL_MAX, profit = 0, lots = 0, buy_lots = 0, sell_lots = 0;
    double lockB_lots = 0, lockS_lots = 0, lockB_pf = 0, lockS_pf = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol) continue;
        ulong mg = pos.Magic();
        if(mg != Magic && mg != LockMagic()) continue;
        double pf = pos.Profit() + pos.Swap() + pos.Commission();
        profit += pf;
        lots   += pos.Volume();
        if(mg == LockMagic())
        {
            if(pos.PositionType() == POSITION_TYPE_SELL) { lockB_lots += pos.Volume(); lockB_pf += pf; }
            else                                          { lockS_lots += pos.Volume(); lockS_pf += pf; }
            continue;
        }
        if(pos.PositionType() == POSITION_TYPE_BUY)
        { nb++; buy_lots += pos.Volume(); lo_buy = MathMin(lo_buy, pos.PriceOpen()); hi_buy = MathMax(hi_buy, pos.PriceOpen()); }
        else
        { ns++; sell_lots += pos.Volume(); hi_sell = MathMax(hi_sell, pos.PriceOpen()); lo_sell = MathMin(lo_sell, pos.PriceOpen()); }
    }
    int total = nb + ns;
    if(nb == 0) { g_unlB = false; g_lowB  = 0; }
    if(ns == 0) { g_unlS = false; g_highS = 0; }
    // ไม้ล็อกค้างแต่ไม่มีไม้ฝั่งนั้นแล้ว -> ปิดทิ้ง
    if(lockB_lots > 0 && nb == 0) CloseLock(POSITION_TYPE_SELL);
    if(lockS_lots > 0 && ns == 0) CloseLock(POSITION_TYPE_BUY);
    double scale  = Start_Lot / 0.01;
    double target = total * Per_Order_USC * scale;

    // --- ปิดกำไรรวม: ถึงเป้า -> เริ่มเทรล, ย่อจากยอดสูงสุดถึง Trail_Keep_Pct% -> ปิด ---
    if(total == 0) { g_peak = 0; g_armed = false; }
    else if(!Use_Trail)
    {
        target = Single_TP_USC * scale;
        if(profit >= target)
        {
            CloseAll();
            Print("💰 ปิดทั้งหมด ", total, " ไม้ (Lot ", DoubleToString(lots, 2), ") กำไร ", DoubleToString(profit, 2), " / เป้า ", DoubleToString(target, 2));
            return;
        }
    }
    else if(total == 1 && !g_armed)
    {
        target = Single_TP_USC * scale;
        if(profit >= target)
        {
            CloseAll();
            Print("💰 ปิดไม้เดียว กำไร ", DoubleToString(profit, 2), " / เป้า ", DoubleToString(target, 2));
            return;
        }
    }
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

    // --- ล็อกไม้ ---
    if(Use_Lock)
    {
        // ฝั่ง Buy ติด: ราคาลงจากไม้ Buy แรก (สูงสุด) ถึง Lock_Trigger_USD -> Sell ล็อกเท่าล็อต Buy
        // ปลดแล้ว: ล็อกใหม่เมื่อราคาลงเลยจุดต่ำสุดเดิม
        if(lockB_lots > 0)
        {
            if(g_lowB == 0 || bid < g_lowB) g_lowB = bid;
            if(spread_ok && bid >= g_lowB + Unlock_Retrace_USD && lockB_pf > 0)
            {
                CloseLock(POSITION_TYPE_SELL); g_unlB = true; lockB_lots = 0;
                Print("🔓 ปลดล็อกฝั่ง Buy: เด้งจากต่ำสุด ", DoubleToString(g_lowB, 2), " มาที่ ", DoubleToString(bid, 2), " กำไรไม้ล็อก ", DoubleToString(lockB_pf, 2));
                if(Cut_With_Lock_Profit) CutLosers(POSITION_TYPE_BUY, lockB_pf);
                return;
            }
        }
        else if(nb > 0 && (g_unlB ? bid <= g_lowB - Relock_USD : hi_buy - bid >= Lock_Trigger_USD))
        {
            if(SendLock(true, buy_lots))
            {
                lockB_lots = buy_lots; if(g_lowB == 0 || bid < g_lowB) g_lowB = bid;
                Print("🔒 ล็อกฝั่ง Buy: Sell ", DoubleToString(buy_lots, 2), " lot ที่ ", DoubleToString(bid, 2));
            }
        }
        // ฝั่ง Sell ติด: ราคาขึ้นจากไม้ Sell แรก (ต่ำสุด) ถึง Lock_Trigger_USD -> Buy ล็อกเท่าล็อต Sell
        // ปลดแล้ว: ล็อกใหม่เมื่อราคาขึ้นเลยจุดสูงสุดเดิม
        if(lockS_lots > 0)
        {
            if(g_highS == 0 || ask > g_highS) g_highS = ask;
            if(spread_ok && ask <= g_highS - Unlock_Retrace_USD && lockS_pf > 0)
            {
                CloseLock(POSITION_TYPE_BUY); g_unlS = true; lockS_lots = 0;
                Print("🔓 ปลดล็อกฝั่ง Sell: ย่อจากสูงสุด ", DoubleToString(g_highS, 2), " มาที่ ", DoubleToString(ask, 2), " กำไรไม้ล็อก ", DoubleToString(lockS_pf, 2));
                if(Cut_With_Lock_Profit) CutLosers(POSITION_TYPE_SELL, lockS_pf);
                return;
            }
        }
        else if(ns > 0 && (g_unlS ? ask >= g_highS + Relock_USD : ask - lo_sell >= Lock_Trigger_USD))
        {
            if(SendLock(false, sell_lots))
            {
                lockS_lots = sell_lots; if(g_highS == 0 || ask > g_highS) g_highS = ask;
                Print("🔒 ล็อกฝั่ง Sell: Buy ", DoubleToString(sell_lots, 2), " lot ที่ ", DoubleToString(ask, 2));
            }
        }
    }

    // --- ถัว (ไม่จำกัดไม้) ฝั่งที่ล็อกอยู่ไม่ถัว ---
    if(spread_ok)
    {
        if(nb > 0 && lockB_lots == 0 && !(Stop_Grid_After_Lock && g_unlB) && ask <= lo_buy - Grid_USD)
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, nb));
            if(trade.Buy(v, _Symbol, 0, 0, 0, "S2C2 Grid Buy")) Print("➕ ถัว Buy ไม้ที่ ", nb + 1, " ล็อต ", DoubleToString(v, 2));
        }
        if(ns > 0 && lockS_lots == 0 && !(Stop_Grid_After_Lock && g_unlS) && bid >= hi_sell + Grid_USD)
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, ns));
            if(trade.Sell(v, _Symbol, 0, 0, 0, "S2C2 Grid Sell")) Print("➕ ถัว Sell ไม้ที่ ", ns + 1, " ล็อต ", DoubleToString(v, 2));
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
            if(trade.Buy(NormLot(Start_Lot), _Symbol, 0, 0, 0, "S2C2 First Buy")) Print("🟢 H1 เขียว -> เปิด Buy ไม้แรก");
        }
        else if(c < o && ns == 0 && (nb == 0 || nb >= Opp_Min_Orders))
        {
            if(trade.Sell(NormLot(Start_Lot), _Symbol, 0, 0, 0, "S2C2 First Sell")) Print("🔴 H1 แดง -> เปิด Sell ไม้แรก");
        }
    }

    Comment(StringFormat("EA POSEIDON S2C V2\n%s\nBuy %d | Sell %d | Lot %.2f\n🔒 ล็อก Buy %.2f | ล็อก Sell %.2f\nกำไร %.2f / เป้า %.2f\n%s\nSpread %.2f%s",
                         in_time ? "⏰ ในเวลาเทรด" : (total > 0 ? "⏰ นอกเวลา: เคลียร์ไม้ค้าง" : "⏰ นอกเวลา: พัก"),
                         nb, ns, lots, lockB_lots, lockS_lots, profit, target,
                         g_armed ? StringFormat("เทรล: สูงสุด %.2f -> ปิดที่ %.2f", g_peak, g_peak * Trail_Keep_Pct / 100.0) : "ยังไม่ถึงเป้า",
                         ask - bid, spread_ok ? "" : " (กว้าง: หยุดเปิดไม้)"));
}
//+------------------------------------------------------------------+
