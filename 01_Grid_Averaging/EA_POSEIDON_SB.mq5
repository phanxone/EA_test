//+------------------------------------------------------------------+
//| EA_POSEIDON_SB                                                      |
//| ไม้แรก: เทรนด์ H4 + M15 ตรงกัน -> เข้าที่แท่ง M5 สีตามทิศ           |
//| ถัวฝั่งเดียว ระยะ $1.5 ล็อต x1.2 | กำไรรวม >= 1 USC ปิดทั้งหมด       |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo pos;

input group "=== 1. ทั่วไป ==="
input ulong  Magic           = 71111;  // 🔑 Magic
input bool   Enable_Buy      = true;   // 🟢 เปิด Buy ได้
input bool   Enable_Sell     = true;   // 🔴 เปิด Sell ได้

input group "=== 2. ล็อต / ถัว ==="
input double Start_Lot       = 0.01;   // 📦 ล็อตไม้แรก
input double Lot_Mult        = 1.2;    // ✖️ ไม้ถัวคูณ
input double Max_Lot         = 5.0;    // 🛑 ล็อตสูงสุดต่อไม้
input double Grid_USD        = 1.5;    // 📏 ระยะถัว ($) 1.5 = 150 จุด

input group "=== 3. ไม้แรก (H4 + M15 -> เข้าที่ M5) ==="
input ENUM_TIMEFRAMES Big_TF   = PERIOD_H4;  // 🧭 TF ใหญ่
input int    Big_EMA          = 50;          // 🧭 TF ใหญ่: ราคาปิดเหนือ EMA = ขึ้น / ใต้ = ลง
input ENUM_TIMEFRAMES Mid_TF   = PERIOD_M15; // 🧭 TF กลาง
input int    Mid_EMA_Fast     = 20;          // 🧭 TF กลาง: EMA เร็ว
input int    Mid_EMA_Slow     = 50;          // 🧭 TF กลาง: EMA เร็ว > ช้า = ขึ้น / ต่ำกว่า = ลง
input ENUM_TIMEFRAMES Entry_TF = PERIOD_M5;  // 🕯️ TF เข้าไม้: แท่งที่ปิดล่าสุดสีตามทิศ (เขียว=Buy แดง=Sell)

input group "=== 4. ปิดกำไร ==="
input double Target_USC      = 1.0;    // 💰 กำไรรวมถึงเท่านี้ (USC ต่อล็อตเริ่ม 0.01) -> ปิดทุกไม้

input group "=== 4.1 เปิดไม้สวน (ล็อก +0.01) ==="
input bool   Use_Hedge       = true;   // 🔒 ติดลบถึงเกณฑ์ -> เปิดฝั่งตรงข้าม ล็อตรวม + 0.01 แล้วหยุดถัว
input double Hedge_Loss_Pct  = 30;     // 🔒 ติดลบถึงกี่ % ของ Balance -> เปิดไม้สวน (0 = ไม่ใช้)
input double Hedge_Margin_Lvl = 1000;  // 🔒 หรือ Margin Level ต่ำกว่ากี่ % -> เปิดไม้สวน (0 = ไม่ใช้)
input double Hedge_Loss_USC  = 0;      // 🔒 หรือ ติดลบถึงกี่ USC -> เปิดไม้สวน (0 = ไม่ใช้)
input double Hedge_Extra_Lot = 0.01;   // 🔒 ไม้สวนมากกว่าฝั่งที่ติดกี่ล็อต
input bool   Use_Unlock      = true;   // 🔓 ราคาย่อกลับมาถึงราคาไม้ล็อก -> ปิดไม้ล็อก (ห้ามติดลบ)
input double Unlock_Arm_USD  = 1.0;    // 🔓 ราคาต้องวิ่งออกจากจุดล็อกก่อนกี่ $ (ทางไหนก็ได้) ถึงเริ่มเฝ้าปลด
input double Unlock_Buffer_USD = 0.30; // 🔓 ปิดก่อนถึงราคาล็อกกี่ $ (กันติดลบจาก spread/สลิป)
input bool   No_Grid_Over_Lock = true; // 🚫 ติดลบเกินเกณฑ์ล็อก % (เช่นหลังปลดล็อก) -> ห้ามถัวเพิ่ม
input double Hard_Lock_Pct   = 40;     // 🧱 ติดลบเกินกี่ % ของทุน -> ล็อกทันที ไม่ต้องรอระยะล็อกใหม่ (0 = ไม่ใช้)
input double Relock_Gap_USD  = 3.0;  // 🔁 ปลดล็อกแล้ว ราคาต้องเลยจุดล็อกเดิมกี่ $ ถึงล็อกใหม่

