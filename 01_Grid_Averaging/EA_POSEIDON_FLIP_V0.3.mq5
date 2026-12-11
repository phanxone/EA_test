//+------------------------------------------------------------------+
//| EA_POSEIDON_FLIP_V0.3                                                 |
//| ไม้แรก 0.01: H4 + M30 + M15 แท่งปิดล่าสุดสีเดียวกัน TP $10            |
//| ตัวอย่าง (ไม้แรก Sell 4300):                                          |
//|  ก. กำไร: ลงถึง 4292 (กำไร $8) แล้วเด้งกลับ 4294 (เหลือ $6)            |
//|     -> เปิด Buy 0.01 เริ่มถัวฝั่ง Buy                                   |
//|  ข. ขาดทุน: ขึ้นทุก $10 -> Sell 0.01 (4310, 4320, ...)                  |
//|     ราคาย่อลง $2 จาก Sell ล่าสุด -> เริ่มถัว Buy                         |
//|  ถัว Buy: ลงทุก $2 ช่วงละ $10 แล้วหยุด $10 (4308..4302 / 4288..4282) |
//|  มีถัว Buy แล้ว ราคาขึ้นเลย Sell สูงสุด + $10 (4320) -> Sell 0.01        |
//|     แล้วขึ้นทุก $2 -> Sell 0.02, 0.03, ... (4322, 4324, ...)            |
//|  กำไรรวมทั้งชุด (ถือ + ปิดไปแล้วในรอบ) >= 100 USC -> ปิดทุกไม้           |
//| คอมเมนต์: M0 ไม้แรก / A ไม้ทุก $10 / C ถัวฝั่งตรงข้าม / G ถัวฝั่งไม้แรก |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 98104;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 ไม้แรก Buy ได้
input bool   Enable_Sell        = true;   // 🔴 ไม้แรก Sell ได้
input ENUM_TIMEFRAMES Trend_TF1 = PERIOD_H4;  // 🧭 เทรนด์ใหญ่: สีแท่งที่ปิดล่าสุด
input ENUM_TIMEFRAMES Trend_TF2 = PERIOD_M30; // 🧭 เทรนด์รอง: สีแท่งที่ปิดล่าสุด (ต้องสีเดียวกับ TF1)
input ENUM_TIMEFRAMES Entry_TF  = PERIOD_M15; // 🕯️ เข้าไม้: แท่งที่ปิดล่าสุดต้องสีเดียวกัน แล้วเข้าตอนเปิดแท่งใหม่

input group "=== 2. ไม้แรก ==="
input double Start_Lot          = 0.01;   // 📦 Lot ไม้แรก
input double First_TP_USD       = 10.0;   // 🎯 ไม้แรก TP กี่ $
input double Peak_USD           = 8.0;    // 📈 ไม้แรกเคยกำไรถึงกี่ $ ...
input double Retrace_USD        = 6.0;    // 📉 ... แล้วย่อเหลือกี่ $ -> เริ่มถัวฝั่งตรงข้าม

input group "=== 3. ไม้ทุก $10 (ฝั่งไม้แรก ตอนยังไม่ถัว) ==="
input double Ladder_Step_USD    = 10.0;   // 📏 ราคาสวนไม้แรกทุกกี่ $ -> เปิดเพิ่ม
input double Ladder_Lot         = 0.01;   // 📦 Lot ไม้ทุก $10

input group "=== 4. ถัว ==="
input double Grid_Step_USD      = 2.0;    // 📐 ถัวทุกกี่ $
input double Grid_Lot_Add       = 0.01;   // ➕ ล็อตถัวไม้แรก (และใช้แบบบวกเมื่อตัวคูณ = 0)
input double Lot_Multiplier     = 1.1;    // ✖️ ถัวไม้ที่ n = ล็อตแรก x ค่านี้^(n-1) (0 = แบบบวก 0.01, 0.02 ...)
input double Counter_Start_USD  = 2.0;    // ↩️ ราคาย่อจากไม้ทุก $10 ล่าสุดกี่ $ -> เริ่มถัวฝั่งตรงข้าม
input double Regrid_Gap_USD     = 10.0;   // ↪️ มีถัวฝั่งตรงข้ามแล้ว ราคาสวนเลยไม้ฝั่งไม้แรกสูงสุดกี่ $ -> เริ่มถัวฝั่งไม้แรก
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด
input double Band_Width_USD     = 10.0;   // 📦 ถัวฝั่งตรงข้าม: ถัวช่วงละกี่ $ แล้วหยุด
input double Band_Gap_USD       = 10.0;   // ⏸️ หยุดรอกี่ $ แล้วค่อยเริ่มถัวช่วงใหม่

