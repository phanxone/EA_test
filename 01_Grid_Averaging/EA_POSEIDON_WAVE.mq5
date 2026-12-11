//+------------------------------------------------------------------+
//| EA_POSEIDON_WAVE                                                      |
//| 1) ดูเทรนด์ H4 + M15 รอราคาย่อมาแถว EMA20 M15 แล้วเข้าไม้แรก          |
//| 2) ถูกทาง: ปล่อยวิ่ง ราคาย่อ 30% ของระยะที่วิ่งไป -> ปิด แล้วเปิดสวน   |
//| 3) ผิดทาง: ถัวทุก $2 Lot x1.5                                        |
//| 4) มีตั้งแต่ 2 ไม้: ปิดทั้งชุดเมื่อกำไร = Lot รวม x 100 (0.04 -> 4)   |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 99666;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 เปิด Buy
input bool   Enable_Sell        = true;   // 🔴 เปิด Sell

input group "=== 2. ล็อต ==="
input double Initial_Lot        = 0.01;   // 📦 Lot ไม้แรก
input double Lot_Multiplier     = 1.5;    // ✖️ ตัวคูณ Lot ไม้ถัว (ไม้ที่ n = ไม้แรก x ตัวคูณ^n)
input double Max_Lot            = 5.0;    // 🛑 Lot ต่อไม้สูงสุด

input group "=== 3. ไม้แรก: เทรนด์ H4 + M15 รอย่อ ==="
input ENUM_TIMEFRAMES Big_TF    = PERIOD_H4;  // 🧭 TF ใหญ่ (แท่งปิดเหนือ EMA = ขึ้น / ใต้ = ลง)
input int    Big_EMA            = 50;     // 🧭 EMA ของ TF ใหญ่
input ENUM_TIMEFRAMES Mid_TF    = PERIOD_M15; // 🧭 TF กลาง (EMA เร็ว > ช้า = ขึ้น)
input int    Fast_EMA           = 20;     // 🧭 EMA เร็ว (จุดรอย่อ)
input int    Slow_EMA           = 50;     // 🧭 EMA ช้า
input double Zone_USD           = 1.0;    // 🎣 ราคาย่อมาใกล้ EMA เร็วไม่เกินกี่ $
input int    Touch_Bars         = 3;      // 🎣 ต้องแตะโซนภายในกี่แท่งล่าสุด (TF กลาง)
input bool   Need_Turn          = true;   // 🕯️ รอแท่ง TF เล็กกลับตัว (Buy = เขียว / Sell = แดง)
input ENUM_TIMEFRAMES Turn_TF   = PERIOD_M5;  // 🕯️ TF เล็ก

input group "=== 4. ถูกทาง: ปล่อยวิ่ง แล้วกลับทาง ==="
input bool   Use_Flip           = true;   // 🔄 ไม้เดียวกำไรวิ่งไปแล้วย่อ -> ปิด แล้วเปิดสวน
input double Min_Run_USD        = 3.0;    // 🔄 ต้องวิ่งไปทางกำไรอย่างน้อยกี่ $ ก่อนเริ่มนับย่อ
input double Flip_Retrace_Pct   = 30.0;   // 🔄 ย่อจากจุดสุดกี่ % ของระยะที่วิ่งไป -> ปิด + เปิดสวน

input group "=== 5. ผิดทาง: ถัว ==="
input double Grid_Step_USD      = 2.0;    // 📏 ราคาสวนจากไม้ล่าสุดกี่ $ -> ถัวเพิ่ม
input int    Max_Orders         = 0;      // 🛑 ถัวได้สูงสุดกี่ไม้ (0 = ไม่จำกัด)

input group "=== 6. ปิดกำไรทั้งชุด ==="
input double Target_Per_001     = 1.0;    // 💰 มีตั้งแต่ 2 ไม้: กำไรต่อ Lot 0.01 (0.04 -> 4 / 0.50 -> 50)

input group "=== 7. ตัวกัน (กันเฉพาะการเริ่มรอบใหม่) ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ใหม่ (0 = ไม่เช็ค)
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อนเริ่มรอบใหม่
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ใกล้ตลาดปิดพัก: ไม่เริ่มรอบใหม่ (ไม้ที่ถืออยู่ทำงานต่อ)
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 ก่อนปิดกี่นาที

CTrade        trade;
CPositionInfo pos;

int      h_big = INVALID_HANDLE, h_fast = INVALID_HANDLE, h_slow = INVALID_HANDLE;
datetime g_last_tick = 0, g_wait_until = 0, g_last_entry_bar = 0;
ulong    g_peak_ticket = 0;
double   g_peak = 0;
int      g_big = 0, g_mid = 0;