input group "=== 4.2 ล็อกแล้วเริ่มถัวชุดใหม่ (0.01) ==="
input bool   Use_Leg         = true;   // 🆕 ระหว่างล็อก เริ่มถัวชุดใหม่จากล็อตเริ่ม (ใช้สัญญาณไม้แรกเดิม)
input double Leg_Grid_USD    = 6.5;    // 🆕 ระยะถัวชุดใหม่ ($) 6.5 = 650 จุด
input double Leg_Target_USC  = 10.0;   // 🆕 ชุดใหม่กำไรถึงเท่านี้ (USC ต่อล็อตเริ่ม 0.01) -> ปิดชุดใหม่ เก็บเข้ากระเป๋า
input bool   Leg_Pay_Unlock  = true;   // 🆕 กำไรที่เก็บได้ จ่ายค่าปลดไม้ล็อกได้ (ปลดได้เมื่อ ไม้ล็อก + กำไรที่เก็บ >= 0)

input group "=== 5. ตัวกัน ==="
input double Max_Spread_USD  = 0.60;   // 🛡️ Spread เกินนี้ ไม่เปิดไม้ใหม่ (ไม้แรก+ไม้ถัว)

int      h_big = INVALID_HANDLE, h_fast = INVALID_HANDLE, h_slow = INVALID_HANDLE;
datetime g_last_bar = 0;
int      g_big = 0, g_mid = 0;
int      g_armed = 0;         // 0 = ยังไม่เฝ้า / 1 = ราคาวิ่งไปทางกำไรไม้ล็อกแล้ว / -1 = วิ่งไปทางขาดทุนแล้ว
double   g_lock_price = 0;    // ราคาไม้ล็อกล่าสุดที่ปลดไป (กันล็อกซ้ำทันที)
int      g_lock_dir = 0;      // 1 = ล็อกด้วย Buy (ฝั่งติด Sell) / -1 = ล็อกด้วย Sell
datetime g_cycle_start = 0;   // เริ่มรอบ (นับกำไรที่ปิดไปแล้วตั้งแต่ตอนนี้)
double   g_bank = 0;          // กำไร/ขาดทุนที่ปิดไปแล้วในรอบนี้
int      g_last_cnt = -1;
string   GVName(string k) { return "SB_" + (string)Magic + "_" + _Symbol + "_" + k; }


