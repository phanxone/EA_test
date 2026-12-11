//+------------------------------------------------------------------+
//| EA_POSEIDON_SL_TP_0.1                                               |
//| เทรดเป็นระบบ 4 ขั้น (ถือทีละ 1 ไม้ ตั้ง SL/TP แล้วปล่อยวิ่ง)          |
//|  1) เทรนด์ใหญ่ H4 (ยอด/ก้น): ยกตัว = หา Buy / ต่ำลง = หา Sell        |
//|  2) รอราคาย่อเข้าโซนแนวรับ (Buy) / ดีดเข้าแนวต้าน (Sell) - ไม่ไล่ราคา |
//|  3) M15 แท่งยืนยันกลับตัว (กลืนกิน / ทิ้งไส้ยาว) -> เข้า Market       |
//|     SL หลังแนว/ปลายไส้ + เผื่อ / TP 2 เท่าของ SL (ก่อนถึงแนวถัดไป)     |
//|  4) Lot = เสี่ยง 2% ของพอร์ตต่อไม้ / ไม่เลื่อน SL                     |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "2.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 91112;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 เปิด Buy ได้
input bool   Enable_Sell        = true;   // 🔴 เปิด Sell ได้

input group "=== 2. ขั้น 1: เทรนด์ใหญ่ ==="
input ENUM_TIMEFRAMES Big_TF    = PERIOD_H4;  // 🧭 TF เทรนด์ใหญ่ (H4 / D1)
input int    Big_Swing_Bars     = 3;      // 🧭 ยอด/ก้น ต้องสูง/ต่ำกว่าแท่งข้างๆ ฝั่งละกี่แท่ง
input int    Big_Lookback       = 150;    // 🧭 ดูย้อนหลังกี่แท่ง

input group "=== 3. ขั้น 2: โซนแนวรับ-แนวต้าน ==="
input ENUM_TIMEFRAMES Zone_TF   = PERIOD_H1;  // 🧱 TF ที่หาแนวรับ-แนวต้าน
input int    Zone_Swing_Bars    = 3;      // 🧱 ยอด/ก้น ฝั่งละกี่แท่ง
input int    Zone_Lookback      = 300;    // 🧱 ดูย้อนหลังกี่แท่ง
input double Zone_USD           = 2.0;    // 🧱 แท่งยืนยันต้องแตะใกล้แนวไม่เกินกี่ $
input double Zone_Pierce_USD    = 3.0;    // 🧱 ทะลุแนวได้ไม่เกินกี่ $ (แต่ต้องปิดกลับเหนือ/ใต้แนว)

input group "=== 4. ขั้น 3: แท่งยืนยัน + SL/TP ==="
input ENUM_TIMEFRAMES Entry_TF  = PERIOD_M15; // 🕯️ TF แท่งยืนยัน (M15 / M30)
input bool   Use_Engulfing      = true;   // 🕯️ แท่งกลืนกิน
input bool   Use_PinBar         = true;   // 🕯️ แท่งทิ้งไส้ยาว
input double Pin_Wick_Ratio     = 2.0;    // 🕯️ ไส้ยาวกว่าเนื้อเทียนกี่เท่า
input double SL_Buffer_USD      = 1.0;    // 🛡️ SL เผื่อหลังแนว/ปลายไส้กี่ $
input double Min_SL_USD         = 2.0;    // 🛡️ SL แคบสุด (กันโดนสะบัด)
input double Max_SL_USD         = 15.0;   // 🛡️ SL กว้างเกินนี้ไม่เข้า
input double RR                 = 2.0;    // 🎯 TP = SL x ค่านี้
input double Min_RR             = 1.5;    // 🎯 แนวถัดไปบังจน RR ต่ำกว่านี้ -> ไม่เข้า
input double TP_Before_USD      = 0.5;    // 🎯 TP วางก่อนถึงแนวถัดไปกี่ $

