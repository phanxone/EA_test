//+------------------------------------------------------------------+
//| EA_POSEIDON_LOCK_V2                                                   |
//| ไม้แรก 0.01 ตามสีแท่ง M15 ล่าสุด (เขียว = Buy / แดง = Sell) TP $5      |
//| ราคาสวนทุก $10 (ขั้น n):                                              |
//|   ไม้หลัก (n+1) x 0.01 + ไม้ล็อก n x 0.01 (ค้างไว้ ไม่มี TP)            |
//|   + ไม้เก็บ n x 0.01 (TP $5)                                          |
//| ราคาสวนต่ออีก $5 (ครึ่งขั้น): เปิดไม้เก็บ n x 0.01 (TP $5) อีกไม้          |
//| ราคาย่อแล้ววิ่งสวนผ่านจุดเดิมอีก: เปิดไม้เก็บจุดนั้นใหม่                     |
//| กำไรรอบ (ถือ + เก็บแล้ว) ถึงเป้า -> ปิดหมด                              |
//| ตัวอย่าง: 4300 Sell 0.01                                              |
//|   4310 Sell 0.02 + Buy 0.01 (ล็อก) + Buy 0.01 (TP 4315)               |
//|   4315 Buy 0.01 (TP 4320)                                             |
//|   4320 Sell 0.03 + Buy 0.02 (ล็อก) + Buy 0.02 (TP 4325)               |
//|   4325 Buy 0.02 (TP 4330)                                             |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "2.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 98002;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 ไม้แรก Buy ได้
input bool   Enable_Sell        = true;   // 🔴 ไม้แรก Sell ได้
input ENUM_TIMEFRAMES Entry_TF  = PERIOD_M15; // 🕯️ ดูสีแท่งล่าสุดของ TF นี้

input group "=== 2. ล็อต / ระยะ ==="
input double Start_Lot          = 0.01;   // 📦 Lot ไม้แรก
input double Lot_Add            = 0.01;   // ➕ ขั้น n: ไม้หลัก = Start + n x Add / ไม้ล็อก + ไม้เก็บ = Start + (n-1) x Add
input double Step_USD           = 10.0;   // 📏 ราคาสวนจากไม้หลักล่าสุดกี่ $ -> เปิดขั้นใหม่
input double Half_USD           = 5.0;    // 📐 ครึ่งขั้น: สวนต่ออีกกี่ $ -> เปิดไม้เก็บเพิ่ม
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด

input group "=== 3. ปิดกำไร ==="
input double First_TP_USD       = 5.0;    // 🎯 ไม้แรก (ยังไม่ถัว) TP กี่ $
input double Scalp_TP_USD       = 5.0;    // 💵 ไม้เก็บ TP กี่ $
input double Basket_Target      = 5.0;    // 💰 มีขั้นแล้ว: กำไรรอบ (ถือ + เก็บแล้ว) ถึงเท่านี้ (USC) -> ปิดหมด
input double Close_Buffer       = 1.0;    // 🧮 บวกเผื่อราคาขยับตอนปิดหลายไม้ (USC): ปิดเมื่อกำไรรอบ >= เป้า + ค่านี้
input bool   Reopen_Cross       = true;   // 🔁 ราคาย่อแล้ววิ่งสวนผ่านจุดเดิมอีก -> เปิดไม้เก็บจุดนั้นใหม่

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

#define MAXN 300
double   g_k = 1.0;
datetime g_last_tick = 0, g_wait_until = 0, g_last_bar = 0, g_last_close = 0;
double   g_mp[MAXN];          // ราคาไม้หลักแต่ละขั้น
bool     g_hasL[MAXN];        // ขั้นนี้มีไม้ล็อกไหม
bool     g_hasT[2 * MAXN + 2];// จุดเก็บนี้มีไม้เก็บเปิดอยู่ไหม (j = 2n ขั้นเต็ม / 2n+1 ครึ่งขั้น)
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
double LotLock(int n)  { return NormLot(Start_Lot + (n - 1) * Lot_Add); }

struct Cycle
{
    int      cnt, dir, n;
    double   extreme, floating;
    datetime start;
    ulong    first_id;   // เลขออเดอร์ไม้แรกของรอบ (เลขน้อยสุดที่ยังเปิดอยู่)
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
    ArrayInitialize(g_mp, 0); ArrayInitialize(g_hasL, false); ArrayInitialize(g_hasT, false);
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        c.cnt++;
        c.floating += (pos.Profit() + pos.Swap() + pos.Commission()) * g_k;
        if(c.start == 0 || pos.Time() < c.start) c.start = pos.Time();
        ulong pid = (ulong)pos.Identifier();
        if(c.first_id == 0 || pid < c.first_id) c.first_id = pid;
        string cm = pos.Comment();
        int l = CmtNum(cm, "L"); if(l >= 0 && l < MAXN) g_hasL[l] = true;
        int t = CmtNum(cm, "T"); if(t >= 0 && t < 2 * MAXN + 2) g_hasT[t] = true;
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

// กำไรที่ปิดไปแล้วของรอบนี้: นับเฉพาะไม้ที่เลขออเดอร์ >= ไม้แรกของรอบ (ไม่เอาไม้ TP ของรอบก่อนที่ปิดวินาทีเดียวกัน)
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
    Print(why);
}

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
    if(dir == 1) return trade.Buy(lot, _Symbol, 0, 0, tp_usd > 0 ? NP(ask + tp_usd) : 0, cmt);
    return trade.Sell(lot, _Symbol, 0, 0, tp_usd > 0 ? NP(bid - tp_usd) : 0, cmt);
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