input group "=== 5. ปิดกำไร ==="
input double Basket_Target      = 10.0;   // 💰 เป้าขั้นต่ำ: กำไรรวมทั้งชุดถึงเท่านี้ (USC) -> ปิดหมด
input double DD_Target_Pct      = 10.0;   // 📉 เคยติดลบ X -> เป้า = X x % นี้ (ติดลบ 100 -> 10 / 500 -> 50)
input double Big_DD             = 1000.0; // 🧱 เคยติดลบถึงเท่านี้ขึ้นไป -> ใช้แบบล็อกกำไร
input double Trail_Base         = 100.0;  // 🔒 ล็อกขั้นแรก: เคยแตะ (ค่านี้ + ขั้น) -> ปิดที่ค่านี้ (150 -> 100)
input double Trail_Step         = 50.0;   // 🔒 ขั้นละ (200 -> 150 / 250 -> 200)
input double Max_Target         = 300.0;  // 🔝 ถึงเท่านี้ปิดเลย (USC)

input group "=== 6. Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 Tester เงินฝาก USD: นับ $1 = 100 USC

input group "=== 7. สีบนกราฟ ==="
input bool   Show_Marks         = true;          // 🎨 วาดป้ายแยกสีตามประเภทไม้
input color  Clr_First          = clrWhite;      // ⚪ ไม้แรก (M0)
input color  Clr_Ladder         = clrOrange;     // 🟠 ไม้ทุก $10 (A)
input color  Clr_Counter        = clrDodgerBlue; // 🔵 ถัวฝั่งตรงข้าม (C)
input color  Clr_Regrid         = clrMagenta;    // 🟣 ถัวฝั่งไม้แรก (G)
input color  Clr_Trend          = clrLime;       // 🟢 ไม้ตามเทรนด์ (T)

input group "=== 8. ตัวกัน (กันเฉพาะการเริ่มรอบใหม่) ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนเริ่มรอบใหม่
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เริ่มรอบใหม่
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 ก่อนปิดกี่นาที
input group "=== 9. แท่งยาวผิดปกติ -> หยุดถัว ==="
input bool   Use_Spike_Pause    = true;   // 🚨 เจอแท่งยาวผิดปกติ หยุดถัว รอแท่งปกติค่อยถัวต่อ
input ENUM_TIMEFRAMES Spike_TF  = PERIOD_M15; // 🚨 ดูแท่ง TF นี้
input double Spike_Mult         = 2.5;    // 🚨 แท่งยาวกว่าค่าเฉลี่ยกี่เท่า = ผิดปกติ
input int    Spike_Bars         = 20;     // 🚨 เฉลี่ยจากกี่แท่งก่อนหน้า
input group "=== 10. กรองเทรนด์: ไม่ถัวสวนตอนราคาวิ่งแรง ==="
input bool   Use_Momentum       = true;   // 🏃 ชั้น 1: ราคาวิ่งแรง -> หยุดถัวฝั่งที่สวน
input int    Mom_Bars           = 4;      // 🏃 วัดจากกี่แท่ง M15 ล่าสุด (4 = 1 ชม.)
input double Mom_Move_USD       = 15.0;   // 🏃 วิ่งทางเดียวเกินกี่ $ = แรง
input double Mom_Resume_USD     = 3.0;    // 🏃 ถัวต่อเมื่อย่อจากจุดสุดกี่ $ (หรือมีแท่ง M15 ปิดสีกลับทาง)
input bool   Use_H1_Trend       = true;   // 📈 ชั้น 2: ไม่ถัวสวนเทรนด์ H1
input int    H1_EMA_Period      = 50;     // 📈 EMA กี่แท่ง (H1)
input int    H1_Slope_Bars      = 3;      // 📈 เทียบความชัน EMA กับกี่แท่งก่อน
input group "=== 11. โหมดเทรนด์: เปิดตามเทรนด์ตอนแท่งย่อ + ปิดกำไรเร็ว ==="
input bool   Use_Trend_Mode     = true;   // 🟢 ราคาวิ่งแรง/สวนเทรนด์ H1 -> เข้าโหมดเทรนด์
input double Trend_Lot_Pct      = 30.0;   // 🟢 ล็อตไม้ตามเทรนด์ = % ของล็อตฝั่งที่สวนเทรนด์ (ต่ำสุดเท่าไม้แรก)
input double Trend_Target       = 10.0;   // 🟢 โหมดเทรนด์: กำไรรวมถึงเท่านี้ (USC) -> ปิดหมด
input bool   Use_Trade_Hours    = true;   // ⏰ เริ่มรอบใหม่เฉพาะช่วงเวลา (ไม้ค้างเทรดต่อจนปิด)
input int    Trade_Start_Hour   = 8;      // ⏰ เริ่ม (เวลาไทย)
input int    Trade_End_Hour     = 18;     // ⏰ หยุดเริ่มรอบใหม่ (เวลาไทย)
input int    Thai_Offset_Hours  = 5;      // ⏰ เวลาไทย = เวลาเซิร์ฟเวอร์ + กี่ชั่วโมง

