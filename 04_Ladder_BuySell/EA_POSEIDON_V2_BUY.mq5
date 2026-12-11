//+------------------------------------------------------------------+
//| EA_POSEIDON_V2_BUY                                                  |
//| เปิดคู่ Buy+Sell พร้อมกัน -> ราคาวิ่งครบขั้นไปทางเดิม               |
//|   เก็บกำไรไม้ที่ได้กำไร แล้วเปิดคู่ใหม่ ล็อต x1.15 ทุกขั้น            |
//| ราคาย้อน -> ไม่เปิด รอกำไรรวมรอบถึงเป้าแล้วรวบทุกไม้                 |
//| ห่างคู่แรกของชุด 5000 จุด -> ล็อกไม้ทันที แล้วเริ่มชุดใหม่ 0.01      |
//|   ระยะชุดใหม่เริ่มที่ $6.5                                         |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "2.1"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo pos;

input group "=== 1. ทั่วไป ==="
input ulong  Magic           = 12111;  // 🔑 Magic (ชุดที่ n ใช้ Magic+n / ไม้ล็อกใช้ Magic+500+n)

input group "=== 2. ล็อต / ระยะ ==="
input double Start_Lot       = 0.01;   // 📦 ล็อตคู่แรก (Buy และ Sell)
input double Lot_Mult        = 1.15;   // ✖️ คู่ใหม่ทุกขั้น ล็อตคูณเท่านี้ (ทั้ง Buy และ Sell)
input double Max_Lot         = 5.0;    // 🛑 ล็อตสูงสุดต่อไม้
input double Step_USD        = 2.0;    // 📏 ระยะเริ่มต้น: ราคาวิ่งครบกี่ $ -> เก็บกำไร + เปิดคู่ใหม่
input double Step_Add_USD    = 0.5;    // 📏 ระยะเพิ่มขึ้นทีละกี่ $ ...
input int    Step_Every_Pts  = 1000;   // 📏 ... ทุกๆ กี่จุดที่ราคาห่างจากคู่แรกของชุด (1000 = $10) (0 = ไม่เพิ่ม)

input group "=== 2.1 ล็อกไม้ แล้วเริ่มชุดใหม่ ==="
input bool   Use_Lock        = true;   // 🔒 ราคาห่างคู่แรกของชุดถึงเกณฑ์ -> ล็อก (เปิดสวนให้ล็อตสุทธิ = 0) แล้วเริ่มชุดใหม่ 0.01
input int    Lock_At_Pts     = 5000;   // 🔒 ห่างกี่จุด (5000 = $50)
input double Lock_Step_USD   = 6.5;    // 🔒 ชุดใหม่หลังล็อก: ระยะเริ่มต้น ($) (ยังเพิ่มทีละ Step_Add_USD ตามระยะทางเหมือนเดิม)

input group "=== 3. ปิดกำไร ==="
input double Min_Take_USC    = 0.0;    // 💵 ไม้ที่กำไรเกินเท่านี้ (USC) ถึงเก็บตอนครบขั้น
input double Cycle_Target_USC = 10.0;  // 💰 กำไรรวมทั้งรอบ (เก็บแล้ว + ไม้ค้าง + ไม้ล็อก) ถึงเท่านี้ -> ปิดทุกไม้ (ต่อล็อตเริ่ม 0.01)

input group "=== 4. ตัวกัน ==="
input double Max_Spread_USD  = 0.0;    // 💱 Spread เกินกี่ $ ไม่เปิดคู่ใหม่/ไม่ล็อก (0 = ไม่เช็ค)

// สถานะรอบ (เก็บใน Global Variable กันรีสตาร์ทแล้วหาย)
datetime g_cycle_start = 0;   // เวลาเริ่มรอบ
double   g_ref = 0;           // ราคาที่เปิดคู่ล่าสุด
int      g_step = 0;          // ขั้นที่เท่าไหร่ของชุดนี้ (คู่แรก = 0)
double   g_start = 0;         // ราคาคู่แรกของชุดนี้
int      g_dir = 0;           // ทิศของชุดนี้: 1 = ขึ้น / -1 = ลง / 0 = ยังไม่รู้
int      g_leg = 0;           // ชุดที่เท่าไหร่ (0 = ชุดแรก, ล็อกแล้ว +1)

