//+------------------------------------------------------------------+
//| EA_POSEIDON_TRIPLE                                                  |
//| ไม้แรก: CCI / RSI / EMA ผ่าน 2 ใน 3 (M5)                          |
//| แก้ไม้ 2 ชั้น: ชั้น 1 ถัวถี่ (x1.2) / ชั้น 2 ถัวห่าง (x1.5) + รอสัญญาณ  |
//| Buy / Sell แยกตะกร้า ปิดเมื่อกำไรถึงเป้า + ตามกำไร                    |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ทั่วไป ==="
input ulong  Magic              = 96666;  // 🔑 รหัสออเดอร์
input bool   Enable_Buy         = true;   // 🟢 อนุญาต Buy
input bool   Enable_Sell        = true;   // 🔴 อนุญาต Sell
input double Start_Lot          = 0.01;   // 📦 ล็อตไม้แรก

input group "=== 2. สัญญาณ 2 ใน 3 (ไม้แรก) ==="
input ENUM_TIMEFRAMES Signal_TF = PERIOD_M5; // 🕒 TF สัญญาณ
input int    Need_Count         = 2;      // ✅ ต้องผ่านกี่ข้อจาก 3 ข้อ
input int    CCI_Period         = 14;     // 📊 CCI
input double CCI_Level          = 100;    // 📊 CCI ตัดกลับจาก ±เท่านี้
input int    RSI_Period         = 14;     // 📊 RSI
input double RSI_Low            = 30;     // 📊 RSI ตัดขึ้นจากใต้ค่านี้ = Buy
input double RSI_High           = 70;     // 📊 RSI ตัดลงจากเหนือค่านี้ = Sell
input int    EMA_Period         = 50;     // 📈 EMA เทรนด์ (ราคาเหนือ = Buy / ใต้ = Sell)

input group "=== 3. แก้ไม้ชั้น 1 (ถัวถี่) ==="
input int    L1_Max_Orders      = 5;      // 🧱 ชั้น 1 สูงสุดกี่ไม้ (รวมไม้แรก)
input double L1_Step_USD        = 2.0;    // 📏 ราคาสวนทุกกี่ $ เปิดไม้แก้
input double L1_Mult            = 1.2;    // ✖️ คูณล็อต

input group "=== 4. แก้ไม้ชั้น 2 (ถัวห่าง + รอสัญญาณ) ==="
input double L2_Step_USD        = 5.0;    // 📏 ราคาสวนทุกกี่ $ จากไม้ล่าสุด
input double L2_Mult            = 1.5;    // ✖️ คูณล็อต
input bool   L2_Need_Signal     = true;   // ✅ ต้องมีสัญญาณกลับตัว (2 ใน 3) ก่อนแก้ไม้ชั้น 2
input int    L2_Max_Orders      = 5;      // 🧱 ชั้น 2 สูงสุดกี่ไม้ (0 = ไม่จำกัด)

input group "=== 5. ปิดกำไร (แยก Buy / Sell) ==="
input double Close_USD          = 10.0;   // 💰 กำไรตะกร้าถึงเท่านี้ (USC) -> เริ่มตามกำไร
input double Close_Buffer_USD   = 2.0;    // 🛡️ ตัวเผื่อ กันปิดได้ต่ำกว่าเป้า
input double Trail_Pct          = 30.0;   // 📈 ปิดเมื่อกำไรย่อจากจุดสูงสุดกี่ %