CTrade        trade;
CPositionInfo pos;

double   g_k = 1.0;
datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0, g_last_close = 0;
double   g_bpeak = 0;          // กำไรรวมสูงสุดของชุด
bool     g_tmode = false;      // รอบนี้เคยเข้าโหมดเทรนด์ -> ปิดกำไรเร็ว
datetime g_tbar = 0;           // แท่งล่าสุดที่เช็คสัญญาณแท่งย่อ
double   g_worst = 0;          // ชุดนี้เคยติดลบมากสุด (USC, ค่าลบ)
double   g_peak = 0;          // ไม้แรกเคยกำไรสูงสุดกี่ $
int      g_seq = 0;

struct Book
{
    int      cnt, dir;              // dir = ทิศไม้แรก
    double   first;                 // ราคาไม้แรก
    int      nA, nC, nG, nT;        // จำนวนไม้แต่ละกลุ่ม
    double   lotB, lotS;            // ล็อตรวมฝั่ง Buy / Sell
    double   lastT;                 // ราคาไม้ตามเทรนด์ล่าสุด
    double   lastA;                 // ไม้ทุก $10 ล่าสุด (ไกลสุด)
    double   extC;                  // ถัวฝั่งตรงข้าม ไม้ไกลสุด
    double   extG;                  // ถัวฝั่งไม้แรก ไม้ไกลสุด
    double   c1;                    // ราคา C1
    double   extD;                  // ไม้ฝั่งไม้แรก (M0 + A) ไกลสุดทางสวน
    double   floating;
    datetime start;
    ulong    first_id, m0_ticket;
};

//+------------------------------------------------------------------+
double NormLot(double lot)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    lot = MathRound(lot / step) * step;
    lot = MathMax(lot, mn);
    lot = MathMin(lot, MathMin(mx, Max_Lot));
    return NormalizeDouble(lot, 2);
}
int BarDir(ENUM_TIMEFRAMES tf)
{
    double o = iOpen(_Symbol, tf, 1), c = iClose(_Symbol, tf, 1);
    return (c > o) ? 1 : (c < o) ? -1 : 0;
}
string DirTxt(int d) { return d == 1 ? "เขียว" : d == -1 ? "แดง" : "-"; }
double GridLot(int n)
{
    if(Lot_Multiplier > 0) return NormLot(Grid_Lot_Add * MathPow(Lot_Multiplier, n - 1));
    return NormLot(Grid_Lot_Add * n);
}
// เป้าปิดกำไร: ติดลบไม่ถึง Big_DD -> 10% ของติดลบ (ขั้นต่ำ Basket_Target) / ถึง Big_DD -> Max_Target (ระหว่างทางใช้ล็อก)
double CycleTarget()
{
    if(-g_worst >= Big_DD) return Max_Target;
    return MathMin(Max_Target, MathMax(Basket_Target, -g_worst * DD_Target_Pct / 100.0));
}
// ล็อกกำไร (เฉพาะเคยติดลบถึง Big_DD): แตะ 150 -> ปิด 100 / 200 -> 150 / 250 -> 200
double CycleLock()
{
    if(-g_worst < Big_DD || Trail_Step <= 0 || g_bpeak < Trail_Base + Trail_Step) return 0;
    int n = (int)MathFloor((g_bpeak - Trail_Base) / Trail_Step);
    return Trail_Base + (n - 1) * Trail_Step;
}
double NP(double p) { return NormalizeDouble(p, _Digits); }

int CmtNum(string c, string tag)
{
    int p = StringFind(c, "FLIP " + tag);
    if(p < 0) return -1;
    return (int)StringToInteger(StringSubstr(c, p + 6));
}

// จำนวนไม้ถัวต่อช่วง (ระยะ step, 2*step ... < ความกว้างช่วง)
int LevelsC()
{
    int n = 0;
    for(int i = 1; i < 1000; i++) { if(i * Grid_Step_USD >= Band_Width_USD - 1e-9) break; n++; }
    return MathMax(n, 1);
}