string GV(string k) { return "V2BUY_" + (string)Magic + "_" + _Symbol + "_" + k; }

void SaveState()
{
    GlobalVariableSet(GV("start"), (double)g_cycle_start);
    GlobalVariableSet(GV("ref"),   g_ref);
    GlobalVariableSet(GV("step"),  g_step);
    GlobalVariableSet(GV("dir"),   g_dir);
    GlobalVariableSet(GV("sp"),    g_start);
    GlobalVariableSet(GV("leg"),   g_leg);
}

void LoadState()
{
    if(GlobalVariableCheck(GV("start"))) g_cycle_start = (datetime)GlobalVariableGet(GV("start"));
    if(GlobalVariableCheck(GV("ref")))   g_ref   = GlobalVariableGet(GV("ref"));
    if(GlobalVariableCheck(GV("step")))  g_step  = (int)GlobalVariableGet(GV("step"));
    if(GlobalVariableCheck(GV("dir")))   g_dir   = (int)GlobalVariableGet(GV("dir"));
    if(GlobalVariableCheck(GV("sp")))    g_start = GlobalVariableGet(GV("sp"));
    if(GlobalVariableCheck(GV("leg")))   g_leg   = (int)GlobalVariableGet(GV("leg"));
}

bool IsMine(ulong m)       { return m >= Magic && m < Magic + 1000; }
ulong LegMagic()           { return Magic + (ulong)g_leg; }
ulong LockMagic()          { return Magic + 500 + (ulong)g_leg; }

// ระยะของขั้นถัดไป: ชุดแรกเริ่ม Step_USD / ชุดหลังล็อกเริ่ม Lock_Step_USD แล้วเพิ่ม Step_Add_USD ทุกๆ Step_Every_Pts จุด
double CurStep()
{
    double base = (g_leg == 0) ? Step_USD : Lock_Step_USD;
    if(Step_Every_Pts <= 0 || g_start <= 0) return base;
    double every = Step_Every_Pts * 0.01;          // จุด -> $ (1 จุด = $0.01)
    int k = (int)MathFloor(MathAbs(g_ref - g_start) / every + 1e-9);
    return base + Step_Add_USD * k;
}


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
    if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
    {
        Alert("EA นี้ต้องใช้บัญชี Hedging (เปิด Buy+Sell พร้อมกัน)");
        return INIT_FAILED;
    }
    trade.SetDeviationInPoints(50);
    if(!MQLInfoInteger(MQL_TESTER)) LoadState();
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { Comment(""); }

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

double PosPL() { return pos.Profit() + pos.Swap() + pos.Commission(); }

// กำไรที่เก็บไปแล้วในรอบนี้ (ดีลปิดของ EA นี้ ตั้งแต่เริ่มรอบ)
double RealizedThisCycle()
{
    if(g_cycle_start == 0 || !HistorySelect(g_cycle_start, TimeCurrent() + 60)) return 0;
    double s = 0;
    for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
    {
        ulong d = HistoryDealGetTicket(i);
        if(!IsMine((ulong)HistoryDealGetInteger(d, DEAL_MAGIC))) continue;
        if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
        long e = HistoryDealGetInteger(d, DEAL_ENTRY);
        if(e != DEAL_ENTRY_OUT && e != DEAL_ENTRY_INOUT && e != DEAL_ENTRY_OUT_BY) continue;
        s += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_COMMISSION);
    }
    return s;
}

void CloseAll()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && IsMine(pos.Magic()))
            trade.PositionClose(pos.Ticket());
}

// เก็บกำไรเฉพาะไม้ของ "ชุดปัจจุบัน" ที่ได้กำไร (ไม้ชุดเก่า/ไม้ล็อกไม่แตะ)
int TakeWinners(double &taken)
{
    int n = 0; taken = 0;
    double min_take = Min_Take_USC * (Start_Lot / 0.01) * UscK();
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != LegMagic()) continue;
        double pl = PosPL();
        if(pl > min_take && trade.PositionClose(pos.Ticket())) { n++; taken += pl; }
    }
    return n;
}