// 💱 ค่าที่ตั้งเป็น USC -> แปลงเป็นสกุลเงินของบัญชี (บัญชี/เทสเป็น USD = หาร 100, USC = เท่าเดิม)
double UscK()
{
    string c = AccountInfoString(ACCOUNT_CURRENCY);
    StringToUpper(c);
    if(c == "USD") return 0.01;
    return 1.0;
}
//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    if(Use_Hedge && AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
        Alert("⚠️ บัญชีนี้ไม่ใช่ Hedging: เปิดไม้สวนไม่ได้ (จะไปหักล้างไม้เดิมแทน)");
    h_big  = iMA(_Symbol, Big_TF, Big_EMA,      0, MODE_EMA, PRICE_CLOSE);
    h_fast = iMA(_Symbol, Mid_TF, Mid_EMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
    h_slow = iMA(_Symbol, Mid_TF, Mid_EMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
    if(h_big == INVALID_HANDLE || h_fast == INVALID_HANDLE || h_slow == INVALID_HANDLE)
    {
        Print("❌ สร้าง EMA ไม่ได้");
        return INIT_FAILED;
    }
    if(GlobalVariableCheck(GVName("lockp"))) g_lock_price = GlobalVariableGet(GVName("lockp"));
    if(GlobalVariableCheck(GVName("lockd"))) g_lock_dir   = (int)GlobalVariableGet(GVName("lockd"));
    if(GlobalVariableCheck(GVName("armed"))) g_armed      = (int)GlobalVariableGet(GVName("armed"));
    if(GlobalVariableCheck(GVName("cyc")))   g_cycle_start = (datetime)(long)GlobalVariableGet(GVName("cyc"));
    g_last_cnt = -1;
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    IndicatorRelease(h_big); IndicatorRelease(h_fast); IndicatorRelease(h_slow);
    Comment("");
}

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

double Buf(int h, int shift)
{
    double b[1];
    if(CopyBuffer(h, 0, shift, 1, b) != 1) return 0;
    return b[0];
}

// 1 = ขึ้น / -1 = ลง / 0 = ไม่ชัด (ใช้แท่งที่ปิดแล้ว)
int BigTrend()
{
    double e = Buf(h_big, 1), c = iClose(_Symbol, Big_TF, 1);
    if(e <= 0 || c <= 0) return 0;
    return c > e ? 1 : (c < e ? -1 : 0);
}

int MidTrend()
{
    double f = Buf(h_fast, 1), s = Buf(h_slow, 1);
    if(f <= 0 || s <= 0) return 0;
    return f > s ? 1 : (f < s ? -1 : 0);
}

// เปิดไม้สวน ล็อตใหญ่เกินที่โบรกให้ต่อ 1 ออเดอร์ -> แบ่งเป็นหลายออเดอร์
bool SendHedge(bool buy, double vol)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    vol = MathRound(vol / step) * step;
    bool ok = true;
    trade.SetExpertMagicNumber(Magic + 1);   // ไม้ล็อกใช้ Magic+1 แยกจากไม้ถัว
    while(vol >= step - 1e-9)
    {
        double v = NormalizeDouble(MathMin(vol, mx), 2);
        bool r = buy ? trade.Buy(v, _Symbol, 0, 0, 0, "SB Hedge Buy") : trade.Sell(v, _Symbol, 0, 0, 0, "SB Hedge Sell");
        if(!r) { ok = false; Print("❌ เปิดไม้สวนไม่ได้ ", trade.ResultRetcodeDescription()); break; }
        vol -= v;
    }
    trade.SetExpertMagicNumber(Magic);
    return ok;
}

bool IsMine()  { return pos.Symbol() == _Symbol && pos.Magic() >= Magic && pos.Magic() <= Magic + 2; }
bool IsLeg()   { return pos.Magic() == Magic + 2; }
bool IsHedge() { return !IsLeg() && (pos.Magic() == Magic + 1 || StringFind(pos.Comment(), "SB Hedge") == 0); }

// กำไร/ขาดทุนที่ปิดไปแล้วตั้งแต่เริ่มรอบ (ไม้ชุดใหม่ที่เก็บกำไร + ไม้ล็อกที่ปลด)
double CalcBank()
{
    if(g_cycle_start == 0 || !HistorySelect(g_cycle_start, TimeCurrent() + 86400)) return 0;
    double s = 0;
    for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
    {
        ulong t = HistoryDealGetTicket(i);
        if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
        long m = HistoryDealGetInteger(t, DEAL_MAGIC);
        if(m < (long)Magic || m > (long)Magic + 2) continue;
        s += HistoryDealGetDouble(t, DEAL_COMMISSION);
        if(HistoryDealGetInteger(t, DEAL_ENTRY) != DEAL_ENTRY_IN)
            s += HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_SWAP);
    }
    return s;
}

void CloseLegs()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && IsMine() && IsLeg())
            trade.PositionClose(pos.Ticket());
}

bool OpenLeg(bool buy, double v, string c)
{
    trade.SetExpertMagicNumber(Magic + 2);
    bool r = buy ? trade.Buy(v, _Symbol, 0, 0, 0, c) : trade.Sell(v, _Symbol, 0, 0, 0, c);
    trade.SetExpertMagicNumber(Magic);
    return r;
}