// ราคาจุดเก็บ j (j = 2n ขั้นเต็ม / 2n+1 ครึ่งขั้น) วัดไปทางสวนไม้หลัก
double ScalpLevel(int j, int dir)
{
    double base = g_mp[j / 2];
    if(base <= 0) return 0;
    return base - dir * (j % 2) * Half_USD;   // ไม้หลัก Sell (dir -1): ขึ้นไป +$5 / ไม้หลัก Buy: ลงไป -$5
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
    Print("EA_POSEIDON_LOCK_V2 เริ่มทำงาน: ขั้น $", Step_USD, " ครึ่งขั้น $", Half_USD, " ไม้เก็บ TP $", Scalp_TP_USD, " เป้ารอบ ", Basket_Target);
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
    double pb = g_prev_bid, pa = g_prev_ask;
    g_prev_bid = bid; g_prev_ask = ask;
    bool spread_ok = (Max_Spread_USD <= 0 || ask - bid <= Max_Spread_USD);
    Cycle c = GetCycle();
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
            if(d != 0 && OpenOrder(d, NormLot(Start_Lot), First_TP_USD, "LOCK M0"))
                Print("🕯️ แท่งล่าสุด", (d == 1 ? "เขียว -> Buy " : "แดง -> Sell "), NormLot(Start_Lot), " TP $", First_TP_USD);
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
        int sd = -c.dir;   // ฝั่งไม้ล็อก / ไม้เก็บ

        // 💰 กำไรรอบถึงเป้า -> ปิดหมด
        if(c.n >= 1 && tot >= Basket_Target + Close_Buffer)
        {
            CloseAll(StringFormat("💰 กำไรรอบ %.2f (ถือ %.2f + เก็บแล้ว %.2f) -> ปิดทุกไม้ (ขั้น %d)", tot, c.floating, real, c.n));
            return;
        }
        if(!spread_ok) { st = "💱 Spread กว้าง รอ"; }
        else
        {
            // 🔒 ไม้ล็อกหาย (เปิดไม่ผ่าน / ถูกปิด) -> เปิดคืน
            for(int k = 1; k <= c.n && k < MAXN; k++)
                if(!g_hasL[k] && g_mp[k] > 0 && OpenOrder(sd, LotLock(k), 0, "LOCK L" + IntegerToString(k)))
                    Print("🔒 เปิดไม้ล็อกขั้น ", k, " คืน ", LotLock(k));

            // 📏 สวนจากไม้หลักล่าสุดเกิน Step -> ไม้หลัก + ไม้ล็อก + ไม้เก็บ
            bool hit = (c.dir == 1) ? (bid <= c.extreme - Step_USD) : (ask >= c.extreme + Step_USD);
            if(hit)
            {
                int nn = c.n + 1;
                if(nn < MAXN && OpenOrder(c.dir, LotMain(nn), 0, "LOCK M" + IntegerToString(nn)))
                {
                    OpenOrder(sd, LotLock(nn), 0, "LOCK L" + IntegerToString(nn));
                    OpenOrder(sd, LotLock(nn), Scalp_TP_USD, "LOCK T" + IntegerToString(2 * nn));
                    ClearMainTP();
                    Print("📏 ขั้น ", nn, ": ", (c.dir == 1 ? "Buy " : "Sell "), LotMain(nn), " + ล็อก ", LotLock(nn), " + ไม้เก็บ ", LotLock(nn), " (TP $", Scalp_TP_USD, ")");
                }
                return;
            }

            // 💵 ไม้เก็บ: ครึ่งขั้นล่าสุด + จุดเดิมที่ราคาวิ่งสวนผ่านอีกรอบ
            for(int j = 2; j <= 2 * c.n + 1 && j < 2 * MAXN + 2; j++)
            {
                if(g_hasT[j]) continue;
                double lv = ScalpLevel(j, c.dir);
                if(lv <= 0) continue;
                bool open = false;
                if(sd == 1)   // ไม้เก็บ Buy (ไม้หลัก Sell): ราคาขึ้น
                {
                    if(j == 2 * c.n + 1 && ask >= lv && ask <= lv + Half_USD / 2) open = true;
                    else if(Reopen_Cross && pa > 0 && pa < lv && ask >= lv) open = true;
                }
                else          // ไม้เก็บ Sell (ไม้หลัก Buy): ราคาลง
                {
                    if(j == 2 * c.n + 1 && bid <= lv && bid >= lv - Half_USD / 2) open = true;
                    else if(Reopen_Cross && pb > 0 && pb > lv && bid <= lv) open = true;
                }
                if(open && OpenOrder(sd, LotLock(j / 2), Scalp_TP_USD, "LOCK T" + IntegerToString(j)))
                    Print("💵 ไม้เก็บจุด ", DoubleToString(lv, _Digits), " ", (sd == 1 ? "Buy " : "Sell "), LotLock(j / 2), " TP $", Scalp_TP_USD);
            }
        }
        double nxt = (c.dir == 1) ? c.extreme - Step_USD : c.extreme + Step_USD;
        st = StringFormat("ไม้หลัก %s | ขั้น %d | ขั้นถัดไป %s | ไม้ %d", (c.dir == 1 ? "Buy" : "Sell"), c.n, DoubleToString(nxt, _Digits), c.cnt);
    }

    Comment("EA_POSEIDON_LOCK_V2\n", st,
            "\nกำไรรอบ: ", DoubleToString(tot, 2), " (ถือ ", DoubleToString(c.floating, 2), " + เก็บแล้ว ", DoubleToString(real, 2), ") / เป้า ", DoubleToString(Basket_Target + Close_Buffer, 2), " USC",
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
