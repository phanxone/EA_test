//+------------------------------------------------------------------+
//| EA_POSEIDON_FLIP_V1                                                   |
//| ไม้แรก 0.01 ตามสีแท่ง M15 ล่าสุด TP $10                               |
//| ตัวอย่าง (ไม้แรก Sell 4300):                                          |
//|  ขึ้นทุก $10 -> Sell 0.01 (4310, 4320 ...)                            |
//|  ย่อ $2 จาก Sell ล่าสุด -> ถัว Buy เป็นช่วง (ช่วงละ $10 หยุด $10)      |
//|   ช่วง 1: 4308 0.01 / 4306 0.02 / 4304 0.03 / 4302 0.04 / 4300 หยุด    |
//|   4290 Sell 0.02 (B2) แล้วถัวต่อ 4288 0.06 ... 4282 0.09 / 4280 หยุด   |
//|   4270 Sell 0.03 (B3) แล้วถัวต่อ ...                                   |
//|  ถัวในช่วงแล้วเด้งกลับถึงหัวช่วง (4290) -> Sell 0.01,0.02.. ทุก $2      |
//|   (4290 ... 4298) ถึง 4300 หยุด                                       |
//|  มีถัว Buy แล้ว ขึ้นเลย Sell สูงสุด + $10 -> ถัว Sell เป็นช่วงเหมือนกัน |
//|  กำไรรวมทั้งชุด (ถือ + ปิดไปแล้วในรอบ) >= 100 USC -> ปิดทุกไม้           |
//| คอมเมนต์: M0 แรก / A ทุก$10 / C ถัวตรงข้าม / B Sell หัวช่วง /          |
//|           R ถัวเด้งกลับ / G ถัวฝั่งไม้แรก                              |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.1"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 98101;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 ไม้แรก Buy ได้
input bool   Enable_Sell        = true;   // 🔴 ไม้แรก Sell ได้
input ENUM_TIMEFRAMES Entry_TF  = PERIOD_M15; // 🕯️ ไม้แรกตามสีแท่งล่าสุดของ TF นี้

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
input double Grid_Lot_Add       = 0.01;   // ➕ ถัวไม้ที่ n = n x ค่านี้ (0.01, 0.02, 0.03 ...)
input double Counter_Start_USD  = 2.0;    // ↩️ ราคาย่อจากไม้ทุก $10 ล่าสุดกี่ $ -> เริ่มถัวฝั่งตรงข้าม
input double Regrid_Gap_USD     = 10.0;   // ↪️ มีถัวฝั่งตรงข้ามแล้ว ราคาสวนเลยไม้ฝั่งไม้แรกสูงสุดกี่ $ -> เริ่มถัวฝั่งไม้แรก
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด
input double Band_Width_USD     = 10.0;   // 📦 ถัวเป็นช่วง: ช่วงละกี่ $ แล้วหยุด
input double Band_Gap_USD       = 10.0;   // ⏸️ หยุดรอกี่ $ แล้วค่อยเริ่มช่วงใหม่
input double Band_Lot_Add       = 0.01;   // 🟡 หัวช่วงที่ k เปิดฝั่งไม้แรก k x ค่านี้ (ช่วง 2 = 0.02)

input group "=== 5. ปิดกำไร ==="
input double Basket_Target      = 300.0;  // 💰 กำไรรวมทั้งชุด (ถือ + ปิดไปแล้วในรอบ) ถึงเท่านี้ (USC) -> ปิดหมด
input double Trail_Start        = 100.0;  // 👀 กำไรรวมถึงเท่านี้ -> เริ่มจับกำไรสูงสุด (USC)
input double Lock1_Hit          = 200.0;  // 🔒 เคยแตะ ...
input double Lock1_Close        = 150.0;  // 🔒 ... แล้วย่อเหลือเท่านี้ -> ปิดหมด
input double Lock2_Hit          = 250.0;  // 🔒 เคยแตะ ...
input double Lock2_Close        = 200.0;  // 🔒 ... แล้วย่อเหลือเท่านี้ -> ปิดหมด

input group "=== 6. Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 Tester เงินฝาก USD: นับ $1 = 100 USC

input group "=== 7. สีบนกราฟ ==="
input bool   Show_Marks         = true;          // 🎨 วาดป้ายแยกสีตามประเภทไม้
input color  Clr_First          = clrWhite;      // ⚪ ไม้แรก (M0)
input color  Clr_Ladder         = clrOrange;     // 🟠 ไม้ทุก $10 (A)
input color  Clr_Counter        = clrDodgerBlue; // 🔵 ถัวฝั่งตรงข้าม (C)
input color  Clr_Regrid         = clrMagenta;    // 🟣 ถัวฝั่งไม้แรก (G)
input color  Clr_Band           = clrGold;       // 🟡 หัวช่วง (B)
input color  Clr_Rebound        = clrTomato;     // 🔴 ถัวเด้งกลับ (R)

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
double   g_bpeak = 0;         // กำไรรวมสูงสุดของชุด (หลังแตะ Trail_Start)
double   g_peak = 0;          // ไม้แรกเคยกำไรสูงสุดกี่ $
int      g_seq = 0;
datetime g_block_until = 0;   // เปิดไม้ไม่ผ่าน (เงินไม่พอ/ตลาดปิด) -> พักส่งคำสั่ง
datetime g_close_block = 0;   // ปิดไม้ไม่ผ่าน -> พักก่อนลองใหม่
#define MAX_BAND 64

