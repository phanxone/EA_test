//+------------------------------------------------------------------+
//| EA_POSEIDON_LADDER_V2                                                    |
//| ไม่สนเทรนด์: เริ่ม Buy 0.01 + Sell 0.01                               |
//| ราคาขยับทุก $2 = 1 ขั้น / Lot เพิ่มขั้นละ 0.01                        |
//| ขั้นคู่ (0, ±2, ±4..) = เปิดทั้ง Buy + Sell                            |
//| ขั้นคี่: ราคาขึ้น = Sell / ราคาลง = Buy                                |
//| V1: เปิดเฉพาะตอนราคาหลุดกรอบ (เหนือขั้นสูงสุด / ใต้ขั้นต่ำสุด)        |
//|     ราคาย้อนกลับในกรอบที่เคยเปิดแล้ว -> ไม่เปิด                        |
//| กำไรรวมถึง 10 -> ปิดทุกไม้ แล้วเริ่มใหม่                              |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 99999;  // 🔑 รหัสออเดอร์

input group "=== 2. ขั้นบันได ==="
input double Step_USD           = 2.0;    // 📏 ราคาขยับกี่ $ = 1 ขั้น
input double Start_Lot          = 0.01;   // 📦 Lot ไม้แรก (Buy + Sell)
input double Lot_Add            = 0.01;   // ➕ Lot เพิ่มขั้นละเท่านี้ (ใช้เมื่อ Lot_Multiplier <= 1)
input double Lot_Multiplier     = 1.5;    // ✖️ ตัวคูณ Lot ทุกขั้น (0.01, 0.02, 0.02, 0.03, 0.05, 0.08..) / 1.0 = ใช้ Lot_Add แทน
input int    Pair_Every         = 2;      // 🔀 ทุกกี่ขั้นเปิดทั้ง Buy + Sell (2 = ขั้นคู่)
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด

input group "=== 3. ปิดกำไร ==="
input double Target_Profit      = 300.0;  // 💰 กำไรรวมถึงเท่านี้ (USC) -> เริ่ม SL ตาม
input double Close_At_Profit    = 500.0;  // 💰 กำไรรวมถึงเท่านี้ -> ปิดทุกไม้ทันที (0 = ไม่ใช้)
input bool   Use_Net_Target     = true;   // 📦 เป้าโตตามล็อตสุทธิ |Buy - Sell| (ไม่ต่ำกว่าเป้าขั้นต่ำ)
input double Net_Per_001        = 1.0;    // 📦 กำไรต่อล็อตสุทธิ 0.01 (สุทธิ 0.05 -> 5 / 0.30 -> 30)
input bool   Use_Trail          = true;   // 🏃 ถึงเป้าแล้วยังไม่ปิด ตั้ง SL ตามกำไรรวม
input double Trail_Pct          = 30.0;   // 🏃 กำไรรวมย่อจากจุดสูงสุดกี่ % -> ปิดหมด (สูงสุด 100 -> SL 70)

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
        { c++; profit += pos.Profit() + pos.Swap() + pos.Commission(); }
    return c;
}

// 📦 V2: เป้ากำไร = ล็อตสุทธิ |Buy - Sell| x Net_Per_001 (ไม่ต่ำกว่า Target_Profit)
double NetLots()
{
    double b = 0, s = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
        { if(pos.PositionType() == POSITION_TYPE_BUY) b += pos.Volume(); else s += pos.Volume(); }
    return MathAbs(b - s);
}

double CurTarget()
{
    if(!Use_Net_Target) return Target_Profit;
    return MathMax(Target_Profit, NetLots() / 0.01 * Net_Per_001);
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
    g_level = 0; g_n = 0; g_level_price = 0; g_max = 0; g_min = 0; g_start = 0;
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
    Recover();
    Print("EA_POSEIDON_LADDER_V2 เริ่มทำงาน: ขั้นละ $", Step_USD, " Lot x", Lot_Multiplier, " เริ่ม SL ตามที่ ", Target_Profit, " ปิดที่ ", Close_At_Profit, " SL ตาม ", Trail_Pct, "%");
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

    if(!algo) st = "⛔ Algo Trading ปิด";
    else if(cnt > 0 && Close_At_Profit > 0 && pl >= Close_At_Profit)
    {
        Print("💰 กำไรรวมถึง ", DoubleToString(Close_At_Profit, 2), " -> ปิดทันที");
        CloseAll(pl); g_peak = 0; return;
    }
    else if(cnt > 0 && !Use_Trail && pl >= CurTarget()) { CloseAll(pl); return; }
    else if(cnt > 0 && Use_Trail && (g_peak > 0 || pl >= CurTarget()))
    {
        // 🏃 SL ตามกำไรรวม: ถึงเป้าแล้วจำจุดสูงสุด ย่อเกิน Trail_Pct % -> ปิดหมด
        if(pl > g_peak) g_peak = pl;
        double sl = g_peak * (1.0 - Trail_Pct / 100.0);
        if(pl <= sl)
        {
            Print("🏃 กำไรสูงสุด ", DoubleToString(g_peak, 2), " ย่อถึง SL ", DoubleToString(sl, 2));
            CloseAll(pl); g_peak = 0; return;
        }
        st = StringFormat("🏃 SL ตาม: สูงสุด %.2f | SL %.2f | ไม้ %d", g_peak, sl, cnt);
    }
    else if(cnt == 0)
    {
        // เริ่มรอบใหม่
        g_level = 0; g_n = 0; g_max = 0; g_min = 0; g_start = 0; g_peak = 0;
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
            }
        }
        st = StringFormat("กรอบขั้น %d ถึง %d | ขึ้นถึง %s เปิดต่อ / ลงถึง %s เปิดต่อ | ไม้ %d | Lot ล่าสุด %.2f",
                          g_min, g_max, DoubleToString(up_px, _Digits), DoubleToString(dn_px, _Digits), cnt, LotN(g_n));
    }

    Comment("EA_POSEIDON_LADDER_V2\n", st, "\nกำไรรวม: ", DoubleToString(pl, 2), " / เป้า ", DoubleToString(CurTarget(), 2), "  (ล็อตสุทธิ ", DoubleToString(NetLots(), 2), ")");
}
//+------------------------------------------------------------------+