input group "=== 6. ตัวกัน ==="
input double Max_Spread_USD     = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้
input bool   Use_Open_Wait      = true;   // ⏸️ ตลาดเพิ่งเปิด รอก่อน
input int    Open_Gap_Min       = 30;     // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิด
input int    Open_Wait_Min      = 60;     // ⏸️ รอกี่นาที
input bool   Use_Break_Guard    = true;   // 🌙 ก่อนตลาดปิดพัก: ไม่เริ่มรอบใหม่
input int    Break_Hour_Server  = 23;     // 🌙 ตลาดปิดพักกี่โมง (เวลาเซิร์ฟเวอร์)
input int    Break_Before_Min   = 30;     // 🌙 หยุดเริ่มรอบใหม่ก่อนปิดกี่นาที
input bool   Use_News_Filter    = true;   // 📰 หลบข่าวแรง (ไม่ทำงานใน Strategy Tester)
input string News_Currency      = "USD";  // 📰 สกุลเงินข่าว
input int    News_Before_Min    = 30;     // 📰 ก่อนข่าวกี่นาที ไม่เปิดไม้ใหม่
input int    News_After_Min     = 30;     // 📰 หลังข่าวกี่นาที ไม่เปิดไม้ใหม่

CTrade        trade;
CPositionInfo pos;
int      hCCI = INVALID_HANDLE, hRSI = INVALID_HANDLE, hEMA = INVALID_HANDLE;
datetime g_last_tick = 0, g_wait_until = 0, g_news_check = 0;
bool     g_news_block = false;
string   g_news_text = "";
double   g_peak_b = 0, g_peak_s = 0;
datetime g_bar_b = 0, g_bar_s = 0;
int      g_sig_b = 0, g_sig_s = 0;

int OnInit()
{
    trade.SetExpertMagicNumber(Magic);
    trade.SetDeviationInPoints(50);
    hCCI = iCCI(_Symbol, Signal_TF, CCI_Period, PRICE_TYPICAL);
    hRSI = iRSI(_Symbol, Signal_TF, RSI_Period, PRICE_CLOSE);
    hEMA = iMA(_Symbol, Signal_TF, EMA_Period, 0, MODE_EMA, PRICE_CLOSE);
    if(hCCI == INVALID_HANDLE || hRSI == INVALID_HANDLE || hEMA == INVALID_HANDLE) return INIT_FAILED;
    return INIT_SUCCEEDED;
}
void OnDeinit(const int reason) { Comment(""); }

double Buf(int h, int shift) { double v[1]; return (CopyBuffer(h, 0, shift, 1, v) == 1) ? v[0] : EMPTY_VALUE; }

double NormLot(double lot)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP); if(step <= 0) step = 0.01;
    lot = MathRound(lot / step) * step;
    lot = MathMax(lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
    lot = MathMin(lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
    return NormalizeDouble(lot, 2);
}

// นับสัญญาณ 2 ใน 3 จากแท่งที่ปิดแล้ว: dir = 1 Buy / -1 Sell -> คืนจำนวนข้อที่ผ่าน
int SignalCount(int dir)
{
    double c1 = Buf(hCCI, 1), c2 = Buf(hCCI, 2);
    double r1 = Buf(hRSI, 1), r2 = Buf(hRSI, 2);
    double e1 = Buf(hEMA, 1), cl = iClose(_Symbol, Signal_TF, 1);
    if(c1 == EMPTY_VALUE || r1 == EMPTY_VALUE || e1 == EMPTY_VALUE || cl <= 0) return 0;
    int n = 0;
    if(dir > 0)
    {
        if(c2 < -CCI_Level && c1 >= -CCI_Level) n++;   // CCI ตัดขึ้นจากโซนขายมาก
        if(r2 < RSI_Low && r1 >= RSI_Low) n++;         // RSI ตัดขึ้นจากโซนขายมาก
        if(cl > e1) n++;                               // อยู่เหนือ EMA
    }
    else
    {
        if(c2 > CCI_Level && c1 <= CCI_Level) n++;
        if(r2 > RSI_High && r1 <= RSI_High) n++;
        if(cl < e1) n++;
    }
    return n;
}

// สรุปตะกร้าฝั่งเดียว
int Side(ENUM_POSITION_TYPE t, double &last_price, double &last_lot, double &profit)
{
    int n = 0; last_price = 0; last_lot = 0; profit = 0; datetime newest = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || pos.Symbol() != _Symbol || pos.Magic() != Magic || pos.PositionType() != t) continue;
        n++; profit += pos.Profit() + pos.Swap();
        if(pos.Time() >= newest) { newest = pos.Time(); last_price = pos.PriceOpen(); last_lot = pos.Volume(); }
    }
    return n;
}