input group "=== 5. ขั้น 4: Lot ตามความเสี่ยง ==="
input double Risk_Pct           = 2.0;    // 💰 ยอมเสียต่อไม้กี่ % ของ Balance
input double Max_Lot            = 5.0;    // 🛑 Lot สูงสุด

input group "=== 6. ตัวกัน ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เข้า (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อน
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เปิดไม้ใหม่
input bool   Close_Before_Break = false;  // 🌙 ใกล้ตลาดปิดพัก: ปิดไม้ที่ถืออยู่ด้วย
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 15;     // 🌙 ก่อนปิดกี่นาที
input bool   Use_Trade_Hours    = true;   // ⏰ เปิดไม้ใหม่เฉพาะช่วงเวลา (ไม้ค้างปล่อยวิ่งจนปิด)
input int    Trade_Start_Hour   = 8;      // ⏰ เริ่ม (เวลาไทย)
input int    Trade_End_Hour     = 18;     // ⏰ หยุดเปิดไม้ใหม่ (เวลาไทย)
input int    Thai_Offset_Hours  = 5;      // ⏰ เวลาไทย = เวลาเซิร์ฟเวอร์ + กี่ชั่วโมง

CTrade        trade;
CPositionInfo pos;
COrderInfo    ord;

datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0;
int      g_big = 0;
string   g_st1 = "", g_st2 = "", g_st3 = "", g_st4 = "";

//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    Print("EA_POSEIDON_SL_TP_0.1 เริ่มทำงาน: เทรนด์ ", EnumToString(Big_TF), " | โซน ", EnumToString(Zone_TF),
          " | แท่งยืนยัน ", EnumToString(Entry_TF), " | RR 1:", RR, " | เสี่ยง ", Risk_Pct, "%/ไม้");
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { Comment(""); }

//+------------------------------------------------------------------+
double NP(double p) { return NormalizeDouble(p, _Digits); }

double NormLot(double lot)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    lot = MathFloor(lot / step + 1e-9) * step;
    if(lot < mn) return 0;                                   // เสี่ยงตามเงินแล้วไม่ถึงล็อตต่ำสุด -> ไม่เข้า
    lot = MathMin(lot, MathMin(mx, Max_Lot));
    return NormalizeDouble(lot, 2);
}

// เงินต่อราคาขยับ 1.0 ต่อ 1 ล็อต (ใช้ OrderCalcProfit ตรงกับบัญชีจริง รวมบัญชี cent)
double MoneyPerPrice()
{
    double p = SymbolInfoDouble(_Symbol, SYMBOL_BID), prof = 0;
    if(p > 0 && OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, 1.0, p, p + 1.0, prof) && prof > 0) return prof;
    double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    return (tv > 0 && ts > 0) ? tv / ts : 0;
}

double RiskLot(double sl_dist)
{
    double mpp = MoneyPerPrice();
    if(mpp <= 0 || sl_dist <= 0) return 0;
    double risk = AccountInfoDouble(ACCOUNT_BALANCE) * Risk_Pct / 100.0;
    return NormLot(risk / (sl_dist * mpp));
}

int CountPos()
{
    int n = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic) n++;
    return n;
}

void DeleteAllPending()   // ล้างออเดอร์รอจากเวอร์ชันเก่า (ถ้ามี)
{
    for(int i = OrdersTotal() - 1; i >= 0; i--)
        if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == Magic)
            trade.OrderDelete(ord.Ticket());
}

void CloseAllMine()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            trade.PositionClose(pos.Ticket());
}

