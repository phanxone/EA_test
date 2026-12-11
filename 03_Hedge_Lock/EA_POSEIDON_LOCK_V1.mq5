//+------------------------------------------------------------------+
//| EA_POSEIDON_LOCK_V1                                                   |
//| V1: ไม้ล็อกโดน TP แล้ว ราคากลับมาที่จุดเดิม -> เปิดไม้ล็อกใหม่            |
//| ไม้แรก 0.01 ตามสีแท่ง M15 ล่าสุด (เขียว = Buy / แดง = Sell) TP $5      |
//| ราคาสวนทุก $10: ถัวฝั่งเดิม Lot +0.01 + เปิดไม้ล็อกฝั่งตรงข้าม           |
//|   เช่น Sell 0.01 -> สวน $10: Sell 0.02 + Buy 0.01                       |
//|                  -> สวน $20: Sell 0.03 + Buy 0.02                       |
//| ไม้ล็อกแต่ละไม้ TP $5 / กำไรรอบ (ถือ + เก็บแล้ว) ถึงเป้า -> ปิดหมด       |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 98001;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 ไม้แรก Buy ได้
input bool   Enable_Sell        = true;   // 🔴 ไม้แรก Sell ได้
input ENUM_TIMEFRAMES Entry_TF  = PERIOD_M15; // 🕯️ ดูสีแท่งล่าสุดของ TF นี้

input group "=== 2. ล็อต / ระยะ ==="
input double Start_Lot          = 0.01;   // 📦 Lot ไม้แรก
input double Lot_Add            = 0.01;   // ➕ ไม้ถัวเพิ่มขั้นละเท่านี้ (ขั้น n: ถัว = Start + n x Add / ล็อก = Start + (n-1) x Add)
input double Step_USD           = 10.0;   // 📏 ราคาสวนจากไม้ถัวล่าสุดกี่ $ -> ถัว + ล็อก
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด

input group "=== 3. ปิดกำไร ==="
input double First_TP_USD       = 5.0;    // 🎯 ไม้แรก (ยังไม่ถัว) TP กี่ $
input double Lock_TP_USD        = 5.0;    // 🔒 ไม้ล็อกแต่ละไม้ TP กี่ $
input double Basket_Target      = 5.0;    // 💰 มีไม้ถัวแล้ว: กำไรรอบ (ถือ + ไม้ที่ปิดไปแล้ว) ถึงเท่านี้ (USC) -> ปิดหมด
input bool   Relock             = true;   // 🔁 ไม้ล็อกโดน TP แล้ว ราคากลับมาที่จุดเดิม -> เปิดไม้ล็อกใหม่
input int    Max_Relock         = 0;      // 🔁 เปิดไม้ล็อกซ้ำต่อขั้นได้กี่ครั้ง (0 = ไม่จำกัด)

input group "=== 4. Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 Tester เงินฝาก USD: นับ $1 = 100 USC (ฝาก 10 USD = 1,000 USC)

input group "=== 5. ตัวกัน (กันเฉพาะการเริ่มรอบใหม่) ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนเริ่มรอบใหม่
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เริ่มรอบใหม่
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 ก่อนปิดกี่นาที

CTrade        trade;
CPositionInfo pos;

double   g_k = 1.0;              // ตัวคูณเงิน -> USC
datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0, g_last_close = 0;
#define MAXN 300
double   g_mp[MAXN];             // ราคาไม้หลักแต่ละขั้น (= จุดเปิดไม้ล็อก)
bool     g_hasH[MAXN];           // ขั้นนี้มีไม้ล็อกเปิดอยู่ไหม
int      g_relock[MAXN];         // นับจำนวนเปิดไม้ล็อกซ้ำ
bool     g_need_hedge = false;   // ไม้ล็อกเปิดไม่ผ่าน -> ลองใหม่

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

// สถานะรอบ
struct Cycle
{
    int      cnt;        // จำนวนไม้ทั้งหมด
    int      dir;        // ทิศไม้หลัก 1 = Buy / -1 = Sell / 0 = ไม่มี
    int      n;          // ขั้นถัวล่าสุด (0 = มีแค่ไม้แรก)
    double   extreme;    // ราคาไม้หลักที่ไกลสุด
    double   floating;   // กำไรลอย (USC)
    datetime start;      // เวลาเปิดไม้แรกของรอบ
};