void CloseSide(ENUM_POSITION_TYPE t)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == Magic && pos.PositionType() == t)
            trade.PositionClose(pos.Ticket());
}

bool NearBreak()
{
    if(!Use_Break_Guard) return false;
    MqlDateTime t; TimeToStruct(TimeCurrent(), t);
    int sec = t.hour * 3600 + t.min * 60 + t.sec, brk = Break_Hour_Server * 3600;
    return (sec >= brk - Break_Before_Min * 60 && sec < brk);
}

// 📰 ข่าวแรง (สำคัญมาก) ของสกุลเงินที่เลือก ภายในช่วงเวลา
void NewsUpdate()
{
    g_news_block = false; g_news_text = "";
    if(!Use_News_Filter || MQLInfoInteger(MQL_TESTER)) return;
    datetime now = TimeCurrent();
    MqlCalendarValue vals[];
    if(CalendarValueHistory(vals, now - News_After_Min * 60, now + News_Before_Min * 60, NULL, News_Currency) <= 0) return;
    for(int i = 0; i < ArraySize(vals); i++)
    {
        MqlCalendarEvent ev;
        if(!CalendarEventById(vals[i].event_id, ev)) continue;
        if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
        g_news_block = true; g_news_text = ev.name;
        return;
    }
}

// จัดการฝั่งเดียว: ปิดกำไร / ไม้แรก / แก้ไม้ 2 ชั้น
void ManageSide(int dir, bool can_open, bool can_first)
{
    ENUM_POSITION_TYPE t = (dir > 0) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
    double last_price, last_lot, profit;
    int n = Side(t, last_price, last_lot, profit);
    double peak = (dir > 0) ? g_peak_b : g_peak_s;

    // 💰 ปิดตะกร้า
    if(n > 0)
    {
        double fl = Close_USD + Close_Buffer_USD;
        if(profit >= fl && profit > peak) peak = profit;
        if(peak >= fl && (Trail_Pct <= 0 || profit <= MathMax(fl, peak * (1.0 - Trail_Pct / 100.0))))
        {
            CloseSide(t);
            Print("💰 ปิดตะกร้า ", (dir > 0 ? "Buy " : "Sell "), n, " ไม้ กำไร ", DoubleToString(profit, 2), " (สูงสุด ", DoubleToString(peak, 2), ")");
            peak = 0; n = 0;
        }
    }
    else peak = 0;
    if(dir > 0) g_peak_b = peak; else g_peak_s = peak;
    if(n > 0 && peak > 0) return;   // กำลังตามกำไรอยู่ ไม่เปิดเพิ่ม

    if((dir > 0 && !Enable_Buy) || (dir < 0 && !Enable_Sell) || !can_open) return;
    int sig = SignalCount(dir);
    if(dir > 0) g_sig_b = sig; else g_sig_s = sig;
    datetime bar = iTime(_Symbol, Signal_TF, 0);
    datetime last_bar = (dir > 0) ? g_bar_b : g_bar_s;
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double px = (dir > 0) ? ask : bid;

    if(n == 0)
    {
        if(!can_first || sig < Need_Count || bar == last_bar) return;
        bool ok = (dir > 0) ? trade.Buy(NormLot(Start_Lot), _Symbol, 0, 0, 0, "TRI #1")
                            : trade.Sell(NormLot(Start_Lot), _Symbol, 0, 0, 0, "TRI #1");
        if(ok) { if(dir > 0) g_bar_b = bar; else g_bar_s = bar; Print("✅ ไม้แรก ", (dir > 0 ? "Buy" : "Sell"), " สัญญาณ ", sig, "/3"); }
        return;
    }

    double against = (dir > 0) ? (last_price - px) : (px - last_price);   // ราคาสวนจากไม้ล่าสุดกี่ $
    if(n < L1_Max_Orders)
    {
        // 🧱 ชั้น 1: ถัวถี่
        if(against >= L1_Step_USD)
        {
            double lot = NormLot(Start_Lot * MathPow(L1_Mult, n));   // ไม้ที่ n+1: 0.01 x1.2^n
            if((dir > 0) ? trade.Buy(lot, _Symbol, 0, 0, 0, "TRI L1 #" + IntegerToString(n + 1))
                         : trade.Sell(lot, _Symbol, 0, 0, 0, "TRI L1 #" + IntegerToString(n + 1)))
                Print("🧱 ชั้น 1 ไม้ที่ ", n + 1, " ล็อต ", DoubleToString(lot, 2));
        }
        return;
    }
    // 🧱 ชั้น 2: ถัวห่าง + (รอสัญญาณกลับตัว)
    if(L2_Max_Orders > 0 && n >= L1_Max_Orders + L2_Max_Orders) return;
    if(against < L2_Step_USD) return;
    if(L2_Need_Signal && (sig < Need_Count || bar == last_bar)) return;
    double base1 = Start_Lot * MathPow(L1_Mult, L1_Max_Orders - 1);              // ล็อตไม้สุดท้ายของชั้น 1 (ไม่ปัด)
    double lot2 = NormLot(base1 * MathPow(L2_Mult, n - L1_Max_Orders + 1));       // ชั้น 2: x1.5 ต่อไม้
    if((dir > 0) ? trade.Buy(lot2, _Symbol, 0, 0, 0, "TRI L2 #" + IntegerToString(n + 1))
                 : trade.Sell(lot2, _Symbol, 0, 0, 0, "TRI L2 #" + IntegerToString(n + 1)))
    {
        if(dir > 0) g_bar_b = bar; else g_bar_s = bar;
        Print("🧱 ชั้น 2 ไม้ที่ ", n + 1, " ล็อต ", DoubleToString(lot2, 2), " สัญญาณ ", sig, "/3");
    }
}