bool NearBreak()
{
    if(!Use_Break_Guard) return false;
    MqlDateTime t; TimeToStruct(TimeCurrent(), t);
    int sec = t.hour * 3600 + t.min * 60 + t.sec;
    int brk = Break_Hour_Server * 3600, pre = Break_Before_Min * 60;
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

bool InTradeHours()
{
    if(!Use_Trade_Hours) return true;
    MqlDateTime t; TimeToStruct(TimeCurrent() + Thai_Offset_Hours * 3600, t);
    if(Trade_Start_Hour <= Trade_End_Hour) return (t.hour >= Trade_Start_Hour && t.hour < Trade_End_Hour);
    return (t.hour >= Trade_Start_Hour || t.hour < Trade_End_Hour);
}

// ยอด (isHigh) / ก้น ที่แท่ง i บน tf
bool IsSwing(ENUM_TIMEFRAMES tf, int i, int n, bool isHigh)
{
    double v = isHigh ? iHigh(_Symbol, tf, i) : iLow(_Symbol, tf, i);
    if(v <= 0) return false;
    for(int k = 1; k <= n; k++)
    {
        if(isHigh)
        { if(iHigh(_Symbol, tf, i - k) >= v || iHigh(_Symbol, tf, i + k) > v) return false; }
        else
        { if(iLow(_Symbol, tf, i - k) <= v || iLow(_Symbol, tf, i + k) < v) return false; }
    }
    return true;
}

// 1) เทรนด์ใหญ่จากยอด/ก้น 2 ตัวล่าสุด: ยอดยก+ก้นยก = 1 / ยอดต่ำลง+ก้นต่ำลง = -1
int BigTrend()
{
    double hs[2], ls[2]; int nh = 0, nl = 0, n = Big_Swing_Bars;
    for(int i = n + 1; i < Big_Lookback && (nh < 2 || nl < 2); i++)
    {
        if(iHigh(_Symbol, Big_TF, i) <= 0) break;
        if(nh < 2 && IsSwing(Big_TF, i, n, true))  hs[nh++] = iHigh(_Symbol, Big_TF, i);
        if(nl < 2 && IsSwing(Big_TF, i, n, false)) ls[nl++] = iLow(_Symbol, Big_TF, i);
    }
    if(nh < 2 || nl < 2) return 0;
    if(hs[0] > hs[1] && ls[0] > ls[1]) return 1;
    if(hs[0] < hs[1] && ls[0] < ls[1]) return -1;
    return 0;
}

// 2) แนวที่แท่งยืนยันมาแตะ: Buy = แนวรับ / Sell = แนวต้าน (0 = ไม่อยู่ในโซน)
double TouchedZone(int dir, double lo, double hi, double cl)
{
    double best = 0; int n = Zone_Swing_Bars;
    for(int i = n + 1; i < Zone_Lookback; i++)
    {
        if(iHigh(_Symbol, Zone_TF, i) <= 0) break;
        if(dir == 1 && IsSwing(Zone_TF, i, n, false))
        {
            double s = iLow(_Symbol, Zone_TF, i);
            if(cl > s && lo <= s + Zone_USD && lo >= s - Zone_Pierce_USD && s > best) best = s;
        }
        if(dir == -1 && IsSwing(Zone_TF, i, n, true))
        {
            double r = iHigh(_Symbol, Zone_TF, i);
            if(cl < r && hi >= r - Zone_USD && hi <= r + Zone_Pierce_USD && (best == 0 || r < best)) best = r;
        }
    }
    return best;
}

// แนวถัดไปทางกำไร: Buy = แนวต้านใกล้สุดเหนือ price / Sell = แนวรับใกล้สุดใต้ price
double NextZone(int dir, double price)
{
    double best = 0; int n = Zone_Swing_Bars;
    for(int i = n + 1; i < Zone_Lookback; i++)
    {
        if(iHigh(_Symbol, Zone_TF, i) <= 0) break;
        if(dir == 1 && IsSwing(Zone_TF, i, n, true))
        { double r = iHigh(_Symbol, Zone_TF, i); if(r > price && (best == 0 || r < best)) best = r; }
        if(dir == -1 && IsSwing(Zone_TF, i, n, false))
        { double s = iLow(_Symbol, Zone_TF, i); if(s < price && s > best) best = s; }
    }
    return best;
}

// 3) แท่งยืนยันกลับตัว (แท่งที่ปิดล่าสุด)
string Confirm(int dir)
{
    double o1 = iOpen(_Symbol, Entry_TF, 1), c1 = iClose(_Symbol, Entry_TF, 1);
    double h1 = iHigh(_Symbol, Entry_TF, 1), l1 = iLow(_Symbol, Entry_TF, 1);
    double o2 = iOpen(_Symbol, Entry_TF, 2), c2 = iClose(_Symbol, Entry_TF, 2);
    double body = MathAbs(c1 - o1), rng = h1 - l1;
    if(rng <= 0) return "";
    if(dir == 1)
    {
        if(Use_Engulfing && c2 < o2 && c1 > o1 && c1 >= o2 && o1 <= c2) return "กลืนกินขาขึ้น";
        double wick = MathMin(o1, c1) - l1;
        if(Use_PinBar && wick >= body * Pin_Wick_Ratio && wick >= rng * 0.5 && c1 >= l1 + rng * 0.6) return "ทิ้งไส้ล่างยาว";
    }
    else
    {
        if(Use_Engulfing && c2 > o2 && c1 < o1 && c1 <= o2 && o1 >= c2) return "กลืนกินขาลง";
        double wick = h1 - MathMax(o1, c1);
        if(Use_PinBar && wick >= body * Pin_Wick_Ratio && wick >= rng * 0.5 && c1 <= h1 - rng * 0.6) return "ทิ้งไส้บนยาว";
    }
    return "";
}

// เช็กครบ 4 ขั้น แล้วเปิดไม้ (เรียกครั้งเดียวต่อแท่ง Entry_TF ใหม่)
void TrySetup(int dir)
{
    double c1 = iClose(_Symbol, Entry_TF, 1);
    double h1 = iHigh(_Symbol, Entry_TF, 1), l1 = iLow(_Symbol, Entry_TF, 1);
    string side = (dir == 1) ? "Buy" : "Sell";

    // ขั้น 2: อยู่ในโซน
    double zone = TouchedZone(dir, l1, h1, c1);
    if(zone <= 0) { g_st2 = "⏳ " + side + ": ราคายังไม่ถึงโซน" + (dir == 1 ? "แนวรับ" : "แนวต้าน"); return; }
    g_st2 = StringFormat("✅ %s: แตะโซน%s %.2f", side, (dir == 1 ? "แนวรับ" : "แนวต้าน"), zone);

    // ขั้น 3: แท่งยืนยัน
    string sig = Confirm(dir);
    if(sig == "") { g_st3 = "⏳ รอแท่งยืนยันกลับตัว"; return; }
    g_st3 = "✅ " + sig;

    // SL หลังแนว/ปลายไส้ + เผื่อ
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double entry = (dir == 1) ? ask : bid;
    double sl = (dir == 1) ? MathMin(zone, l1) - SL_Buffer_USD : MathMax(zone, h1) + SL_Buffer_USD;
    double dist = (entry - sl) * dir;
    if(dist < Min_SL_USD) { dist = Min_SL_USD; sl = entry - dir * dist; }
    if(dist > Max_SL_USD) { g_st4 = StringFormat("❌ SL กว้าง $%.2f เกิน $%.2f ไม่เข้า", dist, Max_SL_USD); return; }

    // TP 2 เท่า แต่วางก่อนถึงแนวถัดไป
    double tp = entry + dir * dist * RR;
    double nz = NextZone(dir, entry);
    if(nz > 0)
    {
        double lim = nz - dir * TP_Before_USD;
        if((tp - lim) * dir > 0) tp = lim;
    }
    double rr = (tp - entry) * dir / dist;
    if(rr < Min_RR) { g_st4 = StringFormat("❌ แนวถัดไป %.2f บัง RR เหลือ 1:%.2f ไม่เข้า", nz, rr); return; }

    // ขั้น 4: Lot ตามความเสี่ยง
    double lot = RiskLot(dist);
    if(lot <= 0) { g_st4 = "❌ เงินเสี่ยง " + DoubleToString(Risk_Pct, 1) + "% ไม่พอล็อตต่ำสุด"; return; }

    bool ok = (dir == 1) ? trade.Buy(lot, _Symbol, 0, NP(sl), NP(tp), "SLTP " + sig)
                         : trade.Sell(lot, _Symbol, 0, NP(sl), NP(tp), "SLTP " + sig);
    g_st4 = StringFormat("%s %s %.2f | SL $%.2f | TP $%.2f (1:%.1f)", (ok ? "🚀 เปิด" : "⚠️ เปิดไม่ผ่าน"), side, lot, dist, (tp - entry) * dir, rr);
    Print(g_st4, " | โซน ", DoubleToString(zone, _Digits), " | ", sig, (ok ? "" : " | " + trade.ResultRetcodeDescription()));
}

//+------------------------------------------------------------------+
void OnTick()
{
    datetime now = TimeCurrent();
    bool open_block = false;
    if(Use_Open_Wait)
    {
        if(g_last_tick > 0 && now - g_last_tick >= Open_Gap_Min * 60)
        {
            g_wait_until = now + Open_Wait_Min * 60;
            Print("⏸️ ตลาดเพิ่งเปิด -> รอ ", Open_Wait_Min, " นาที");
        }
        g_last_tick = now;
        open_block = (now < g_wait_until);
    }

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (Max_Spread_USD <= 0 || ask - bid <= Max_Spread_USD);
    bool near = NearBreak();
    DeleteAllPending();

    if(near && Close_Before_Break) CloseAllMine();
    int np = CountPos();
    string head;

    if(np > 0)               head = "📌 ถือไม้อยู่ - ตั้ง SL/TP แล้วปล่อยวิ่ง ไม่เลื่อน SL";
    else if(!InTradeHours()) head = StringFormat("⏰ นอกเวลาเทรด (%02d:00-%02d:00 ไทย)", Trade_Start_Hour, Trade_End_Hour);
    else if(near)            head = "🌙 ใกล้ตลาดปิดพัก ไม่เปิดไม้ใหม่";
    else if(open_block)      head = "⏸️ ตลาดเพิ่งเปิด รอ";
    else if(!spread_ok)      head = "💱 Spread กว้าง รอ";
    else
    {
        head = "🔎 หาจังหวะ";
        datetime bar = iTime(_Symbol, Entry_TF, 0);
        if(bar != g_last_bar)
        {
            g_last_bar = bar;
            g_st2 = ""; g_st3 = ""; g_st4 = "";
            // ขั้น 1: เทรนด์ใหญ่
            g_big = BigTrend();
            if(g_big == 1 && Enable_Buy)        TrySetup(1);
            else if(g_big == -1 && Enable_Sell) TrySetup(-1);
        }
    }
    if(g_big == 1)       g_st1 = "✅ " + EnumToString(Big_TF) + " ขาขึ้น -> หา Buy";
    else if(g_big == -1) g_st1 = "✅ " + EnumToString(Big_TF) + " ขาลง -> หา Sell";
    else                 g_st1 = "⏳ " + EnumToString(Big_TF) + " ไม่ชัด -> ไม่เทรด";

    Comment("EA_POSEIDON_SL_TP_0.1  ", head,
            "\n1) ", g_st1,
            "\n2) ", g_st2,
            "\n3) ", g_st3,
            "\n4) ", g_st4,
            "\nเสี่ยง ", DoubleToString(Risk_Pct, 1), "%/ไม้ | RR 1:", DoubleToString(RR, 1),
            " | Spread ", DoubleToString(ask - bid, 2), " | Balance ", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2));
}
//+------------------------------------------------------------------+