struct Book
{
    int      cnt, dir;              // dir = ทิศไม้แรก
    double   first;                 // ราคาไม้แรก
    int      nA, nC, nG, nB;        // จำนวนไม้แต่ละกลุ่ม
    int      rCnt[MAX_BAND];        // ไม้ถัวเด้งกลับ แต่ละช่วง
    double   c1;                    // ราคา C1
    double   lastA;                 // ไม้ทุก $10 ล่าสุด (ไกลสุด)
    double   extC;                  // ถัวฝั่งตรงข้าม ไม้ไกลสุด
    double   extG;                  // ถัวฝั่งไม้แรก ไม้ไกลสุด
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
double NP(double p) { return NormalizeDouble(p, _Digits); }

int CmtNum(string c, string tag)
{
    int p = StringFind(c, "FLIP " + tag);
    if(p < 0) return -1;
    return (int)StringToInteger(StringSubstr(c, p + 6));
}

// จำนวนระดับในช่วง: from = 1 (เริ่มที่ระยะ step) / 0 (เริ่มที่หัวช่วง)
int Levels(int from)
{
    int n = 0;
    for(int i = from; i < 1000; i++) { if(i * Grid_Step_USD >= Band_Width_USD - 1e-9) break; n++; }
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
        if(cc >= 1) { b.nC = MathMax(b.nC, cc); if(Further(p, b.extC, d)) b.extC = p; }
        if(g >= 1)  { b.nG = MathMax(b.nG, g);  if(Further(p, b.extG, d)) b.extG = p; }
        if(cc == 1) b.c1 = p;
        int bb = CmtNum(cm, "B"), rr = CmtNum(cm, "R");
        if(bb >= 2) b.nB = MathMax(b.nB, bb - 1);
        if(rr >= 100) { int k = rr / 100; if(k < MAX_BAND) b.rCnt[k]++; }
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
    bool fail = false;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            if(!trade.PositionClose(pos.Ticket())) fail = true;
    if(fail) { g_close_block = TimeCurrent() + 30; Print("⚠️ ปิดไม้ไม่ผ่าน (", trade.ResultRetcodeDescription(), ") -> ลองใหม่อีก 30 วินาที"); return; }
    g_last_close = TimeCurrent();
    g_peak = 0;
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
    else
    {
        g_block_until = TimeCurrent() + 60;
        Print("⚠️ เปิด ", tag, " ไม่ผ่าน (", trade.ResultRetcodeDescription(), ") -> พักส่งคำสั่ง 60 วินาที");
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
    Print("EA_POSEIDON_FLIP_V1 เริ่มทำงาน: ไม้แรก TP $", First_TP_USD, " | ถัวทุก $", Grid_Step_USD, " | เป้า ", Basket_Target, " USC | ช่วงละ $", Band_Width_USD, " หยุด $", Band_Gap_USD);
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
        g_bpeak = 0;
        datetime bar = iTime(_Symbol, Entry_TF, 0);
        if(now <= g_last_close) st = "รอ 1 วินาทีหลังปิดรอบ";
        else if(now < g_wait_until || NearBreak()) st = "⏸️ ช่วงพัก ไม่เริ่มรอบใหม่";
        else if(!InTradeHours()) st = StringFormat("⏰ นอกเวลาเทรด (%02d:00-%02d:00 เวลาไทย) ไม่เริ่มรอบใหม่", Trade_Start_Hour, Trade_End_Hour);
        else if(!spread_ok) st = "💱 Spread กว้าง";
        else if(bar == g_last_bar) st = "รอแท่งใหม่";
        else
        {
            double o = iOpen(_Symbol, Entry_TF, 1), cl = iClose(_Symbol, Entry_TF, 1);
            int d = (cl > o) ? 1 : (cl < o) ? -1 : 0;
            if(d == 1 && !Enable_Buy)  d = 0;
            if(d == -1 && !Enable_Sell) d = 0;
            g_last_bar = bar;
            if(d != 0)
            {
                double tp = (d == 1) ? ask + First_TP_USD : bid - First_TP_USD;
                Open(d, NormLot(Start_Lot), First_TP_USD > 0 ? tp : 0, "M0", Clr_First);
            }
            st = "เปิดไม้แรก";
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
        if(b.cnt >= 2 && tot >= Trail_Start && tot > g_bpeak) g_bpeak = tot;
        double lock = 0;
        if(g_bpeak >= Lock2_Hit)      lock = Lock2_Close;
        else if(g_bpeak >= Lock1_Hit) lock = Lock1_Close;
        if(b.cnt >= 2 && lock > 0 && tot <= lock && now >= g_close_block)
        {
            CloseAll(StringFormat("🔒 กำไรเคยแตะ %.2f ย่อเหลือ %.2f USC (ล็อก %.0f) -> ปิดทุกไม้ (%d ไม้)", g_bpeak, tot, lock, b.cnt));
            return;
        }
        if(b.cnt >= 2 && tot >= Basket_Target && now >= g_close_block)
        {
            CloseAll(StringFormat("💰 กำไรรวม %.2f USC (ถือ %.2f + ปิดแล้ว %.2f) -> ปิดทุกไม้ (%d ไม้)", tot, b.floating, real, b.cnt));
            return;
        }

        if(!spread_ok) st = "💱 Spread กว้าง รอ";
        else if(now < g_block_until) st = "⚠️ เปิดไม้ไม่ผ่าน พักส่งคำสั่ง";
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
                    if(Open(od, NormLot(Grid_Lot_Add * 1), 0, "C1", Clr_Counter))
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
                double step = Grid_Step_USD;
                double P  = Band_Width_USD + Band_Gap_USD;              // ช่วง + หยุด
                int    mC = Levels(1), mR = Levels(0);
                // หัวช่วง 1 = ไม้ทุก $10 ล่าสุด (หรือ C1 + $2)
                double T1 = (b.nA > 0) ? b.lastA : b.c1 - d * step;
                double distO = (pxO - T1) * d;                         // ราคาไปทางถัวตรงข้ามกี่ $ จากหัวช่วง 1
                double distD = (pxD - T1) * d;

                // 🟡 หัวช่วงใหม่ (4290, 4270 ...) -> เปิดฝั่งไม้แรก ล็อต k x 0.01
                int kN = b.nB + 2;
                if(b.nC >= mC * (kN - 1) && distD >= (kN - 1) * P)
                {
                    Open(d, NormLot(Band_Lot_Add * kN), 0, "B" + IntegerToString(kN), Clr_Band);
                    return;
                }
                // 📐 ถัวฝั่งตรงข้ามในช่วง (ช่วงละ 4 ไม้) ล็อตต่อเนื่อง 0.01..0.04 / 0.06..0.09 ...
                int j = b.nC + 1, k = (j - 1) / mC + 1, i = (j - 1) % mC + 1;
                if(b.nB >= k - 1 && distO >= (k - 1) * P + i * step)
                {
                    Open(od, NormLot(Grid_Lot_Add * (j + k - 1)), 0, "C" + IntegerToString(j), Clr_Counter);
                    return;
                }
                // 🔴 ถัวในช่วงแล้วเด้งกลับถึงหัวช่วง -> ฝั่งไม้แรก 0.01, 0.02 ... ทุก $2 ถึงสุดช่วงหยุด
                int kD = b.nB + 1;
                if(kD >= 2 && kD < MAX_BAND && b.nC >= mC * (kD - 1) + 1)
                {
                    int r = b.rCnt[kD];
                    if(r < mR && distD <= (kD - 1) * P - r * step)
                    {
                        Open(d, NormLot(Grid_Lot_Add * (r + 1)), 0, "R" + IntegerToString(kD * 100 + r + 1), Clr_Rebound);
                        return;
                    }
                }
                // ↪️ ถัวฝั่งไม้แรก (สวนเลยไม้ฝั่งไม้แรกไกลสุด $10) เป็นช่วงเหมือนกัน
                int jg = b.nG + 1, kg = (jg - 1) / mR + 1, ig = (jg - 1) % mR;
                if((pxD - b.extD) * od >= Regrid_Gap_USD + (kg - 1) * P + ig * step)
                {
                    Open(d, NormLot(Grid_Lot_Add * jg), 0, "G" + IntegerToString(jg), Clr_Regrid);
                    return;
                }
            }
        }
        st = StringFormat("ไม้แรก %s @%s | ทุก$10 %d | ถัวตรงข้าม %d | ถัวฝั่งเดิม %d | หัวช่วง %d | ไม้ %d | peak $%.1f",
                          (d == 1 ? "Buy" : "Sell"), DoubleToString(b.first, _Digits), b.nA, b.nC, b.nG, b.nB, b.cnt, g_peak);
    }

    string lk = "";
    if(g_bpeak > 0)
    {
        lk = "\nกำไรสูงสุด " + DoubleToString(g_bpeak, 2);
        if(g_bpeak >= Lock2_Hit)      lk += " | ล็อกปิด " + DoubleToString(Lock2_Close, 0);
        else if(g_bpeak >= Lock1_Hit) lk += " | ล็อกปิด " + DoubleToString(Lock1_Close, 0);
        else                          lk += " | ยังไม่ล็อก";
    }
    Comment("EA_POSEIDON_FLIP_V1\n", st,
            "\nกำไรรวม: ", DoubleToString(tot, 2), " (ถือ ", DoubleToString(b.floating, 2), " + ปิดแล้ว ", DoubleToString(real, 2), ") / เป้า ", DoubleToString(Basket_Target, 2), " USC",
            lk,
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
