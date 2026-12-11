//+------------------------------------------------------------------+
//| EA_POSEIDON_LOCK_V3                                                   |
//| ไม้แรก 0.01 ตามสีแท่ง M15 ล่าสุด (เขียว = Buy / แดง = Sell) TP $5      |
//| ตัวอย่าง (ไม้แรก Sell):                                                |
//|   4300 Sell 0.01                                                      |
//|   4310 Sell 0.02            (ไม้หลักขั้น 1)                            |
//|   4311 Buy 0.01 ล็อก        (ไม้หลัก + $1)                             |
//|   4315 Buy 0.01 ไม้เก็บ TP 4335 (ไม้หลัก + $5, คู่ที่ 1)                |
//|   4320 Sell 0.03            (ไม้หลักขั้น 2)                            |
//|   4321 Buy 0.02 ล็อก                                                   |
//|   4325 Buy 0.02 ไม้เก็บ TP 4335 (ปิดพร้อม 0.01) / 4335 เริ่มคู่ใหม่ -> 4355 |
//| ไม้ล็อกปิดเฉพาะตอนไม่ติดลบ (ราคาย่อกลับถึงราคาเปิดไม้ล็อก)              |
//|   (ขึ้นกลับไปเกิน +$1 อีก -> เปิดไม้ล็อกขั้นนั้นใหม่)                      |
//| กำไรรอบ (ถือ + เก็บแล้ว) ถึงเป้า -> ปิดหมด (เช็คก่อนทุก tick)            |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "3.1"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 98003;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 ไม้แรก Buy ได้
input bool   Enable_Sell        = true;   // 🔴 ไม้แรก Sell ได้
input ENUM_TIMEFRAMES Entry_TF  = PERIOD_M15; // 🕯️ ดูสีแท่งล่าสุดของ TF นี้

input group "=== 2. ล็อต / ระยะ ==="
input double Start_Lot          = 0.01;   // 📦 Lot ไม้แรก
input double Lot_Add            = 0.01;   // ➕ ขั้น n: ไม้หลัก = Start + n x Add / ไม้ล็อก + ไม้เก็บ = Start + (n-1) x Add
input double Step_USD           = 10.0;   // 📏 ราคาสวนจากไม้หลักล่าสุดกี่ $ -> ไม้หลักขั้นใหม่
input double Lock_Offset_USD    = 1.0;    // 🔒 สวนเลยไม้หลักไปอีกกี่ $ -> เปิดไม้ล็อก
input double Lock_BE_USD        = 0.5;    // 🔓 ไม้ล็อกปิดเฉพาะตอนไม่ติดลบ: ราคาย่อกลับมาถึงราคาเปิดไม้ล็อก + ค่านี้ ($) -> ปิดที่เท่าทุน/กำไร
input int    Max_Scalp_Open     = 2;      // 💵 ไม้เก็บค้างพร้อมกันได้สูงสุดกี่ไม้ (1 คู่ = 2)
input double Scalp_Offset_USD   = 5.0;    // 💵 เลยไม้หลักไปอีกกี่ $ -> เปิดไม้เก็บ
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด

input group "=== 3. ปิดกำไร ==="
input double First_TP_USD       = 5.0;    // 🎯 ไม้แรก (ยังไม่ถัว) TP กี่ $
input double Scalp_TP_USD       = 10.0;   // 💵 ไม้เก็บ TP กี่ $ (4315 -> 4325)
input double Basket_Target      = 0.5;    // 💰 มีขั้นแล้ว: กำไรรอบ (ถือ + เก็บแล้ว) ถึงเท่านี้ (USC) -> ปิดหมด
input double Close_Buffer       = 0.0;    // 🧮 บวกเผื่อราคาขยับตอนปิดหลายไม้ (USC): ปิดเมื่อกำไรรอบ >= เป้า + ค่านี้

input group "=== 4. Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 Tester เงินฝาก USD: นับ $1 = 100 USC (ฝาก 10 USD = 1,000 USC)

input group "=== 5. สีบนกราฟ ==="
input bool   Show_Marks         = true;          // 🎨 วาดเครื่องหมายแยกสีตามประเภทไม้
input color  Clr_Main_Buy       = clrDodgerBlue; // 🔵 ไม้หลัก Buy (M)
input color  Clr_Main_Sell      = clrRed;        // 🔴 ไม้หลัก Sell (M)
input color  Clr_Lock           = clrGold;       // 🟡 ไม้ล็อก (L)
input color  Clr_Scalp          = clrLime;       // 🟢 ไม้เก็บ (T)
input color  Clr_Close          = clrSilver;     // ⚪ ปิดไม้ล็อก (✕)