bool OpenPair(double lot)
{
    trade.SetExpertMagicNumber(LegMagic());
    bool b = trade.Buy(lot,  _Symbol, 0, 0, 0, StringFormat("V2B L%d Buy #%d",  g_leg, g_step));
    bool s = trade.Sell(lot, _Symbol, 0, 0, 0, StringFormat("V2B L%d Sell #%d", g_leg, g_step));
    if(!b || !s) Print("❌ เปิดคู่ไม่ครบ Buy=", b, " Sell=", s, " ", trade.ResultRetcodeDescription());
    return b || s;
}

// ล็อก: เปิดสวนให้ล็อตสุทธิทั้งหมด = 0 (แบ่งออเดอร์ถ้าเกินล็อตสูงสุดของโบรก)
bool SendLock(bool buy, double vol)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    vol = MathRound(vol / step) * step;
    trade.SetExpertMagicNumber(LockMagic());
    bool ok = true;
    while(vol >= step - 1e-9)
    {
        double v = NormalizeDouble(MathMin(vol, mx), 2);
        bool r = buy ? trade.Buy(v, _Symbol, 0, 0, 0, StringFormat("V2B Lock%d", g_leg))
                     : trade.Sell(v, _Symbol, 0, 0, 0, StringFormat("V2B Lock%d", g_leg));
        if(!r) { ok = false; Print("❌ ล็อกไม่สำเร็จ ", trade.ResultRetcodeDescription()); break; }
        vol -= v;
    }
    return ok;
}