//+------------------------------------------------------------------+
int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    h_big  = iMA(_Symbol, Big_TF, Big_EMA,  0, MODE_EMA, PRICE_CLOSE);
    h_fast = iMA(_Symbol, Mid_TF, Fast_EMA, 0, MODE_EMA, PRICE_CLOSE);
    h_slow = iMA(_Symbol, Mid_TF, Slow_EMA, 0, MODE_EMA, PRICE_CLOSE);
    if(h_big == INVALID_HANDLE || h_fast == INVALID_HANDLE || h_slow == INVALID_HANDLE)
    { Print("❌ สร้าง EMA ไม่ได้"); return INIT_FAILED; }
    Print("EA_POSEIDON_WAVE เริ่มทำงาน: ถัวทุก $", Grid_Step_USD, " x", Lot_Multiplier, " ย่อ ", Flip_Retrace_Pct, "% -> กลับทาง");
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    IndicatorRelease(h_big); IndicatorRelease(h_fast); IndicatorRelease(h_slow);
    Comment("");
}

//+------------------------------------------------------------------+
double NormLot(double lot)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    lot = MathRound(lot / step) * step;          // ปัดแบบปกติ
    lot = MathMax(lot, mn);
    lot = MathMin(lot, MathMin(mx, Max_Lot));
    return NormalizeDouble(lot, 2);
}

// Lot ของไม้ที่ n (0 = ไม้แรก)
double LotFor(int n) { return NormLot(Initial_Lot * MathPow(Lot_Multiplier, n)); }

double EMA(int h, int shift)
{
    double b[1];
    if(CopyBuffer(h, 0, shift, 1, b) != 1) return 0;
    return b[0];
}

// ข้อมูลชุดที่ถืออยู่ (ทุกไม้ทิศเดียวกัน)
struct Basket
{
    int    n;
    int    dir;        // 1 = Buy / -1 = Sell / 0 = ไม่มี
    double lots, profit, extreme;   // extreme = ราคาไม้ที่ไกลสุด (Buy ต่ำสุด / Sell สูงสุด)
    ulong  first_ticket;
    double first_price;
};

Basket GetBasket()
{
    Basket b; b.n = 0; b.dir = 0; b.lots = 0; b.profit = 0; b.extreme = 0; b.first_ticket = 0; b.first_price = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic) continue;
        b.n++;
        b.dir = (pos.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
        b.lots += pos.Volume();
        b.profit += pos.Profit() + pos.Swap() + pos.Commission();
        double p = pos.PriceOpen();
        if(b.extreme == 0 || (b.dir == 1 ? p < b.extreme : p > b.extreme)) b.extreme = p;
        b.first_ticket = pos.Ticket(); b.first_price = p;
    }
    return b;
}

void CloseAll(string why)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic)
            trade.PositionClose(pos.Ticket());
    Print(why);
}

bool Open(int dir, double lot, string cmt)
{
    if(dir == 1)  return trade.Buy(lot, _Symbol, 0, 0, 0, cmt);
    return trade.Sell(lot, _Symbol, 0, 0, 0, cmt);
}

//+------------------------------------------------------------------+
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

// 🧭 เทรนด์ + ย่อ -> 1 = Buy / -1 = Sell / 0 = ยังไม่เข้า
int EntrySignal()
{
    double c_big = iClose(_Symbol, Big_TF, 1), e_big = EMA(h_big, 1);
    double f1 = EMA(h_fast, 1), s1 = EMA(h_slow, 1);
    if(c_big <= 0 || e_big <= 0 || f1 <= 0 || s1 <= 0) return 0;
    g_big = (c_big > e_big) ? 1 : (c_big < e_big) ? -1 : 0;
    g_mid = (f1 > s1) ? 1 : (f1 < s1) ? -1 : 0;
    if(g_big == 0 || g_big != g_mid) return 0;
    int dir = g_big;
    if(dir == 1 && !Enable_Buy)  return 0;
    if(dir == -1 && !Enable_Sell) return 0;

    // ย่อมาแตะโซน EMA เร็ว ภายใน Touch_Bars แท่งล่าสุด
    bool touched = false;
    for(int i = 1; i <= Touch_Bars && !touched; i++)
    {
        double f = EMA(h_fast, i);
        if(f <= 0) break;
        if(dir == 1  && iLow(_Symbol, Mid_TF, i)  <= f + Zone_USD) touched = true;
        if(dir == -1 && iHigh(_Symbol, Mid_TF, i) >= f - Zone_USD) touched = true;
    }
    if(!touched) return 0;

    // ราคาต้องยังไม่หลุด EMA ช้า
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), s0 = EMA(h_slow, 0);
    if(dir == 1 && bid <= s0)  return 0;
    if(dir == -1 && bid >= s0) return 0;

    // แท่ง TF เล็กกลับตัว
    if(Need_Turn)
    {
        double o = iOpen(_Symbol, Turn_TF, 1), c = iClose(_Symbol, Turn_TF, 1);
        if(dir == 1 && !(c > o))  return 0;
        if(dir == -1 && !(c < o)) return 0;
    }
    return dir;
}