input group "=== 6. ตัวกัน (กันเฉพาะการเริ่มรอบใหม่) ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนเริ่มรอบใหม่
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เริ่มรอบใหม่
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 ก่อนปิดกี่นาที

CTrade        trade;
CPositionInfo pos;

#define MAXN 300
double   g_k = 1.0;
datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0, g_last_close = 0;
double   g_mp[MAXN];          // ราคาไม้หลักแต่ละขั้น
ulong    g_L[MAXN];           // ticket ไม้ล็อกขั้น n (0 = ไม่มี)
ulong    g_T[MAXN];           // ticket ไม้เก็บขั้น n (0 = ไม่มี)
bool     g_arm[MAXN];         // ไม้ล็อกขั้น n พร้อมเปิดไหม (ปิดไปแล้ว -> รอราคาย่อถึงไม้หลักก่อน)
double   g_peak[MAXN];        // ไม้ล็อกขั้น n เคยกำไรสูงสุดกี่ $
double   g_prev_bid = 0, g_prev_ask = 0;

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
double LotMain(int n)  { return NormLot(Start_Lot + n * Lot_Add); }
double LotSub(int n)   { return NormLot(Start_Lot + (n - 1) * Lot_Add); }

struct Cycle
{
    int      cnt, dir, n;
    double   extreme, floating;
    datetime start;
    ulong    first_id;
};

int CmtNum(string c, string tag)
{
    int p = StringFind(c, "LOCK " + tag);
    if(p < 0) return -1;
    return (int)StringToInteger(StringSubstr(c, p + 6));
}

Cycle GetCycle()
{
    Cycle c; c.cnt = 0; c.dir = 0; c.n = 0; c.extreme = 0; c.floating = 0; c.start = 0; c.first_id = 0;
    ArrayInitialize(g_mp, 0); ArrayInitialize(g_L, 0); ArrayInitialize(g_T, 0);
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        c.cnt++;
        c.floating += (pos.Profit() + pos.Swap() + pos.Commission()) * g_k;
        if(c.start == 0 || pos.Time() < c.start) c.start = pos.Time();
        ulong pid = (ulong)pos.Identifier();
        if(c.first_id == 0 || pid < c.first_id) c.first_id = pid;
        string cm = pos.Comment();
        int l = CmtNum(cm, "L"); if(l >= 1 && l < MAXN) g_L[l] = pos.Ticket();
        int t = CmtNum(cm, "T"); if(t >= 1 && t < MAXN) g_T[t] = pos.Ticket();
        int m = CmtNum(cm, "M");
        if(m >= 0)
        {
            int d = (pos.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
            c.dir = d;
            if(m > c.n) c.n = m;
            if(m < MAXN) g_mp[m] = pos.PriceOpen();
            double p = pos.PriceOpen();
            if(c.extreme == 0 || (d == 1 ? p < c.extreme : p > c.extreme)) c.extreme = p;
        }
    }
    return c;
}

// กำไรที่ปิดไปแล้วของรอบนี้: นับเฉพาะไม้ที่เลขออเดอร์ >= ไม้แรกของรอบ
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
    ArrayInitialize(g_arm, true); ArrayInitialize(g_peak, 0);
    Print(why);
}

void ClearMainTP()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic
           && CmtNum(pos.Comment(), "M") >= 0 && pos.TakeProfit() > 0)
            trade.PositionModify(pos.Ticket(), pos.StopLoss(), 0);
}

//--- 🎨 เครื่องหมายบนกราฟ
#define OBJ_PFX "LKV3_"
int g_obj_seq = 0;

color KindColor(string cmt, int dir)
{
    if(StringFind(cmt, "LOCK L") >= 0) return Clr_Lock;
    if(StringFind(cmt, "LOCK T") >= 0) return Clr_Scalp;
    return (dir == 1) ? Clr_Main_Buy : Clr_Main_Sell;
}

