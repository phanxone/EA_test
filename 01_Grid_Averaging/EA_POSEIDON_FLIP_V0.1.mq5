//+------------------------------------------------------------------+
//| EA_POSEIDON_FLIP_V0.1                                                 |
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
input ulong  Magic              = 98102;  // 🔑 รหัสออเดอร์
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
input double Basket_Target      = 100.0;  // 💰 กำไรรวมทั้งชุด (ถือ + ปิดไปแล้วในรอบ) ถึงเท่านี้ (USC) -> ปิดหมด

input group "=== 6. Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 Tester เงินฝาก USD: นับ $1 = 100 USC

input group "=== 7. สีบนกราฟ ==="
input bool   Show_Marks         = true;          // 🎨 วาดป้ายแยกสีตามประเภทไม้
input color  Clr_First          = clrWhite;      // ⚪ ไม้แรก (M0)
input color  Clr_Ladder         = clrOrange;     // 🟠 ไม้ทุก $10 (A)
input color  Clr_Counter        = clrDodgerBlue; // 🔵 ถัวฝั่งตรงข้าม (C)
input color  Clr_Regrid         = clrMagenta;    // 🟣 ถัวฝั่งไม้แรก (G)

input group "=== 8. ตัวกัน (กันเฉพาะการเริ่มรอบใหม่) ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนเริ่มรอบใหม่
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เริ่มรอบใหม่
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 ก่อนปิดกี่นาที
input bool   Use_Trade_Hours    = true;   // ⏰ เริ่มรอบใหม่เฉพาะช่วงเวลา (ไม้ค้างเทรดต่อจนปิด)
input int    Trade_Start_Hour   = 8;      // ⏰ เริ่ม (เวลาไทย)
input int    Trade_End_Hour     = 18;     // ⏰ หยุดเริ่มรอบใหม่ (เวลาไทย)
input int    Thai_Offset_Hours  = 5;      // ⏰ เวลาไทย = เวลาเซิร์ฟเวอร์ + กี่ชั่วโมง

CTrade        trade;
CPositionInfo pos;

double   g_k = 1.0;
datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0, g_last_close = 0;
double   g_peak = 0;          // ไม้แรกเคยกำไรสูงสุดกี่ $
int      g_seq = 0;

struct Book
{
    int      cnt, dir;              // dir = ทิศไม้แรก
    double   first;                 // ราคาไม้แรก
    int      nA, nC, nG;            // จำนวนไม้แต่ละกลุ่ม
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
    Print("EA_POSEIDON_FLIP_V0.1 เริ่มทำงาน: ไม้แรก TP $", First_TP_USD, " | ถัวทุก $", Grid_Step_USD, " | เป้า ", Basket_Target, " USC");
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
        if(b.cnt >= 2 && tot >= Basket_Target)
        {
            CloseAll(StringFormat("💰 กำไรรวม %.2f USC (ถือ %.2f + ปิดแล้ว %.2f) -> ปิดทุกไม้ (%d ไม้)", tot, b.floating, real, b.cnt));
            return;
        }

        if(!spread_ok) st = "💱 Spread กว้าง รอ";
        else
        {
            // ไม้แรกกำไรกี่ $ (ทางราคา)
            double fav = (d == 1) ? (bid - b.first) : (b.first - ask);
            bool only_first = (b.nA == 0 && b.nC == 0 && b.nG == 0);
            if(only_first && fav > g_peak) g_peak = fav;

            if(b.nC == 0)
            {
                // ↩️ เริ่มถัวฝั่งตรงข้าม
                bool startC = false;
                if(only_first && g_peak >= Peak_USD && fav <= Retrace_USD)
                    startC = true;                                                       // ก. ไม้แรกกำไร $8 แล้วย่อเหลือ $6
                if(b.nA > 0 && (pxO - b.lastA) * d >= Counter_Start_USD)
                    startC = true;                                                       // ข. ย่อจากไม้ทุก $10 ล่าสุด $2
                if(startC)
                {
                    if(Open(od, GridLot(1), 0, "C1", Clr_Counter))
                        ClearFirstTP(b.m0_ticket);
                    return;
                }
                // 📏 ยังไม่ถัว: ราคาสวนฝั่งไม้แรกทุก $10 -> เปิด 0.01
                if((pxD - b.extD) * od >= Ladder_Step_USD)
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
                if((pxO - T1) * d >= tgt)
                {
                    Open(od, GridLot(b.nC + 1), 0, "C" + IntegerToString(b.nC + 1), Clr_Counter);
                    return;
                }
                // ↪️ ถัวฝั่งไม้แรก: เริ่มเมื่อสวนเลยไม้ฝั่งไม้แรกไกลสุด $10 / ต่อทุก $2
                if(b.nG == 0)
                {
                    if((pxD - b.extD) * od >= Regrid_Gap_USD)
                    {
                        Open(d, GridLot(1), 0, "G1", Clr_Regrid);
                        return;
                    }
                }
                else if((pxD - b.extG) * od >= Grid_Step_USD)
                {
                    Open(d, GridLot(b.nG + 1), 0, "G" + IntegerToString(b.nG + 1), Clr_Regrid);
                    return;
                }
            }
        }
        st = StringFormat("ไม้แรก %s @%s | ทุก$10 %d | ถัวตรงข้าม %d | ถัวฝั่งเดิม %d | ไม้ %d | peak $%.1f",
                          (d == 1 ? "Buy" : "Sell"), DoubleToString(b.first, _Digits), b.nA, b.nC, b.nG, b.cnt, g_peak);
    }

    Comment("EA_POSEIDON_FLIP_V0.1\n", st,
            "\nกำไรรวม: ", DoubleToString(tot, 2), " (ถือ ", DoubleToString(b.floating, 2), " + ปิดแล้ว ", DoubleToString(real, 2), ") / เป้า ", DoubleToString(Basket_Target, 2), " USC",
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