// ไกลกว่า: ทาง "สวน" ของทิศ dir (ไม้ Sell: สูงกว่า / ไม้ Buy: ต่ำกว่า)
bool Further(double a, double b, int dir) { return (b == 0) || (dir == -1 ? a > b : a < b); }

Book GetBook()
{
    Book b; ZeroMemory(b);
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        b.cnt++;
        b.floating += (pos.Profit() + pos.Swap() + pos.Commission()) * g_k;
        if(b.start == 0 || pos.Time() < b.start) b.start = pos.Time();
        ulong pid = (ulong)pos.Identifier();
        if(b.first_id == 0 || pid < b.first_id) b.first_id = pid;
        string cm = pos.Comment();
        int d = (pos.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
        double p = pos.PriceOpen();
        if(CmtNum(cm, "M") == 0) { b.dir = d; b.first = p; b.m0_ticket = pos.Ticket(); }
        int a = CmtNum(cm, "A"), cc = CmtNum(cm, "C"), g = CmtNum(cm, "G");
        if(a >= 1)  { b.nA = MathMax(b.nA, a);  if(Further(p, b.lastA, d)) b.lastA = p; }
        if(cc == 1) b.c1 = p;
        if(cc >= 1) { b.nC = MathMax(b.nC, cc); if(Further(p, b.extC, d)) b.extC = p; }
        if(g >= 1)  { b.nG = MathMax(b.nG, g);  if(Further(p, b.extG, d)) b.extG = p; }
        int tt = CmtNum(cm, "T");
        if(tt > b.nT) { b.nT = tt; b.lastT = p; }
        if(d == 1) b.lotB += pos.Volume(); else b.lotS += pos.Volume();
    }
    // ไม้ฝั่งไม้แรก (M0 + A) ไกลสุดทางสวน
    b.extD = b.first;
    if(b.lastA != 0 && Further(b.lastA, b.extD, b.dir)) b.extD = b.lastA;
    return b;
}

double RealizedSince(datetime from, ulong first_id)
{
    if(from <= 0 || first_id == 0) return 0;
    if(!HistorySelect(from, TimeCurrent() + 60)) return 0;
    double s = 0;
    for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
    {
        ulong d = HistoryDealGetTicket(i);
        if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
        if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != Magic) continue;
        if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
        if((datetime)HistoryDealGetInteger(d, DEAL_TIME) < from) continue;
        if((ulong)HistoryDealGetInteger(d, DEAL_POSITION_ID) < first_id) continue;
        s += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_COMMISSION);
    }
    return s * g_k;
}

void CloseAll(string why)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            trade.PositionClose(pos.Ticket());
    g_last_close = TimeCurrent();
    g_peak = 0;
    g_worst = 0;
    g_tmode = false;
    g_bpeak = 0;
    Print(why);
}

void Mark(double price, int dir, color clr, string label)
{
    if(!Show_Marks || price <= 0) return;
    datetime t = TimeCurrent();
    string nm = "FLIP_" + IntegerToString((long)t) + "_" + IntegerToString(g_seq++);
    if(ObjectCreate(0, nm, OBJ_ARROW, 0, t, price))
    {
        ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, dir == 1 ? 233 : 234);
        ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
        ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
        ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
    }
    if(ObjectCreate(0, nm + "_t", OBJ_TEXT, 0, t, price))
    {
        ObjectSetString(0, nm + "_t", OBJPROP_TEXT, "  " + label);
        ObjectSetInteger(0, nm + "_t", OBJPROP_COLOR, clr);
        ObjectSetInteger(0, nm + "_t", OBJPROP_FONTSIZE, 8);
        ObjectSetInteger(0, nm + "_t", OBJPROP_ANCHOR, ANCHOR_LEFT);
        ObjectSetInteger(0, nm + "_t", OBJPROP_SELECTABLE, false);
    }
}

bool Open(int dir, double lot, double tp, string tag, color clr)
{
    bool ok = (dir == 1) ? trade.Buy(lot, _Symbol, 0, 0, tp > 0 ? NP(tp) : 0, "FLIP " + tag)
                         : trade.Sell(lot, _Symbol, 0, 0, tp > 0 ? NP(tp) : 0, "FLIP " + tag);
    if(ok)
    {
        Mark(trade.ResultPrice(), dir, clr, tag + " " + DoubleToString(lot, 2));
        Print("➕ ", tag, (dir == 1 ? " Buy " : " Sell "), DoubleToString(lot, 2), " @", DoubleToString(trade.ResultPrice(), _Digits));
    }
    return ok;
}