void Mark(double price, int code, color clr, string label)
{
    if(!Show_Marks || price <= 0) return;
    datetime t = TimeCurrent();
    string nm = OBJ_PFX + "A" + IntegerToString((long)t) + "_" + IntegerToString(g_obj_seq++);
    if(ObjectCreate(0, nm, OBJ_ARROW, 0, t, price))
    {
        ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, code);
        ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
        ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
        ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_CENTER);
        ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(0, nm, OBJPROP_BACK, false);
    }
    if(label == "") return;
    string tx = nm + "_t";
    if(ObjectCreate(0, tx, OBJ_TEXT, 0, t, price))
    {
        ObjectSetString(0, tx, OBJPROP_TEXT, "  " + label);
        ObjectSetInteger(0, tx, OBJPROP_COLOR, clr);
        ObjectSetInteger(0, tx, OBJPROP_FONTSIZE, 8);
        ObjectSetInteger(0, tx, OBJPROP_ANCHOR, ANCHOR_LEFT);
        ObjectSetInteger(0, tx, OBJPROP_SELECTABLE, false);
    }
}

// เส้นแนวนอนที่ราคาเปิดของไม้ที่ยังถืออยู่ (สีตามประเภทไม้) ไม้ปิดแล้ว -> ลบเส้น
void UpdateLines()
{
    if(!Show_Marks) return;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        string nm = OBJ_PFX + "H" + IntegerToString((long)pos.Ticket());
        if(ObjectFind(0, nm) >= 0) continue;
        int d = (pos.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
        string cm = pos.Comment();
        if(ObjectCreate(0, nm, OBJ_HLINE, 0, 0, pos.PriceOpen()))
        {
            ObjectSetInteger(0, nm, OBJPROP_COLOR, KindColor(cm, d));
            ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, nm, OBJPROP_BACK, true);
            ObjectSetString(0, nm, OBJPROP_TEXT, StringSubstr(cm, 5) + (d == 1 ? " Buy " : " Sell ") + DoubleToString(pos.Volume(), 2));
        }
    }
    for(int j = ObjectsTotal(0, 0, OBJ_HLINE) - 1; j >= 0; j--)
    {
        string nm = ObjectName(0, j, 0, OBJ_HLINE);
        if(StringFind(nm, OBJ_PFX + "H") != 0) continue;
        ulong tk = (ulong)StringToInteger(StringSubstr(nm, StringLen(OBJ_PFX) + 1));
        if(!PositionSelectByTicket(tk)) ObjectDelete(0, nm);
    }
}