//+------------------------------------------------------------------+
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
    Basket b = GetBasket();
    string state = "";

    if(algo && b.n >= 2)
    {
        // 💰 มีตั้งแต่ 2 ไม้: ปิดทั้งชุดเมื่อกำไรถึงเป้า
        double target = (b.lots / 0.01) * Target_Per_001;
        if(b.profit >= target)
        {
            CloseAll(StringFormat("💰 ปิดทั้งชุด %d ไม้ Lot %.2f กำไร %.2f (เป้า %.2f)", b.n, b.lots, b.profit, target));
            g_last_entry_bar = iTime(_Symbol, Turn_TF, 0);   // รอแท่งใหม่ก่อนเริ่มรอบถัดไป
            return;
        }
        state = StringFormat("ถัวอยู่ %d ไม้ Lot %.2f | กำไร %.2f / เป้า %.2f", b.n, b.lots, b.profit, target);
    }
    else if(algo && b.n == 1)
    {
        // 🔄 ไม้เดียว: จำจุดสุดทางกำไร ย่อ % -> ปิด แล้วเปิดสวน
        if(g_peak_ticket != b.first_ticket) { g_peak_ticket = b.first_ticket; g_peak = b.first_price; }
        double px = (b.dir == 1) ? bid : ask;
        if(b.dir == 1 ? px > g_peak : px < g_peak) g_peak = px;
        double run = (b.dir == 1) ? g_peak - b.first_price : b.first_price - g_peak;
        double back = (b.dir == 1) ? g_peak - px : px - g_peak;
        state = StringFormat("ไม้เดียว %s วิ่งไป $%.2f ย่อ $%.2f", (b.dir == 1 ? "Buy" : "Sell"), run, back);

        if(Use_Flip && run >= Min_Run_USD && back >= run * Flip_Retrace_Pct / 100.0)
        {
            int nd = -b.dir;
            CloseAll(StringFormat("🔄 วิ่งไป $%.2f ย่อ $%.2f (%.0f%%) -> ปิดกำไร %.2f", run, back, Flip_Retrace_Pct, b.profit));
            g_peak_ticket = 0;
            if((nd == 1 && Enable_Buy) || (nd == -1 && Enable_Sell))
                if(Open(nd, LotFor(0), nd == 1 ? "WAVE flip B" : "WAVE flip S"))
                    Print("🔄 เปิดสวนเป็น ", (nd == 1 ? "Buy" : "Sell"));
            return;
        }
    }

    // 📏 ผิดทาง: ถัวเพิ่ม
    if(algo && b.n >= 1 && (Max_Orders <= 0 || b.n < Max_Orders))
    {
        bool hit = (b.dir == 1) ? (ask <= b.extreme - Grid_Step_USD) : (bid >= b.extreme + Grid_Step_USD);
        if(hit)
        {
            double lot = LotFor(b.n);
            if(Open(b.dir, lot, "WAVE " + IntegerToString(b.n + 1)))
                Print("📏 ถัวไม้ที่ ", b.n + 1, " Lot ", lot, " @", DoubleToString(b.dir == 1 ? ask : bid, _Digits));
            return;
        }
    }

    // 🧭 ไม่มีไม้: รอเทรนด์ + ย่อ แล้วเข้าไม้แรก
    if(b.n == 0)
    {
        int sig = EntrySignal();
        datetime bar = iTime(_Symbol, Turn_TF, 0);
        bool waiting = (now < g_wait_until) || NearBreak();
        string tr = (g_big == 1 ? "H4 ขึ้น" : g_big == -1 ? "H4 ลง" : "H4 -") + string(" / ") + (g_mid == 1 ? "M15 ขึ้น" : g_mid == -1 ? "M15 ลง" : "M15 -");
        state = "รอเข้าไม้แรก (" + tr + ")";
        if(!algo) state = "⛔ Algo Trading ปิด";
        else if(waiting) state = "⏸️ ช่วงพัก ไม่เริ่มรอบใหม่";
        else if(!spread_ok) state = "💱 Spread กว้าง";
        else if(sig != 0 && bar != g_last_entry_bar)
        {
            if(Open(sig, LotFor(0), sig == 1 ? "WAVE B1" : "WAVE S1"))
            {
                g_last_entry_bar = bar;
                Print("🧭 เทรนด์ ", (sig == 1 ? "ขึ้น" : "ลง"), " + ย่อแล้ว -> เปิด ", (sig == 1 ? "Buy" : "Sell"));
            }
        }
    }

    Comment("EA_POSEIDON_WAVE\n", state);
}
//+------------------------------------------------------------------+
