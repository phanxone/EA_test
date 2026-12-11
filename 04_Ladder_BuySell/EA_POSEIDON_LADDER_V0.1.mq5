//+------------------------------------------------------------------+
//| EA_POSEIDON_LADDER_V0.1                                                    |
//| ไม่สนเทรนด์: เริ่ม Buy 0.01 + Sell 0.01                               |
//| ราคาหลุดกรอบเดิมทุก $2 -> เปิดคู่ Buy + Sell Lot +0.01                 |
//| ขั้นคู่: ปิดเก็บกำไรไม้ตามทางของขั้นก่อน (ขึ้น = Buy / ลง = Sell)      |
//| ราคาย้อนกลับในกรอบที่เคยเปิดแล้ว -> ไม่เปิด                            |
//| กำไรรอบ (ไม้ที่ถือ + ไม้ที่ปิดไปแล้ว) ถึง 10 -> ปิดทุกไม้ เริ่มใหม่      |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 99000;  // 🔑 รหัสออเดอร์

input group "=== 2. ขั้นบันได ==="
input double Step_USD           = 3.0;    // 📏 ราคาขยับกี่ $ = 1 ขั้น
input double Start_Lot          = 0.01;   // 📦 Lot ไม้แรก (Buy + Sell)
input double Lot_Add            = 0.01;   // ➕ Lot เพิ่มขั้นละเท่านี้ (ใช้เมื่อ Lot_Multiplier <= 1)
input double Lot_Multiplier     = 1.1;    // ✖️ ตัวคูณ Lot ทุกขั้น (0.01 x1.1^n ปัดเศษ) / 1.0 = ใช้ Lot_Add แทน
input int    Pair_Every         = 1;      // 🔀 ทุกกี่ขั้นเปิดทั้ง Buy + Sell (1 = ทุกขั้น)
input bool   Use_Take_Partial   = true;   // ✂️ ขั้นคู่: ปิดเก็บกำไรไม้ตามทางของขั้นก่อน (ขึ้น = Buy / ลง = Sell)
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด

input group "=== 3. ปิดกำไร ==="
input double Target_Profit      = 10.0;   // 💰 กำไรรวมทุกไม้ถึงเท่านี้ (USC) -> เริ่ม SL ตาม (หรือปิดเลยถ้าไม่ใช้ SL ตาม)
input bool   Use_Trail          = false;  // 🏃 ถึงเป้าแล้วยังไม่ปิด ตั้ง SL ตามกำไรรวม
input double Trail_Back         = 3.0;    // 🏃 กำไรรวมย่อจากจุดสูงสุดกี่ USC -> ปิดหมด (เป้า 10 -> SL 7 / สูงสุด 20 -> SL 17)

input group "=== 3.1 จำลองพอร์ต USC ใน Strategy Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 เทสบน Tester ที่เงินฝากเป็น USD: นับ $1 = 100 USC (ฝาก 10 USD = พอร์ต 1,000 USC) / ไม่มีผลตอนเทรดจริง

input group "=== 4. ตัวกัน (กันเฉพาะการเริ่มรอบใหม่) ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนเริ่มรอบใหม่
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เริ่มรอบใหม่
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 ก่อนปิดกี่นาที

CTrade        trade;
CPositionInfo pos;

int      g_level = 0;       // ขั้นล่าสุดที่เปิด
int      g_n = 0;           // ลำดับ Lot ล่าสุด (1 = 0.01)
double   g_level_price = 0; // (ไม่ใช้ใน V1)
int      g_max = 0, g_min = 0;   // V1: ขั้นสูงสุด/ต่ำสุดที่เคยเปิด
double   g_start = 0;            // V1: ราคาจุดเริ่ม (ขั้น 0)
double   g_peak = 0;             // V1: กำไรรวมสูงสุด (SL ตาม) 0 = ยังไม่ถึงเป้า
double   g_realized = 0;         // V3: กำไรที่ปิดไปแล้วในรอบนี้
double   g_k = 1.0;              // ตัวคูณเงิน -> USC (Tester เงินฝาก USD = 100)
datetime g_last_tick = 0, g_wait_until = 0;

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

double LotN(int n)
{
    if(Lot_Multiplier > 1.0) return NormLot(Start_Lot * MathPow(Lot_Multiplier, n - 1));
    return NormLot(Start_Lot + (n - 1) * Lot_Add);
}

bool IsPair(int level) { return Pair_Every > 0 && (level % Pair_Every) == 0; }