void ClearFirstTP(ulong tk)
{
    if(tk > 0 && PositionSelectByTicket(tk) && PositionGetDouble(POSITION_TP) > 0)
        trade.PositionModify(tk, PositionGetDouble(POSITION_SL), 0);
}

// แท่งยาวผิดปกติ: แท่งที่กำลังวิ่ง หรือแท่งที่ปิดล่าสุด ยาวกว่าค่าเฉลี่ย x Spike_Mult
double g_spike_avg = 0, g_spike_len = 0;
bool SpikeNow()
{
    if(!Use_Spike_Pause || Spike_Bars < 1) return false;
    double sum = 0; int n = 0;
    for(int i = 2; i < 2 + Spike_Bars; i++)
    {
        double h = iHigh(_Symbol, Spike_TF, i), l = iLow(_Symbol, Spike_TF, i);
        if(h <= 0 || l <= 0) break;
        sum += h - l; n++;
    }
    if(n == 0) return false;
    g_spike_avg = sum / n;
    double r0 = iHigh(_Symbol, Spike_TF, 0) - iLow(_Symbol, Spike_TF, 0);
    double r1 = iHigh(_Symbol, Spike_TF, 1) - iLow(_Symbol, Spike_TF, 1);
    g_spike_len = MathMax(r0, r1);
    return g_spike_len > g_spike_avg * Spike_Mult;
}

// ===== กรองเทรนด์ =====
int      g_ema = INVALID_HANDLE;
int      g_mom_dir = 0;          // 1 = กำลังพุ่งขึ้น (ห้ามถัว Sell) / -1 = กำลังดิ่ง (ห้ามถัว Buy)
double   g_mom_ext = 0;          // จุดสุดตอนวิ่ง
datetime g_mom_bar = 0;          // แท่ง M15 ตอนเริ่มหยุด
double   g_mom_last = 0;         // จุดสุดของการวิ่งครั้งก่อน (กันสั่งหยุดซ้ำทันทีหลังถัวต่อ)
int      g_trend = 0;            // เทรนด์ H1: 1 ขึ้น / -1 ลง / 0 ไม่ชัด

void UpdateMomentum(double bid)
{
    if(!Use_Momentum) { g_mom_dir = 0; return; }
    if(g_mom_dir != 0)
    {
        if(g_mom_dir == 1 ? bid > g_mom_ext : bid < g_mom_ext) g_mom_ext = bid;
        double o1 = iOpen(_Symbol, PERIOD_M15, 1), c1 = iClose(_Symbol, PERIOD_M15, 1);
        bool opp = (iTime(_Symbol, PERIOD_M15, 1) >= g_mom_bar) && (g_mom_dir == 1 ? c1 < o1 : c1 > o1);
        bool back = (g_mom_ext - bid) * g_mom_dir >= Mom_Resume_USD;
        if(opp || back) { g_mom_last = g_mom_ext; g_mom_dir = 0; }
        return;
    }
    double o = iOpen(_Symbol, PERIOD_M15, MathMax(Mom_Bars - 1, 0));
    if(o <= 0) return;
    double mv = bid - o;
    int dir = (mv >= Mom_Move_USD) ? 1 : (mv <= -Mom_Move_USD) ? -1 : 0;
    if(dir == 0) return;
    // หลังเพิ่งถัวต่อ ต้องทำจุดสุดใหม่ก่อนถึงจะหยุดอีก
    if(g_mom_last > 0 && (bid - g_mom_last) * dir <= 0) return;
    g_mom_dir = dir; g_mom_ext = bid; g_mom_bar = iTime(_Symbol, PERIOD_M15, 0); g_mom_last = 0;
}

void UpdateTrend()
{
    g_trend = 0;
    if(!Use_H1_Trend || g_ema == INVALID_HANDLE) return;
    double e[];
    if(CopyBuffer(g_ema, 0, 1, H1_Slope_Bars + 1, e) < H1_Slope_Bars + 1) return;
    // e[0] = เก่าสุด, e[last] = แท่ง H1 ที่ปิดล่าสุด
    double now = e[H1_Slope_Bars], old = e[0];
    double c = iClose(_Symbol, PERIOD_H1, 1);
    if(c > now && now > old) g_trend = 1;
    else if(c < now && now < old) g_trend = -1;
}