bool OpenOrder(int dir, double lot, double tp_price, string cmt)
{
    bool ok;
    if(dir == 1) ok = trade.Buy(lot, _Symbol, 0, 0, tp_price > 0 ? NP(tp_price) : 0, cmt);
    else         ok = trade.Sell(lot, _Symbol, 0, 0, tp_price > 0 ? NP(tp_price) : 0, cmt);
    if(ok) Mark(trade.ResultPrice(), dir == 1 ? 233 : 234, KindColor(cmt, dir), StringSubstr(cmt, 5) + " " + DoubleToString(lot, 2));
    return ok;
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
    ArrayInitialize(g_arm, true); ArrayInitialize(g_peak, 0);
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    string cur = AccountInfoString(ACCOUNT_CURRENCY);
    g_k = 1.0;
    if(Tester_As_USC && MQLInfoInteger(MQL_TESTER) && cur != "USC" && StringFind(cur, "US") == 0)
    {
        g_k = 100.0;
        Print("🧪 Tester เงินฝาก ", cur, " -> นับเป็น USC (x100) | ทุน ", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE) * 100, 0), " USC");
    }
    Print("EA_POSEIDON_LOCK_V3 เริ่มทำงาน: ขั้น $", Step_USD, " ล็อก +$", Lock_Offset_USD, " ไม้เก็บ +$", Scalp_Offset_USD, " TP $", Scalp_TP_USD, " เป้ารอบ ", Basket_Target + Close_Buffer);
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    Comment("");
    if(!MQLInfoInteger(MQL_TESTER)) ObjectsDeleteAll(0, OBJ_PFX + "H");   // ลบเส้นราคาเปิด (เก็บลูกศรไว้ดูย้อนหลัง)
}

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
    double pb = g_prev_bid, pa = g_prev_ask;
    g_prev_bid = bid; g_prev_ask = ask;
    bool spread_ok = (Max_Spread_USD <= 0 || ask - bid <= Max_Spread_USD);
    Cycle c = GetCycle();
    UpdateLines();
    string st = "";
    double real = 0, tot = 0;

    if(!algo) st = "⛔ Algo Trading ปิด";
    else if(c.cnt == 0)
    {
        datetime bar = iTime(_Symbol, Entry_TF, 0);
        if(now <= g_last_close) st = "รอ 1 วินาทีหลังปิดรอบ";
        else if(now < g_wait_until || NearBreak()) st = "⏸️ ช่วงพัก ไม่เริ่มรอบใหม่";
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
                if(OpenOrder(d, NormLot(Start_Lot), First_TP_USD > 0 ? tp : 0, "LOCK M0"))
                    Print("🕯️ แท่งล่าสุด", (d == 1 ? "เขียว -> Buy " : "แดง -> Sell "), NormLot(Start_Lot), " TP $", First_TP_USD);
            }
            st = "เปิดไม้แรก";
        }
    }
    else if(c.dir == 0)
    {
        CloseAll("⚠️ ไม่มีไม้หลักเหลือ -> ปิดทั้งหมด");
        return;
    }
    else
    {
        real = RealizedSince(c.start, c.first_id);
        tot = c.floating + real;
        int dm = c.dir;    // ทิศไม้หลัก
        int sd = -dm;      // ทิศไม้ล็อก / ไม้เก็บ
        // ราคาที่ใช้วัด "สวนไม้หลักไปแล้วกี่ $": ไม้หลัก Sell ใช้ Ask (ราคาเปิด Buy) / ไม้หลัก Buy ใช้ Bid
        double px  = (dm == -1) ? ask : bid;
        double ppx = (dm == -1) ? pa  : pb;
        // ราคาปิดไม้ล็อก: ล็อก Buy ปิดที่ Bid / ล็อก Sell ปิดที่ Ask
        double cx  = (sd == 1) ? bid : ask;

        // 💰 1) กำไรรอบถึงเป้า -> ปิดหมด (เช็คก่อนทุกอย่าง)
        if(c.n >= 1 && tot >= Basket_Target + Close_Buffer)
        {
            CloseAll(StringFormat("💰 กำไรรอบ %.2f (ถือ %.2f + เก็บแล้ว %.2f) -> ปิดทุกไม้ (ขั้น %d)", tot, c.floating, real, c.n));
            return;
        }

        if(!spread_ok) st = "💱 Spread กว้าง รอ";
        else
        {
            // 📏 2) สวนจากไม้หลักล่าสุดเกิน Step -> ไม้หลักขั้นใหม่ (ไม้หลักอย่างเดียว)
            bool hit = (dm == 1) ? (bid <= c.extreme - Step_USD) : (ask >= c.extreme + Step_USD);
            if(hit)
            {
                int nn = c.n + 1;
                if(nn < MAXN && OpenOrder(dm, LotMain(nn), 0, "LOCK M" + IntegerToString(nn)))
                {
                    ClearMainTP();
                    Print("📏 ขั้น ", nn, ": ", (dm == 1 ? "Buy " : "Sell "), LotMain(nn));
                }
                return;
            }

            for(int k = 1; k <= c.n && k < MAXN; k++)
            {
                double base = g_mp[k];
                if(base <= 0) continue;
                // ระยะที่ราคาสวนไม้หลักขั้น k ไปแล้ว (+ = สวน)
                double adv  = (px - base) * (-dm);
                double padv = (ppx > 0) ? (ppx - base) * (-dm) : -1e9;

                // 🔒 3) ไม้ล็อก: สวนเลยไม้หลัก +$1 -> เปิด
                //     ปิดเฉพาะตอนไม่ติดลบ: เคยกำไร > Lock_BE แล้วราคาย่อกลับมาถึงราคาเปิด + Lock_BE (กำไร >= 0) -> ปิด
                //     ราคากระโดดผ่านจนติดลบ -> ถือต่อ (ไม่ตัดขาดทุน) รอรวบไม้ / ราคากลับขึ้นมาค่อยปิดที่เท่าทุน
                //     ปิดแล้ว -> ราคาต้องย่อถึงราคาไม้หลักก่อน ถึงจะเปิดไม้ล็อกขั้นนี้ใหม่ได้ (กันเปิด/ปิดรัว)
                if(adv <= 0) g_arm[k] = true;
                if(g_L[k] == 0 && g_arm[k] && adv >= Lock_Offset_USD)
                {
                    if(OpenOrder(sd, LotSub(k), 0, "LOCK L" + IntegerToString(k)))
                    {
                        g_peak[k] = 0;
                        Print("🔒 ล็อกขั้น ", k, ": ", (sd == 1 ? "Buy " : "Sell "), LotSub(k));
                    }
                }
                else if(g_L[k] > 0 && PositionSelectByTicket(g_L[k]))
                {
                    double op   = PositionGetDouble(POSITION_PRICE_OPEN);
                    double pl   = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
                    double mv   = (cx - op) * sd;                                   // ไม้ล็อกกำไรกี่ $ (ราคา)
                    double pcx  = (sd == 1) ? pb : pa;
                    double pmv  = (pcx > 0) ? (pcx - op) * sd : mv;
                    if(mv > g_peak[k]) g_peak[k] = mv;
                    bool falling = (mv < pmv);
                    if(pl >= 0 && mv >= 0 && mv <= Lock_BE_USD && g_peak[k] > Lock_BE_USD && falling)
                    {
                        if(trade.PositionClose(g_L[k]))
                        {
                            g_arm[k] = false;
                            Mark(trade.ResultPrice(), 251, Clr_Close, "");
                            Print("🔓 ราคาย่อกลับถึงราคาเปิดไม้ล็อกขั้น ", k, " -> ปิดเท่าทุน (", DoubleToString(pl * g_k, 2), " USC)");
                        }
                    }
                }

                // 💵 4) ไม้เก็บ: สวนเลยไม้หลัก +$5 -> เปิด / จับคู่ทีละ 2 ไม้ TP ร่วมกัน
                //     T1 (4315) + T2 (4325) -> TP 4335 / T3 (4335) + T4 (4345) -> TP 4355 ...
                //     ไม้คี่ = ไม้แรกของคู่: TP = จุด + Step + Scalp_TP / ไม้คู่: TP เดียวกับไม้คี่ของคู่
                //     ขั้นล่าสุด: ถึงจุดก็เปิด / ขั้นที่ผ่านมาแล้ว: เปิดเมื่อราคาวิ่งสวนผ่านจุดนั้นอีกรอบ
                //     ไม้คี่ (เริ่มคู่ใหม่) เปิดได้เมื่อคู่ก่อนหน้าปิดหมดแล้ว
                bool odd = (k % 2 == 1);
                int t_open = 0;
                for(int q = 1; q <= c.n && q < MAXN; q++) if(g_T[q] > 0) t_open++;
                // ไม้คี่ (เริ่มคู่ใหม่): ต้องไม่มีไม้เก็บค้าง / ไม้คู่: ต้องมีไม้แรกของคู่ค้างอยู่หรือคู่ว่าง และรวมไม่เกิน Max_Scalp_Open
                bool prev_ok = odd ? (t_open == 0) : (t_open == 0 || g_T[k - 1] > 0);
                if(t_open >= Max_Scalp_Open) prev_ok = false;
                if(g_T[k] == 0 && prev_ok)
                {
                    bool at_top = (k == c.n && adv >= Scalp_Offset_USD && adv <= Scalp_Offset_USD + Step_USD / 4);
                    bool cross  = (padv < Scalp_Offset_USD && adv >= Scalp_Offset_USD);
                    if(at_top || cross)
                    {
                        double lv = base - dm * Scalp_Offset_USD;            // จุดไม้เก็บ
                        double tp = lv - dm * (Scalp_TP_USD + (odd ? Step_USD : 0));   // ไม้คี่ 4315 -> 4335 / ไม้คู่ 4325 -> 4335
                        if(!odd && g_T[k - 1] > 0 && PositionSelectByTicket(g_T[k - 1]) && PositionGetDouble(POSITION_TP) > 0)
                            tp = PositionGetDouble(POSITION_TP);              // ใช้ TP เดียวกับไม้แรกของคู่ -> ปิดพร้อมกัน
                        if(OpenOrder(sd, LotSub(k), tp, "LOCK T" + IntegerToString(k)))
                            Print("💵 ไม้เก็บขั้น ", k, ": ", (sd == 1 ? "Buy " : "Sell "), LotSub(k), " TP ", DoubleToString(tp, _Digits));
                    }
                }
            }
        }
        double nxt = (dm == 1) ? c.extreme - Step_USD : c.extreme + Step_USD;
        st = StringFormat("ไม้หลัก %s | ขั้น %d | ขั้นถัดไป %s | ไม้ %d", (dm == 1 ? "Buy" : "Sell"), c.n, DoubleToString(nxt, _Digits), c.cnt);
    }

    Comment("EA_POSEIDON_LOCK_V3\n", st,
            "\nกำไรรอบ: ", DoubleToString(tot, 2), " (ถือ ", DoubleToString(c.floating, 2), " + เก็บแล้ว ", DoubleToString(real, 2), ") / เป้า ", DoubleToString(Basket_Target + Close_Buffer, 2), " USC",
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