void SetLockState(double p, int d, int armed)
{
    g_lock_price = p; g_lock_dir = d; g_armed = armed;
    GlobalVariableSet(GVName("lockp"), p);
    GlobalVariableSet(GVName("lockd"), d);
    GlobalVariableSet(GVName("armed"), armed);
}

void CloseAll()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && IsMine())
            trade.PositionClose(pos.Ticket());
}

void CloseHedges()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && IsMine() && IsHedge())
            trade.PositionClose(pos.Ticket());
}

//+------------------------------------------------------------------+
void OnTick()
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (Max_Spread_USD <= 0) || (ask - bid) <= Max_Spread_USD;

    // --- สแกนไม้ ---
    int nb = 0, ns = 0, nh = 0;
    double lo_buy = DBL_MAX, hi_sell = 0, profit = 0, lots = 0;
    double buy_lots = 0, sell_lots = 0;            // ไม้ถัว
    double h_lots = 0, h_px = 0, h_profit = 0;     // ไม้ล็อก
    bool   h_buy = false;
    int    nl = 0;                                 // ไม้ชุดใหม่
    double l_lo = DBL_MAX, l_hi = 0, l_profit = 0, l_lots = 0, g_profit = 0;
    bool   l_buy = false;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || !IsMine()) continue;
        double pr = pos.Profit() + pos.Swap() + pos.Commission();
        profit += pr;
        lots   += pos.Volume();
        if(IsLeg())
        {
            nl++; l_profit += pr; l_lots += pos.Volume();
            l_buy = (pos.PositionType() == POSITION_TYPE_BUY);
            l_lo = MathMin(l_lo, pos.PriceOpen()); l_hi = MathMax(l_hi, pos.PriceOpen());
            continue;
        }
        if(IsHedge())
        {
            nh++; h_lots += pos.Volume(); h_px += pos.PriceOpen() * pos.Volume(); h_profit += pr;
            h_buy = (pos.PositionType() == POSITION_TYPE_BUY);
            continue;
        }
        g_profit += pr;
        if(pos.PositionType() == POSITION_TYPE_BUY) { nb++; buy_lots  += pos.Volume(); lo_buy  = MathMin(lo_buy,  pos.PriceOpen()); }
        else                                         { ns++; sell_lots += pos.Volume(); hi_sell = MathMax(hi_sell, pos.PriceOpen()); }
    }
    double h_avg = h_lots > 0 ? h_px / h_lots : 0;
    int total = nb + ns + nh + nl;
    double scale  = (Start_Lot / 0.01) * UscK();
    double target = Target_USC * scale;
    if(total == 0 && (g_lock_dir != 0 || g_armed)) SetLockState(0, 0, false);

    // --- รอบ: ไม่มีไม้ = เริ่มรอบใหม่ / จำนวนไม้เปลี่ยน = คำนวณกำไรที่ปิดไปแล้วใหม่ ---
    if(total == 0 && g_last_cnt != 0)
    {
        g_cycle_start = TimeCurrent() + 1; g_bank = 0;
        GlobalVariableSet(GVName("cyc"), (double)g_cycle_start);
    }
    else if(total != g_last_cnt) g_bank = CalcBank();
    g_last_cnt = total;
    double cyc = g_bank + profit;   // กำไรทั้งรอบ = ที่ปิดไปแล้ว + ที่ลอยอยู่

    // --- ปิดกำไรรวม (นับกำไรที่เก็บจากชุดใหม่ด้วย) ---
    if(total > 0 && cyc >= target)
    {
        CloseAll();
        Print("💰 ปิดทั้งหมด ", total, " ไม้ (Lot ", DoubleToString(lots, 2), ") กำไรรอบ ", DoubleToString(cyc, 2),
              " (ลอย ", DoubleToString(profit, 2), " + เก็บไว้ ", DoubleToString(g_bank, 2), ")");
        return;
    }

    // --- 🆕 ชุดใหม่กำไรถึงเป้า -> ปิดชุดใหม่ เก็บกำไร ---
    if(nl > 0 && l_profit >= Leg_Target_USC * scale)
    {
        CloseLegs();
        Print("🆕 ปิดชุดใหม่ ", nl, " ไม้ (Lot ", DoubleToString(l_lots, 2), ") เก็บกำไร ", DoubleToString(l_profit, 2),
              " | รวมเก็บไว้ ", DoubleToString(g_bank + l_profit, 2));
        return;
    }

    // --- มีไม้ทั้ง 2 ฝั่ง = ล็อกอยู่ -> ไม่ถัว ไม่เปิดไม้แรก รอกำไรรวมถึงเป้า ---
    bool hedged = (nh > 0);

    // --- 🔓 ปลดล็อก: ไม้ล็อกวิ่งได้กำไรแล้ว ราคาย่อกลับมาถึงราคาล็อก -> ปิดไม้ล็อก (ต้องไม่ติดลบ) ---
    string ulk = "";
    if(hedged && Use_Unlock)
    {
        double fav = h_buy ? bid - h_avg : h_avg - ask;   // ไม้ล็อกวิ่งไปทางกำไรกี่ $
        // ต้องวิ่งออกจากจุดล็อกก่อน $Unlock_Arm (ทางไหนก็ได้) ถึงเริ่มเฝ้า -> เพิ่งล็อกจะไม่ปลดทันที
        if(g_armed == 0 && MathAbs(fav) >= Unlock_Arm_USD)
        {
            SetLockState(g_lock_price, g_lock_dir, fav > 0 ? 1 : -1);
            Print("🔓 ราคาวิ่งออกจากจุดล็อก $", DoubleToString(fav, 2), " -> เริ่มเฝ้า ย่อกลับถึงราคาล็อกจะปิดไม้ล็อก");
        }
        // วิ่งไปทางกำไรแล้วย่อกลับ (fav <= buffer) / วิ่งไปทางขาดทุนแล้วกลับมา (fav >= -buffer)
        double pay = (Leg_Pay_Unlock && g_bank > 0) ? g_bank : 0;
        bool at_lock = (g_armed == 1 && fav <= Unlock_Buffer_USD) || (g_armed == -1 && fav >= -Unlock_Buffer_USD);
        if(at_lock)
        {
            if(h_profit + pay >= 0)
            {
                CloseHedges();
                SetLockState(h_avg, h_buy ? 1 : -1, false);
                Print("🔓 ราคาย่อกลับถึงราคาล็อก ", DoubleToString(h_avg, 2), " -> ปิดไม้ล็อก ", DoubleToString(h_lots, 2),
                      " ได้ ", DoubleToString(h_profit, 2), (h_profit < 0 ? " (จ่ายด้วยกำไรที่เก็บไว้ " + DoubleToString(g_bank, 2) + ")" : ""),
                      " -> กลับไปถัวต่อ");
                return;
            }
            ulk = StringFormat(" | ถึงจุดปลด แต่ไม้ล็อก %.2f + เก็บไว้ %.2f ยังติดลบ: รอ", h_profit, pay);
        }
        else ulk = g_armed != 0 ? StringFormat(" | 🔓 รอราคากลับมาที่ %.2f", h_avg)
                           : StringFormat(" | 🔓 รอวิ่ง $%.2f ก่อน", Unlock_Arm_USD);
    }

    // --- ติดลบถึงเกณฑ์ -> เปิดไม้สวน ล็อตรวม + 0.01 ---
    // เกณฑ์ล็อก: อย่างใดอย่างหนึ่งถึงก่อน (% ทุน / Margin Level / USC)
    double bal  = AccountInfoDouble(ACCOUNT_BALANCE);
    double mlv  = AccountInfoDouble(ACCOUNT_MARGIN) > 0 ? AccountInfoDouble(ACCOUNT_MARGIN_LEVEL) : 0;
    double lim_pct = Hedge_Loss_Pct > 0 ? bal * Hedge_Loss_Pct / 100.0 : 0;
    double lim_usc = Hedge_Loss_USC > 0 ? Hedge_Loss_USC * scale : 0;
    string why = "";
    if(lim_pct > 0 && g_profit <= -lim_pct)                              why = StringFormat("ติดลบ %.0f%% ของทุน", Hedge_Loss_Pct);
    else if(Hedge_Margin_Lvl > 0 && mlv > 0 && mlv < Hedge_Margin_Lvl && g_profit < 0) why = StringFormat("Margin Level %.0f%% < %.0f%%", mlv, Hedge_Margin_Lvl);
    else if(lim_usc > 0 && g_profit <= -lim_usc)                         why = "ติดลบถึงเกณฑ์ USC";
    if(Use_Hedge && !hedged && (nb + ns) > 0 && why != "")
    {
        bool hb = (ns > 0);   // Sell ติด -> เปิด Buy
        // เคยปลดล็อกไปแล้ว: ต้องให้ราคาเลยจุดล็อกเดิมไปอีก Relock_Gap ก่อน (กันล็อก-ปลด วนซ้ำ)
        bool gap_ok = true;
        if(g_lock_dir != 0 && g_lock_price > 0 && (g_lock_dir == 1) == hb)
            gap_ok = hb ? ask >= g_lock_price + Relock_Gap_USD : bid <= g_lock_price - Relock_Gap_USD;
        // ข. ติดลบเกิน Hard_Lock_Pct -> ล็อกทันที ไม่ต้องรอระยะ
        if(!gap_ok && Hard_Lock_Pct > 0 && g_profit <= -bal * Hard_Lock_Pct / 100.0)
        { gap_ok = true; why = StringFormat("ติดลบเกิน %.0f%% ล็อกทันที", Hard_Lock_Pct); }
        if(gap_ok)
        {
            double v = (hb ? sell_lots : buy_lots) + Hedge_Extra_Lot;
            if(SendHedge(hb, v))
            {
                SetLockState(g_lock_price, g_lock_dir, false);
                Print("🔒 ", why, " | ติดลบ ", DoubleToString(g_profit, 2), " -> เปิด ", hb ? "Buy " : "Sell ", DoubleToString(v, 2), " สวน (", hb ? "Sell " : "Buy ", DoubleToString(hb ? sell_lots : buy_lots, 2), ")");
            }
            return;
        }
    }

    // --- ถัวฝั่งเดียว (ไม่จำกัดไม้) ---
    // ก. ติดลบเกินเกณฑ์ล็อก (เช่นหลังปลดล็อก) -> ห้ามถัวเพิ่ม ล็อตจะไม่โตต่อ
    bool no_grid = (No_Grid_Over_Lock && lim_pct > 0 && g_profit <= -lim_pct);
    if(spread_ok && !hedged && !no_grid)
    {
        if(nb > 0 && ask <= lo_buy - Grid_USD)
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, nb));
            if(trade.Buy(v, _Symbol, 0, 0, 0, "SB Grid Buy")) Print("➕ ถัว Buy ไม้ที่ ", nb + 1, " ล็อต ", DoubleToString(v, 2));
        }
        if(ns > 0 && bid >= hi_sell + Grid_USD)
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, ns));
            if(trade.Sell(v, _Symbol, 0, 0, 0, "SB Grid Sell")) Print("➕ ถัว Sell ไม้ที่ ", ns + 1, " ล็อต ", DoubleToString(v, 2));
        }
    }

    // --- ไม้แรก: แท่ง M5 ใหม่ + H4 และ M15 ตรงกัน + แท่ง M5 ที่ปิดล่าสุดสีตามทิศ ---
    g_big = BigTrend();
    g_mid = MidTrend();
    datetime bt = iTime(_Symbol, Entry_TF, 0);
    if(total == 0 && bt != g_last_bar && spread_ok)
    {
        g_last_bar = bt;
        double o = iOpen(_Symbol, Entry_TF, 1), c = iClose(_Symbol, Entry_TF, 1);
        if(Enable_Buy && g_big == 1 && g_mid == 1 && c > o)
        {
            if(trade.Buy(NormLot(Start_Lot), _Symbol, 0, 0, 0, "SB First Buy")) Print("🟢 H4+M15 ขึ้น + M5 เขียว -> เปิด Buy ไม้แรก");
        }
        else if(Enable_Sell && g_big == -1 && g_mid == -1 && c < o)
        {
            if(trade.Sell(NormLot(Start_Lot), _Symbol, 0, 0, 0, "SB First Sell")) Print("🔴 H4+M15 ลง + M5 แดง -> เปิด Sell ไม้แรก");
        }
    }

    // --- 🆕 ล็อกอยู่: เริ่มถัวชุดใหม่จาก 0.01 ระยะ Leg_Grid_USD (สัญญาณไม้แรกเดิม) ---
    static datetime leg_bar = 0;
    if(Use_Leg && spread_ok)
    {
        if(nl == 0 && hedged && bt != leg_bar)
        {
            leg_bar = bt;
            double o = iOpen(_Symbol, Entry_TF, 1), c = iClose(_Symbol, Entry_TF, 1);
            if(Enable_Buy && g_big == 1 && g_mid == 1 && c > o)
            { if(OpenLeg(true,  NormLot(Start_Lot), "SB Leg Buy"))  Print("🆕 ล็อกอยู่ -> เริ่มชุดใหม่ Buy ", DoubleToString(Start_Lot, 2)); }
            else if(Enable_Sell && g_big == -1 && g_mid == -1 && c < o)
            { if(OpenLeg(false, NormLot(Start_Lot), "SB Leg Sell")) Print("🆕 ล็อกอยู่ -> เริ่มชุดใหม่ Sell ", DoubleToString(Start_Lot, 2)); }
        }
        else if(nl > 0)
        {
            double v = NormLot(Start_Lot * MathPow(Lot_Mult, nl));
            if(l_buy && ask <= l_lo - Leg_Grid_USD)
            { if(OpenLeg(true,  v, "SB Leg Buy"))  Print("🆕 ถัวชุดใหม่ Buy ไม้ที่ ", nl + 1, " ล็อต ", DoubleToString(v, 2)); }
            if(!l_buy && bid >= l_hi + Leg_Grid_USD)
            { if(OpenLeg(false, v, "SB Leg Sell")) Print("🆕 ถัวชุดใหม่ Sell ไม้ที่ ", nl + 1, " ล็อต ", DoubleToString(v, 2)); }
        }
    }

    string tr = (g_big == 1 && g_mid == 1) ? "ขึ้น (รอ M5 เขียว -> Buy)" :
                (g_big == -1 && g_mid == -1) ? "ลง (รอ M5 แดง -> Sell)" : "ไม่ตรงกัน (ไม่เปิดไม้แรก)";
    if(hedged) tr = StringFormat("🔒 ล็อกอยู่ %s %.2f ที่ %.2f (หยุดถัว)%s", h_buy ? "Buy" : "Sell", h_lots, h_avg, ulk);
    else if(g_lock_dir != 0) tr += StringFormat(" | ปลดล็อกแล้วที่ %.2f", g_lock_price);
    string leg = nl > 0 ? StringFormat("\n🆕 ชุดใหม่ %s %d ไม้ Lot %.2f กำไร %.2f / เป้า %.2f", l_buy ? "Buy" : "Sell", nl, l_lots, l_profit, Leg_Target_USC * scale)
                        : (hedged && Use_Leg ? "\n🆕 ชุดใหม่: รอสัญญาณไม้แรก" : "");
    Comment(StringFormat("EA_POSEIDON_SB\nH4: %s | M15: %s -> %s\nBuy %d | Sell %d | Lot %.2f\nกำไรรอบ %.2f (ลอย %.2f + เก็บไว้ %.2f) / เป้า %.2f\n🔒 ล็อกเมื่อ: ติดลบ -%.0f (%.0f%%) หรือ Margin < %.0f%% (ตอนนี้ %s)%s\nSpread %.2f%s",
                         g_big == 1 ? "ขึ้น" : (g_big == -1 ? "ลง" : "-"),
                         g_mid == 1 ? "ขึ้น" : (g_mid == -1 ? "ลง" : "-"), tr,
                         nb, ns, lots, cyc, profit, g_bank, target, lim_pct, Hedge_Loss_Pct, Hedge_Margin_Lvl,
                         mlv > 0 ? DoubleToString(mlv, 0) + "%" : "-", leg,
                         ask - bid, spread_ok ? "" : " (กว้าง: หยุดเปิดไม้)"));
}
//+------------------------------------------------------------------+