// เปิดไม้ถัวทิศ dir ได้ไหม (ไม่ถัวสวนโมเมนตัม / สวนเทรนด์ H1)
bool AllowGrid(int dir)
{
    if(g_mom_dir != 0 && dir == -g_mom_dir) return false;
    if(g_trend != 0 && dir == -g_trend) return false;
    return true;
}
string FilterTxt()
{
    string t = "";
    if(g_mom_dir == 1)  t += "🏃 ราคาพุ่งขึ้น: หยุดถัว Sell ";
    if(g_mom_dir == -1) t += "🏃 ราคาดิ่งลง: หยุดถัว Buy ";
    if(g_trend == 1)    t += "📈 H1 ขาขึ้น: ไม่ถัว Sell";
    if(g_trend == -1)   t += "📉 H1 ขาลง: ไม่ถัว Buy";
    return t;
}

bool InTradeHours()
{
    if(!Use_Trade_Hours) return true;
    MqlDateTime t; TimeToStruct(TimeCurrent() + Thai_Offset_Hours * 3600, t);
    if(Trade_Start_Hour <= Trade_End_Hour) return (t.hour >= Trade_Start_Hour && t.hour < Trade_End_Hour);
    return (t.hour >= Trade_Start_Hour || t.hour < Trade_End_Hour);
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

//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    string cur = AccountInfoString(ACCOUNT_CURRENCY);
    g_k = 1.0;
    if(Tester_As_USC && MQLInfoInteger(MQL_TESTER) && cur != "USC" && StringFind(cur, "US") == 0)
    {
        g_k = 100.0;
        Print("🧪 Tester เงินฝาก ", cur, " -> นับเป็น USC (x100) | ทุน ", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE) * 100, 0), " USC");
    }
    if(Use_H1_Trend) g_ema = iMA(_Symbol, PERIOD_H1, H1_EMA_Period, 0, MODE_EMA, PRICE_CLOSE);
    Print("EA_POSEIDON_FLIP_V0.3 เริ่มทำงาน: ไม้แรก TP $", First_TP_USD, " | ถัวทุก $", Grid_Step_USD, " | เป้า ", Basket_Target, " USC");
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { Comment(""); }