string Cmt(int level, int n) { return "LAD k=" + IntegerToString(level) + " n=" + IntegerToString(n); }

// อ่านค่าจากคอมเมนต์ "LAD k=.. n=.."
bool ParseCmt(string c, int &level, int &n)
{
    int a = StringFind(c, "k="), b = StringFind(c, " n=");
    if(a < 0 || b < 0) return false;
    level = (int)StringToInteger(StringSubstr(c, a + 2, b - a - 2));
    n     = (int)StringToInteger(StringSubstr(c, b + 3));
    return n > 0;
}

int CountMine(double &profit)
{
    int c = 0; profit = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
        { c++; profit += (pos.Profit() + pos.Swap() + pos.Commission()) * g_k; }
    return c;
}

// รีสตาร์ท EA: กู้ขั้นล่าสุดจากไม้ที่เปิดล่าสุด
void Recover()
{
    g_n = 0; g_max = 0; g_min = 0; g_start = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
        {
            int k, n;
            if(!ParseCmt(pos.Comment(), k, n)) continue;
            if(n > g_n) { g_n = n; g_level = k; }
            if(k > g_max) g_max = k;
            if(k < g_min) g_min = k;
            if(k == 0 && g_start == 0) g_start = pos.PriceOpen();
        }
    if(g_n > 0) Print("♻️ กู้สถานะ: ขั้น ", g_min, " ถึง ", g_max, " Lot ล่าสุด ", LotN(g_n));
}

void CloseAll(double pl)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            trade.PositionClose(pos.Ticket());
    Print("💰 กำไรรวม ", DoubleToString(pl, 2), " -> ปิดทุกไม้ (ขั้นสุดท้าย ", g_level, " Lot ล่าสุด ", LotN(g_n), ")");
    g_level = 0; g_n = 0; g_level_price = 0; g_max = 0; g_min = 0; g_start = 0; g_realized = 0;
}

// ✂️ V3: ปิดเก็บกำไรไม้ฝั่ง t ที่เปิดไว้ที่ขั้น level
void TakePartial(int level, ENUM_POSITION_TYPE t)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic || pos.PositionType() != t) continue;
        int k, n;
        if(!ParseCmt(pos.Comment(), k, n) || k != level) continue;
        double p = (pos.Profit() + pos.Swap() + pos.Commission()) * g_k;
        if(p <= 0) continue;   // ปิดเฉพาะตอนกำไร
        ulong tk = pos.Ticket(); double v = pos.Volume();
        if(trade.PositionClose(tk))
        {
            g_realized += p;
            Print("✂️ ปิดเก็บกำไร ", (t == POSITION_TYPE_BUY ? "Buy " : "Sell "), v, " (ขั้น ", level, ") +", DoubleToString(p, 2),
                  " | กำไรเก็บแล้วรอบนี้ ", DoubleToString(g_realized, 2));
        }
    }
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

// เปิดไม้ของขั้นนั้น: ขั้นคู่ = Buy + Sell / ขั้นคี่ = ตาม dir (1 = ขึ้น -> Sell, -1 = ลง -> Buy)
bool OpenStep(int level, int n, int dir)
{
    double lot = LotN(n);
    string c = Cmt(level, n);
    bool ok = true;
    if(IsPair(level))
    {
        ok = trade.Buy(lot, _Symbol, 0, 0, 0, c) && ok;
        ok = trade.Sell(lot, _Symbol, 0, 0, 0, c) && ok;
        Print("🔀 ขั้น ", level, " เปิด Buy + Sell ", lot);
    }
    else if(dir == 1)
    {
        ok = trade.Sell(lot, _Symbol, 0, 0, 0, c);
        Print("⬆️ ขั้น ", level, " ราคาขึ้น -> Sell ", lot);
    }
    else
    {
        ok = trade.Buy(lot, _Symbol, 0, 0, 0, c);
        Print("⬇️ ขั้น ", level, " ราคาลง -> Buy ", lot);
    }
    return ok;
}