void OnTick()
{
    datetime now = TimeCurrent();
    bool open_block = false;
    if(Use_Open_Wait)
    {
        datetime last = (g_last_tick > 0) ? g_last_tick : iTime(_Symbol, PERIOD_M1, 1);
        if(last > 0 && now - last >= Open_Gap_Min * 60) { g_wait_until = now + Open_Wait_Min * 60; Print("⏸️ ตลาดเพิ่งเปิด -> รอ ", Open_Wait_Min, " นาที"); }
        g_last_tick = now;
        open_block = (now < g_wait_until);
    }
    if(now - g_news_check >= 60) { g_news_check = now; NewsUpdate(); }

    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    bool spread_ok = (Max_Spread_USD <= 0 || ask - bid <= Max_Spread_USD);
    bool can_open  = spread_ok && !open_block && !g_news_block;
    bool can_first = can_open && !NearBreak();

    ManageSide(1, can_open, can_first);
    ManageSide(-1, can_open, can_first);

    double lp, ll, pb, ps;
    int nb = Side(POSITION_TYPE_BUY, lp, ll, pb), ns = Side(POSITION_TYPE_SELL, lp, ll, ps);
    string st = open_block ? "⏸️ รอตลาดเปิด" : (g_news_block ? "📰 ข่าว: " + g_news_text : (spread_ok ? "TRADING" : "Spread กว้าง"));
    Comment(StringFormat("EA_POSEIDON_TRIPLE  %s\nสัญญาณ Buy %d/3   Sell %d/3 (ต้อง %d)\nBuy: %d ไม้  กำไร %.2f\nSell: %d ไม้  กำไร %.2f\nเป้า %.0f (+%.0f) ตามกำไร %.0f%%",
            st, g_sig_b, g_sig_s, Need_Count, nb, pb, ns, ps, Close_USD, Close_Buffer_USD, Trail_Pct));
}
//+------------------------------------------------------------------+