void OnTick()
{
    datetime now = TimeCurrent();
    if(Use_Open_Wait)
    {
        if(g_last_tick > 0 && now - g_last_tick > Open_Gap_Min * 60)
        {
            g_wait_until = now + Open_Wait_Min * 60;
            Print("⏸️ ตลาดเพิ่งเปิด -> ไม่เริ่มรอบใหม่ ", Open_Wait_Min, " นาที");
        }
        g_last_tick = now;
    }

    bool algo = TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && MQLInfoInteger(MQL_TRADE_ALLOWED);
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (Max_Spread_USD <= 0 || ask - bid <= Max_Spread_USD);
    Book b = GetBook();
    string st = "";
    double real = 0, tot = 0;

    if(!algo) st = "⛔ Algo Trading ปิด";
    else if(b.cnt == 0)
    {
        g_peak = 0;
        g_worst = 0;
        g_tmode = false;
        g_bpeak = 0;
        datetime bar = iTime(_Symbol, Entry_TF, 0);
        if(now <= g_last_close) st = "รอ 1 วินาทีหลังปิดรอบ";
        else if(now < g_wait_until || NearBreak()) st = "⏸️ ช่วงพัก ไม่เริ่มรอบใหม่";
        else if(!InTradeHours()) st = StringFormat("⏰ นอกเวลาเทรด (%02d:00-%02d:00 เวลาไทย) ไม่เริ่มรอบใหม่", Trade_Start_Hour, Trade_End_Hour);
        else if(!spread_ok) st = "💱 Spread กว้าง";
        else if(bar == g_last_bar) st = "รอแท่งใหม่";
        else
        {
            int d1 = BarDir(Trend_TF1), d2 = BarDir(Trend_TF2), de = BarDir(Entry_TF);
            int d = (d1 != 0 && d1 == d2 && d2 == de) ? d1 : 0;
            if(d == 1 && !Enable_Buy)  d = 0;
            if(d == -1 && !Enable_Sell) d = 0;
            g_last_bar = bar;
            if(d != 0)
            {
                double tp = (d == 1) ? ask + First_TP_USD : bid - First_TP_USD;
                Open(d, NormLot(Start_Lot), First_TP_USD > 0 ? tp : 0, "M0", Clr_First);
            }
            st = (d != 0) ? "เปิดไม้แรก" : StringFormat("สีแท่งไม่ตรงกัน H4 %s / M30 %s / M15 %s -> รอแท่ง M15 ถัดไป", DirTxt(d1), DirTxt(d2), DirTxt(de));
        }
    }
    else if(b.dir == 0)
    {
        CloseAll("⚠️ ไม่มีไม้แรกเหลือ -> ปิดทั้งหมด");
        return;
    }
    else
    {
        real = RealizedSince(b.start, b.first_id);
        tot = b.floating + real;
        int d = b.dir, od = -d;
        // ราคาเปิดฝั่งไม้แรก / ฝั่งตรงข้าม
        double pxD = (d == 1) ? ask : bid;
        double pxO = (od == 1) ? ask : bid;

        // 💰 กำไรรวมทั้งชุดถึงเป้า -> ปิดหมด
        if(tot < g_worst) g_worst = tot;
        if(tot > g_bpeak) g_bpeak = tot;
        double target = CycleTarget();
        double lock = CycleLock();
        if(g_tmode) { target = Trend_Target; lock = 0; }
        if(b.cnt >= 2 && lock > 0 && tot <= lock)
        {
            CloseAll(StringFormat("🔒 เคยติดลบ %.2f | กำไรเคยแตะ %.2f ย่อเหลือ %.2f (ล็อก %.0f) -> ปิดทุกไม้ (%d ไม้)", g_worst, g_bpeak, tot, lock, b.cnt));
            return;
        }
        if(b.cnt >= 2 && tot >= target)
        {
            CloseAll(StringFormat("💰 กำไรรวม %.2f USC (ถือ %.2f + ปิดแล้ว %.2f) -> ปิดทุกไม้ (%d ไม้)", tot, b.floating, real, b.cnt));
            return;
        }

        UpdateMomentum(bid);
        UpdateTrend();
        st = FilterTxt();
        int T = (g_mom_dir != 0) ? g_mom_dir : g_trend;               // ทิศเทรนด์ตอนนี้
        if(Use_Trend_Mode && T != 0 && !g_tmode) { g_tmode = true; Print("🟢 เข้าโหมดเทรนด์ (", (T == 1 ? "ขึ้น" : "ลง"), ") -> ปิดกำไรเร็วที่ ", Trend_Target, " USC"); }
        if(g_tmode) st += (st != "" ? " | " : "") + "🟢 โหมดเทรนด์: ปิดที่ +" + DoubleToString(Trend_Target, 0);
        if(!spread_ok) st = "💱 Spread กว้าง รอ";
        else if(SpikeNow()) st = StringFormat("🚨 แท่งยาวผิดปกติ $%.2f (เฉลี่ย $%.2f) -> หยุดถัว รอแท่งปกติ", g_spike_len, g_spike_avg);
        else
        {
            // ไม้แรกกำไรกี่ $ (ทางราคา)
            double fav = (d == 1) ? (bid - b.first) : (b.first - ask);
            bool only_first = (b.nA == 0 && b.nC == 0 && b.nG == 0);
            if(only_first && fav > g_peak) g_peak = fav;

            // 🟢 โหมดเทรนด์: แท่ง M15 ปิดย่อสวนเทรนด์ (ปิดเลย Low/High แท่งก่อน) -> เปิดตามเทรนด์ 1 ไม้
            datetime bar0 = iTime(_Symbol, PERIOD_M15, 0);
            if(Use_Trend_Mode && T != 0 && bar0 != g_tbar)
            {
                g_tbar = bar0;
                double o1 = iOpen(_Symbol, PERIOD_M15, 1), c1 = iClose(_Symbol, PERIOD_M15, 1);
                double o2 = iOpen(_Symbol, PERIOD_M15, 2), c2 = iClose(_Symbol, PERIOD_M15, 2);
                // แท่งย่อ 1 แท่งหลังแท่งวิ่งตามเทรนด์ (แท่งก่อนหน้าต้องเป็นสีตามเทรนด์ - ถ้าแดงติดกันคือกำลังกลับตัว ไม่เปิด)
                bool pull = (T == 1) ? (c2 > o2 && c1 < o1 && c1 < iLow(_Symbol, PERIOD_M15, 2))
                                     : (c2 < o2 && c1 > o1 && c1 > iHigh(_Symbol, PERIOD_M15, 2));
                // ไม้ T ล่าสุดต้องกำไรอยู่ (ราคายังไปตามเทรนด์) ถึงเปิดไม้ใหม่ได้ - ติดลบอยู่ให้รอเก็บกำไร ไม่เปิดเพิ่ม
                if(pull && b.nT > 0 && ((T == 1) ? bid <= b.lastT : ask >= b.lastT)) pull = false;
                if(pull)
                {
                    double opp = (T == 1) ? b.lotS : b.lotB;
                    double lot = NormLot(MathMax(Start_Lot, opp * Trend_Lot_Pct / 100.0));
                    Open(T, lot, 0, "T" + IntegerToString(b.nT + 1), Clr_Trend);
                    return;
                }
            }

            if(b.nC == 0)
            {
                // ↩️ เริ่มถัวฝั่งตรงข้าม
                bool startC = false;
                if(only_first && g_peak >= Peak_USD && fav <= Retrace_USD)
                    startC = true;                                                       // ก. ไม้แรกกำไร $8 แล้วย่อเหลือ $6
                if(b.nA > 0 && (pxO - b.lastA) * d >= Counter_Start_USD)
                    startC = true;                                                       // ข. ย่อจากไม้ทุก $10 ล่าสุด $2
                if(startC && AllowGrid(od))
                {
                    if(Open(od, GridLot(1), 0, "C1", Clr_Counter))
                        ClearFirstTP(b.m0_ticket);
                    return;
                }
                // 📏 ยังไม่ถัว: ราคาสวนฝั่งไม้แรกทุก $10 -> เปิด 0.01
                if((pxD - b.extD) * od >= Ladder_Step_USD && AllowGrid(d))
                {
                    if(Open(d, NormLot(Ladder_Lot), 0, "A" + IntegerToString(b.nA + 1), Clr_Ladder))
                        ClearFirstTP(b.m0_ticket);
                    return;
                }
            }
            else
            {
                // 📐 ถัวฝั่งตรงข้ามเป็นช่วง: ถัวทุก $2 ช่วงละ $10 แล้วหยุดรอ $10 ค่อยเริ่มช่วงใหม่ (ล็อต +0.01 ต่อเนื่อง)
                double T1 = (b.nA > 0) ? b.lastA : b.c1 - d * Grid_Step_USD;   // หัวช่วง 1
                int mC = LevelsC(), j = b.nC + 1, k = (j - 1) / mC + 1, i = (j - 1) % mC + 1;
                double tgt = (k - 1) * (Band_Width_USD + Band_Gap_USD) + i * Grid_Step_USD;
                // หลังหยุดถัว: ห้ามเปิดรวดเดียวหลายไม้ ต้องห่างไม้ C ไกลสุดอย่างน้อย 1 ระยะถัว
                if((pxO - T1) * d >= tgt && (pxO - b.extC) * d >= Grid_Step_USD && AllowGrid(od))
                {
                    Open(od, GridLot(b.nC + 1), 0, "C" + IntegerToString(b.nC + 1), Clr_Counter);
                    return;
                }
                // ↪️ ถัวฝั่งไม้แรก: เริ่มเมื่อสวนเลยไม้ฝั่งไม้แรกไกลสุด $10 / ทุก $2 ช่วงละ $10 แล้วหยุดรอ $10
                int mG = LevelsC() + 1, jg = b.nG + 1, kg = (jg - 1) / mG + 1, ig = (jg - 1) % mG;
                if((pxD - b.extD) * od >= Regrid_Gap_USD + (kg - 1) * (Band_Width_USD + Band_Gap_USD) + ig * Grid_Step_USD
                   && (b.nG == 0 || (pxD - b.extG) * od >= Grid_Step_USD) && AllowGrid(d))
                {
                    Open(d, GridLot(b.nG + 1), 0, "G" + IntegerToString(b.nG + 1), Clr_Regrid);
                    return;
                }
            }
        }
        st = (st != "" ? st + "\n" : "") + StringFormat("ไม้แรก %s @%s | ทุก$10 %d | ถัวตรงข้าม %d | ถัวฝั่งเดิม %d | ไม้ %d | peak $%.1f",
                          (d == 1 ? "Buy" : "Sell"), DoubleToString(b.first, _Digits), b.nA, b.nC, b.nG, b.cnt, g_peak);
    }

    Comment("EA_POSEIDON_FLIP_V0.3\n", st,
            "\nกำไรรวม: ", DoubleToString(tot, 2), " (ถือ ", DoubleToString(b.floating, 2), " + ปิดแล้ว ", DoubleToString(real, 2), ") / เป้า ", DoubleToString(CycleTarget(), 2), " USC (เคยติดลบ ", DoubleToString(g_worst, 2), (CycleLock() > 0 ? " | ล็อกปิด " + DoubleToString(CycleLock(), 0) : ""), ")",
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