// อ่านเลขขั้นจากคอมเมนต์ "LOCK M3" / "LOCK H2"
int CmtNum(string c, string tag)
{
    int p = StringFind(c, "LOCK " + tag);
    if(p < 0) return -1;
    return (int)StringToInteger(StringSubstr(c, p + 6));
}

Cycle GetCycle()
{
    Cycle c; c.cnt = 0; c.dir = 0; c.n = 0; c.extreme = 0; c.floating = 0; c.start = 0;
    ArrayInitialize(g_mp, 0); ArrayInitialize(g_hasH, false);
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        c.cnt++;
        c.floating += (pos.Profit() + pos.Swap() + pos.Commission()) * g_k;
        if(c.start == 0 || pos.Time() < c.start) c.start = pos.Time();
        int h = CmtNum(pos.Comment(), "H");
        if(h >= 0 && h < MAXN) g_hasH[h] = true;
        int m = CmtNum(pos.Comment(), "M");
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

// กำไรที่ปิดไปแล้วในรอบนี้ (ไม้ล็อกที่โดน TP ฯลฯ)
double RealizedSince(datetime from)
{
    if(from <= 0) return 0;
    if(!HistorySelect(from, TimeCurrent() + 60)) return 0;
    double s = 0;
    for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
    {
        ulong d = HistoryDealGetTicket(i);
        if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
        if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != Magic) continue;
        if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
        if((datetime)HistoryDealGetInteger(d, DEAL_TIME) < from) continue;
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
    ArrayInitialize(g_relock, 0);
    g_need_hedge = false;
    Print(why);
}

// ล้าง TP ของไม้หลัก (เริ่มถัวแล้ว ให้ปิดรวมทั้งชุดแทน)
void ClearMainTP()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic
           && CmtNum(pos.Comment(), "M") >= 0 && pos.TakeProfit() > 0)
            trade.PositionModify(pos.Ticket(), pos.StopLoss(), 0);
}