//+------------------------------------------------------------------+
void OnTick()
{
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double mid = (bid + ask) / 2.0;
    bool spread_ok = (Max_Spread_USD <= 0) || (ask - bid) <= Max_Spread_USD;
    double scale = Start_Lot / 0.01;

    // --- สแกนไม้ ---
    int nb = 0, ns = 0, nlock = 0; double floating = 0, lb = 0, ls = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || !IsMine(pos.Magic())) continue;
        floating += PosPL();
        if(pos.Magic() >= Magic + 500) nlock++;
        if(pos.PositionType() == POSITION_TYPE_BUY) { nb++; lb += pos.Volume(); } else { ns++; ls += pos.Volume(); }
    }
    int total = nb + ns;

    // --- ไม่มีไม้: เริ่มรอบใหม่ เปิดคู่แรก ---
    if(total == 0)
    {
        if(!spread_ok) { Comment("EA_POSEIDON_V2_BUY\nSpread กว้าง รอเปิดคู่แรก"); return; }
        g_step = 0; g_dir = 0; g_leg = 0;
        g_cycle_start = TimeCurrent();
        if(OpenPair(NormLot(Start_Lot)))
        {
            g_ref = mid; g_start = mid;
            SaveState();
            Print("🟢🔴 เริ่มรอบใหม่: เปิดคู่แรก ", DoubleToString(Start_Lot, 2), " @ ", DoubleToString(mid, _Digits));
        }
        return;
    }
    if(g_ref <= 0)   { g_ref = mid;   SaveState(); }   // กันกรณีโหลดสถานะไม่ได้
    if(g_start <= 0) { g_start = mid; SaveState(); }

    // --- กำไรรวมทั้งรอบถึงเป้า -> ปิดหมด ---
    double realized = RealizedThisCycle();
    double cycle_pl = realized + floating;
    double target   = Cycle_Target_USC * scale * UscK();
    if(cycle_pl >= target)
    {
        CloseAll();
        Print("💰 กำไรรวมรอบนี้ ", DoubleToString(cycle_pl, 2), " (เก็บแล้ว ", DoubleToString(realized, 2),
              " + ไม้ค้าง ", DoubleToString(floating, 2), ") -> ปิดทั้งหมด ", total, " ไม้ จบรอบ");
        g_ref = 0; g_start = 0; g_step = 0; g_dir = 0; g_leg = 0; g_cycle_start = 0; SaveState();
        return;
    }

    // --- 🔒 ห่างคู่แรกของชุดถึงเกณฑ์ -> ล็อกทันที แล้วเริ่มชุดใหม่ 0.01 ระยะ $6.5 ---
    if(Use_Lock && Lock_At_Pts > 0 && spread_ok && MathAbs(mid - g_start) >= Lock_At_Pts * 0.01)
    {
        double net = NormalizeDouble(lb - ls, 2);      // + = Buy มากกว่า / - = Sell มากกว่า
        bool ok = true;
        if(MathAbs(net) >= 0.01) ok = SendLock(net < 0, MathAbs(net));
        if(ok)
        {
            Print("🔒 ห่างคู่แรกชุด ", g_leg, " ถึง ", Lock_At_Pts, " จุด -> ล็อก ", net < 0 ? "Buy " : "Sell ",
                  DoubleToString(MathAbs(net), 2), " (Buy ", DoubleToString(lb, 2), " / Sell ", DoubleToString(ls, 2),
                  ") ยอดรอบตอนนี้ ", DoubleToString(cycle_pl, 2));
            g_leg++; g_step = 0; g_dir = 0;
            if(OpenPair(NormLot(Start_Lot)))
            {
                g_ref = mid; g_start = mid;
                Print("🟢🔴 เริ่มชุดใหม่ (ชุด ", g_leg, ") 0.01 ระยะ $", DoubleToString(CurStep(), 2), " @ ", DoubleToString(mid, _Digits));
            }
            SaveState();
        }
        return;
    }

    // --- ราคาวิ่งครบขั้น "ไปทางเดิม" -> เก็บกำไร + เปิดคู่ใหม่ ล็อตคูณ
    //     ราคาย้อนกลับ -> ไม่เปิดอะไร รอกำไรรวมรอบถึงเป้าแล้วรวบทุกไม้ ---
    double st = CurStep();
    bool go_up   = (mid >= g_ref + st) && g_dir >= 0;
    bool go_down = (mid <= g_ref - st) && g_dir <= 0;
    if(spread_ok && (go_up || go_down))
    {
        if(g_dir == 0) g_dir = go_up ? 1 : -1;
        double taken = 0;
        int nclose = TakeWinners(taken);
        g_step++;
        double lot = NormLot(Start_Lot * MathPow(Lot_Mult, g_step));
        if(OpenPair(lot))
        {
            Print(go_up ? "⬆️" : "⬇️", " ครบ $", DoubleToString(st, 2), " เก็บกำไร ", nclose, " ไม้ (+",
                  DoubleToString(taken, 2), ") -> เปิดคู่ใหม่ ชุด ", g_leg, " ขั้น ", g_step, " ล็อต ", DoubleToString(lot, 2));
            g_ref = mid;
        }
        SaveState();
    }

    st = CurStep();
    string nxt = StringFormat("[ระยะตอนนี้ $%.2f] ", st) +
                 (g_dir == 1  ? "ขึ้นถึง " + DoubleToString(g_ref + st, _Digits) + " (ย้อนลง = รอรวบ)" :
                  g_dir == -1 ? "ลงถึง "  + DoubleToString(g_ref - st, _Digits) + " (ย้อนขึ้น = รอรวบ)" :
                  DoubleToString(g_ref + st, _Digits) + " / " + DoubleToString(g_ref - st, _Digits));
    string lk = Use_Lock ? StringFormat("ล็อกที่ %s / %s (ชุด %d, ไม้ล็อก %d)",
                                        DoubleToString(g_start + Lock_At_Pts * 0.01, _Digits),
                                        DoubleToString(g_start - Lock_At_Pts * 0.01, _Digits), g_leg, nlock) : "ล็อก: ปิด";
    Comment(StringFormat("EA_POSEIDON_V2_BUY (คู่ Buy+Sell)\nชุด %d ขั้นที่ %d | ทิศ %s | ราคาคู่ล่าสุด %s\nเปิดคู่ถัดไปเมื่อ %s\n%s\nBuy %d (%.2f) | Sell %d (%.2f)\nเก็บแล้วรอบนี้ %.2f + ไม้ค้าง %.2f = %.2f / เป้า %.2f",
                         g_leg, g_step, g_dir == 1 ? "ขึ้น" : (g_dir == -1 ? "ลง" : "-"), DoubleToString(g_ref, _Digits), nxt, lk,
                         nb, lb, ns, ls, realized, floating, cycle_pl, target));
}
//+------------------------------------------------------------------+