//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    // 🧪 Tester + เงินฝาก USD -> นับเงินเป็น USC (x100) ให้เป้า/SL ตรงกับพอร์ตเซนต์จริง
    string cur = AccountInfoString(ACCOUNT_CURRENCY);
    g_k = 1.0;
    if(Tester_As_USC && MQLInfoInteger(MQL_TESTER) && cur != "USC" && StringFind(cur, "US") == 0)
    {
        g_k = 100.0;
        Print("🧪 Tester เงินฝาก ", cur, " -> นับเป็น USC (x100) | ทุน ", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE) * 100, 0), " USC");
    }
    Recover();
    Print("EA_POSEIDON_LADDER_V0.1 เริ่มทำงาน: ขั้นละ $", Step_USD, " Lot x", Lot_Multiplier, " ปิดที่กำไร ", Target_Profit);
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
    double pl;
    int cnt = CountMine(pl);
    string st;

    double tot = pl + g_realized;   // V3: กำไรรอบ = ไม้ที่ถือ + ไม้ที่ปิดเก็บไปแล้ว
    if(!algo) st = "⛔ Algo Trading ปิด";
    else if(cnt > 0 && !Use_Trail && tot >= Target_Profit) { CloseAll(tot); return; }
    else if(cnt > 0 && Use_Trail && (g_peak > 0 || tot >= Target_Profit))
    {
        // 🏃 SL ตามกำไรรวม: ถึงเป้าแล้วจำจุดสูงสุด ย่อเกิน Trail_Back -> ปิดหมด
        if(tot > g_peak) g_peak = tot;
        double sl = g_peak - Trail_Back;
        if(tot <= sl)
        {
            Print("🏃 กำไรสูงสุด ", DoubleToString(g_peak, 2), " ย่อถึง SL ", DoubleToString(sl, 2));
            CloseAll(tot); g_peak = 0; return;
        }
        st = StringFormat("🏃 SL ตาม: สูงสุด %.2f | SL %.2f | ไม้ %d", g_peak, sl, cnt);
    }
    else if(cnt == 0)
    {
        // เริ่มรอบใหม่
        g_level = 0; g_n = 0; g_max = 0; g_min = 0; g_start = 0; g_peak = 0; g_realized = 0;
        if(now < g_wait_until || NearBreak()) st = "⏸️ ช่วงพัก ไม่เริ่มรอบใหม่";
        else if(!spread_ok) st = "💱 Spread กว้าง";
        else if(OpenStep(0, 1, 0)) { g_n = 1; g_start = bid; st = "เริ่มรอบ"; }
        else st = "❌ เปิดไม้แรกไม่ผ่าน";
    }
    else
    {
        if(g_n == 0 || g_start == 0) { Recover(); if(g_n == 0) g_n = 1; if(g_start == 0) g_start = bid; }
        // V1: เปิดเฉพาะตอนราคาหลุดกรอบที่เคยเปิด (สูงกว่าขั้นสูงสุด / ต่ำกว่าขั้นต่ำสุด)
        double up_px = g_start + (g_max + 1) * Step_USD;
        double dn_px = g_start + (g_min - 1) * Step_USD;
        int dir = 0;
        if(bid >= up_px) dir = 1;
        else if(bid <= dn_px) dir = -1;
        if(dir != 0 && spread_ok)
        {
            int nl = (dir == 1) ? g_max + 1 : g_min - 1, nn = g_n + 1;
            bool ok = OpenStep(nl, nn, dir);
            if(ok || IsPair(nl))   // ขั้นคู่: ไปขั้นถัดไปเลย กันเปิดซ้ำฝั่งที่ผ่านแล้ว
            {
                g_level = nl; g_n = nn;
                if(dir == 1) g_max = nl; else g_min = nl;
                // ✂️ ขั้นคู่: ปิดเก็บกำไรไม้ตามทางของขั้นก่อน (ขึ้น = Buy ขั้นก่อน / ลง = Sell ขั้นก่อน)
                if(Use_Take_Partial && nl != 0 && (nl % 2) == 0)
                    TakePartial(nl - dir, dir == 1 ? POSITION_TYPE_BUY : POSITION_TYPE_SELL);
            }
        }
        st = StringFormat("กรอบขั้น %d ถึง %d | ขึ้นถึง %s เปิดต่อ / ลงถึง %s เปิดต่อ | ไม้ %d | Lot ล่าสุด %.2f",
                          g_min, g_max, DoubleToString(up_px, _Digits), DoubleToString(dn_px, _Digits), cnt, LotN(g_n));
    }

    Comment("EA_POSEIDON_LADDER_V0.1\n", st, "\nกำไรรอบ: ", DoubleToString(tot, 2), " (ถืออยู่ ", DoubleToString(pl, 2), " + เก็บแล้ว ", DoubleToString(g_realized, 2), ") / เป้า ", DoubleToString(Target_Profit, 2), " USC",
            (g_k != 1.0 ? "\n🧪 Tester: นับเงินเป็น USC (Equity " + DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY) * g_k, 0) + " USC)" : ""));
}
//+------------------------------------------------------------------+