bool OpenOrder(int dir, double lot, double tp_usd, string cmt)
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    if(dir == 1)
    {
        double tp = tp_usd > 0 ? NP(ask + tp_usd) : 0;
        return trade.Buy(lot, _Symbol, 0, 0, tp, cmt);
    }
    double tp = tp_usd > 0 ? NP(bid - tp_usd) : 0;
    return trade.Sell(lot, _Symbol, 0, 0, tp, cmt);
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
    Print("EA_POSEIDON_LOCK_V1 เริ่มทำงาน: ระยะ $", Step_USD, " ไม้แรก TP $", First_TP_USD, " ไม้ล็อก TP $", Lock_TP_USD, " เป้ารอบ ", Basket_Target);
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
    Cycle c = GetCycle();
    string st = "";
    double real = 0, tot = 0;

    if(!algo) st = "⛔ Algo Trading ปิด";
    else if(c.cnt == 0)
    {
        // 🕯️ เริ่มรอบใหม่: ดูสีแท่งล่าสุด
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
            ArrayInitialize(g_relock, 0); g_need_hedge = false;
            if(d != 0 && OpenOrder(d, NormLot(Start_Lot), First_TP_USD, "LOCK M0"))
                Print("🕯️ แท่งล่าสุด", (d == 1 ? "เขียว -> Buy " : "แดง -> Sell "), NormLot(Start_Lot), " TP $", First_TP_USD);
            st = "เปิดไม้แรก";
        }
    }
    else if(c.dir == 0)
    {
        // เหลือแต่ไม้ล็อก (ไม้หลักหายไป) -> ปิดทิ้งเริ่มใหม่
        CloseAll("⚠️ เหลือแต่ไม้ล็อก -> ปิดทั้งหมด");
        return;
    }
    else
    {
        real = RealizedSince(c.start);
        tot = c.floating + real;

        // 💰 มีไม้ถัวแล้ว: กำไรรอบถึงเป้า -> ปิดหมด
        if(c.n >= 1 && tot >= Basket_Target)
        {
            CloseAll(StringFormat("💰 กำไรรอบ %.2f (ถือ %.2f + เก็บแล้ว %.2f) -> ปิดทุกไม้ (ขั้น %d)", tot, c.floating, real, c.n));
            return;
        }

        // 🔒 ไม้ล็อกขั้นล่าสุดเปิดไม่ผ่าน -> ลองใหม่
        if(g_need_hedge && c.n >= 1 && c.n < MAXN && !g_hasH[c.n] && spread_ok)
        {
            if(OpenOrder(-c.dir, NormLot(Start_Lot + (c.n - 1) * Lot_Add), Lock_TP_USD, "LOCK H" + IntegerToString(c.n)))
            { g_need_hedge = false; Print("🔒 เปิดไม้ล็อกขั้น ", c.n, " ซ้ำ (ครั้งก่อนไม่ผ่าน)"); }
            return;
        }
        if(c.n >= 1 && c.n < MAXN && g_hasH[c.n]) g_need_hedge = false;

        // 🔁 ไม้ล็อกโดน TP ไปแล้ว ราคากลับมาที่จุดเดิม -> เปิดไม้ล็อกใหม่
        if(Relock && spread_ok)
        {
            for(int k = 1; k <= c.n && k < MAXN; k++)
            {
                if(g_hasH[k] || g_mp[k] <= 0) continue;
                if(k == c.n && g_need_hedge) continue;
                if(Max_Relock > 0 && g_relock[k] >= Max_Relock) continue;
                // ไม้หลัก Sell -> ล็อก Buy: ราคาลงกลับมาถึงจุดเดิม / ไม้หลัก Buy -> ล็อก Sell: ราคาขึ้นกลับมาถึงจุดเดิม
                bool back = (c.dir == -1) ? (ask <= g_mp[k]) : (bid >= g_mp[k]);
                if(!back) continue;
                double lh = NormLot(Start_Lot + (k - 1) * Lot_Add);
                if(OpenOrder(-c.dir, lh, Lock_TP_USD, "LOCK H" + IntegerToString(k)))
                {
                    g_relock[k]++;
                    Print("🔁 ราคากลับมาที่ ", DoubleToString(g_mp[k], _Digits), " -> เปิดไม้ล็อกขั้น ", k, " ใหม่ ", (c.dir == 1 ? "Sell " : "Buy "), lh, " (ครั้งที่ ", g_relock[k], ")");
                }
            }
        }

        // 📏 ราคาสวนจากไม้หลักล่าสุดเกิน Step -> ถัว + ล็อก
        bool hit = (c.dir == 1) ? (bid <= c.extreme - Step_USD) : (ask >= c.extreme + Step_USD);
        if(hit && spread_ok)
        {
            int nn = c.n + 1;
            double lm = NormLot(Start_Lot + nn * Lot_Add);
            double lh = NormLot(Start_Lot + (nn - 1) * Lot_Add);
            if(OpenOrder(c.dir, lm, 0, "LOCK M" + IntegerToString(nn)))
            {
                g_need_hedge = !OpenOrder(-c.dir, lh, Lock_TP_USD, "LOCK H" + IntegerToString(nn));
                ClearMainTP();
                Print("📏 ขั้น ", nn, ": ถัว ", (c.dir == 1 ? "Buy " : "Sell "), lm, " + ล็อก ", (c.dir == 1 ? "Sell " : "Buy "), lh, " (TP $", Lock_TP_USD, ")");
            }
            return;
        }
        double nxt = (c.dir == 1) ? c.extreme - Step_USD : c.extreme + Step_USD;
        st = StringFormat("ไม้หลัก %s | ขั้น %d | ถัวต่อที่ %s | ไม้ %d", (c.dir == 1 ? "Buy" : "Sell"), c.n, DoubleToString(nxt, _Digits), c.cnt);
    }

    Comment("EA_POSEIDON_LOCK_V1\n", st,
            "\nกำไรรอบ: ", DoubleToString(tot, 2), " (ถือ ", DoubleToString(c.floating, 2), " + เก็บแล้ว ", DoubleToString(real, 2), ") / เป้า ", DoubleToString(Basket_Target, 2), " USC",
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
