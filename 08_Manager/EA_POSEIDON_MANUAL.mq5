//+------------------------------------------------------------------+
//| EA_POSEIDON_MANUAL                                                    |
//| EA ไม่เปิดไม้เอง - รอเราเปิดไม้มือก่อน แล้วคุมให้                       |
//| ตัวอย่าง เล่น 100 USC:                                               |
//|  SL = ขาดทุน 100 USC (ติดลบถึง 100 = ตัดทิ้ง)                         |
//|  TP = กำไร 200 USC (2 เท่า)                                          |
//|  กำไรถึง 82 -> SL ล็อก 80 / ถึง 102 -> SL ล็อก 100 (ตั้งขั้นได้)        |
//| คำนวณราคา SL/TP จากล็อตของแต่ละไม้ และตั้งที่ไม้จริง (อยู่บนเซิร์ฟเวอร์)  |
//+------------------------------------------------------------------+
#property copyright "POSEIDON"
#property version   "1.0"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

input group "=== 1. ไม้ที่คุม ==="
input bool   Only_Manual        = true;   // ✋ คุมเฉพาะไม้มือ (Magic 0)
input ulong  Manage_Magic       = 0;      // 🔑 ถ้าไม่ใช่ไม้มือ: คุม Magic นี้

input group "=== 2. ความเสี่ยง (USC ต่อไม้) ==="
input double Risk_USC           = 100.0;  // 🛑 SL: ขาดทุนกี่ USC
input double RR                 = 1.5;    // 🎯 TP = SL x ค่านี้ (100 -> 150)
input bool   Override_Manual    = false;  // ✍️ ไม้ที่ตั้ง SL/TP เองแล้ว: ทับด้วยค่า EA ไหม

input group "=== 3. ล็อกกำไร ==="
input string Lock_Steps         = "82:80,102:100"; // 🔒 กำไรถึง:ล็อกกำไร คั่นด้วย , (82 -> SL 80 / 102 -> SL 100)
input double Trail_Start_USC    = 200.0;  // 🪜 ไล่ต่อ: กำไรถึงเท่านี้ ... (0 = ปิด)
input double Trail_Lag_USC      = 50.0;   // 🪜 ... ล็อกต่ำกว่ากำไรกี่ USC (200 -> 150)
input double Trail_Every_USC    = 50.0;   // 🪜 แล้วเลื่อนทุกกี่ USC (250 -> 200 / 300 -> 250 ...)

input group "=== 4. Tester ==="
input bool   Tester_As_USC      = true;   // 🧪 Tester เงินฝาก USD: นับ $1 = 100 USC

CTrade        trade;
CPositionInfo pos;
double        g_k = 1.0;
double        g_trig[], g_lock[];

//+------------------------------------------------------------------+
bool Mine()
{
    if(pos.Symbol() != _Symbol) return false;
    if(Only_Manual) return pos.Magic() == 0;
    return pos.Magic() == Manage_Magic;
}

// เงิน (สกุลบัญชี) ต่อราคาขยับ 1.0 ต่อ 1 ล็อต
double MoneyPerPrice()
{
    // ใช้ OrderCalcProfit (ตรงกับกำไรจริงของบัญชี) - tick value ของบางโบรก cent ไม่แปลงเป็น USC
    double p = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double prof = 0;
    if(p > 0 && OrderCalcProfit(ORDER_TYPE_BUY, _Symbol, 1.0, p, p + 1.0, prof) && prof > 0)
        return prof;
    double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    if(tv <= 0 || ts <= 0) return 0;
    return tv / ts;
}

// ระยะราคาที่ทำให้ได้/เสีย usc ของไม้ล็อต lot
double DistFor(double usc, double lot)
{
    double mpp = MoneyPerPrice();
    if(mpp <= 0 || lot <= 0) return 0;
    return (usc / g_k) / (lot * mpp);
}

void ParseSteps()
{
    ArrayResize(g_trig, 0); ArrayResize(g_lock, 0);
    string parts[];
    int n = StringSplit(Lock_Steps, ',', parts);
    for(int i = 0; i < n; i++)
    {
        string kv[];
        StringTrimLeft(parts[i]); StringTrimRight(parts[i]);
        if(StringSplit(parts[i], ':', kv) != 2) continue;
        double t = StringToDouble(kv[0]), l = StringToDouble(kv[1]);
        if(t <= 0) continue;
        int k = ArraySize(g_trig);
        ArrayResize(g_trig, k + 1); ArrayResize(g_lock, k + 1);
        g_trig[k] = t; g_lock[k] = l;
    }
}

double NP(double p) { return NormalizeDouble(p, _Digits); }

bool SameP(double a, double b) { return MathAbs(a - b) < _Point * 0.5; }

//+------------------------------------------------------------------+
int OnInit()
{
    string cur = AccountInfoString(ACCOUNT_CURRENCY);
    g_k = 1.0;
    if(Tester_As_USC && MQLInfoInteger(MQL_TESTER) && cur != "USC" && StringFind(cur, "US") == 0)
        g_k = 100.0;
    trade.SetDeviationInPoints(50);
    ParseSteps();
    Print("EA_POSEIDON_MANUAL เริ่มทำงาน: SL -", Risk_USC, " / TP +", Risk_USC * RR,
          " USC | ล็อกกำไร ", Lock_Steps, " (ใช้ได้ ", ArraySize(g_trig), " ขั้น)");
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason) { Comment(""); }

void OnTick()
{
    string info = "";
    int n = 0;
    double stops = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!pos.SelectByIndex(i) || !Mine()) continue;
        n++;
        ulong  tk   = pos.Ticket();
        bool   buy  = (pos.PositionType() == POSITION_TYPE_BUY);
        double op   = pos.PriceOpen();
        double lot  = pos.Volume();
        double sl   = pos.StopLoss();
        double tp   = pos.TakeProfit();
        double pl   = (pos.Profit() + pos.Swap() + pos.Commission()) * g_k;
        double dRisk = DistFor(Risk_USC, lot);
        if(dRisk <= 0) continue;

        double wantSL = buy ? op - dRisk : op + dRisk;
        double wantTP = (RR > 0) ? (buy ? op + dRisk * RR : op - dRisk * RR) : 0;
        // ขั้นล็อกสูงสุดที่กำไรถึงแล้ว
        double lockUSC = -1;
        for(int s = 0; s < ArraySize(g_trig); s++)
            if(pl >= g_trig[s] && g_lock[s] > lockUSC) lockUSC = g_lock[s];
        if(Trail_Start_USC > 0 && Trail_Every_USC > 0 && pl >= Trail_Start_USC)
        {
            double t = Trail_Start_USC - Trail_Lag_USC + MathFloor((pl - Trail_Start_USC) / Trail_Every_USC) * Trail_Every_USC;
            if(t > lockUSC) lockUSC = t;
        }
        double lockSL = 0;
        if(lockUSC >= 0) { double dl = DistFor(lockUSC, lot); lockSL = buy ? op + dl : op - dl; }
        // SL ตอนนี้ล็อกกำไรได้กี่ USC
        double slUSC = -999999;
        if(sl > 0) slUSC = (buy ? sl - op : op - sl) * lot * MoneyPerPrice() * g_k;
        bool locked = (sl > 0 && slUSC >= 0);

        double newSL = sl, newTP = tp;

        // 0) SL/TP ผิดเพี้ยน (ห่างเกิน 3 เท่าของที่ควร เช่นจากเวอร์ชันเก่า) -> ตั้งใหม่
        if(sl > 0 && slUSC < -Risk_USC * 3) { sl = 0; locked = false; }
        if(tp > 0 && RR > 0 && MathAbs(tp - op) > dRisk * RR * 3) tp = 0;
        // TP ไกลกว่าเป้า (เช่นตั้ง 200 ไว้ก่อน) -> ดึงเข้ามาที่เป้า
        if(tp > 0 && RR > 0 && MathAbs(tp - op) > dRisk * RR + _Point) tp = 0;
        // 1) ตั้ง SL/TP เริ่มต้น
        if(sl == 0 || (Override_Manual && !locked && !SameP(sl, wantSL))) newSL = wantSL;
        if(tp == 0 || (Override_Manual && !SameP(tp, wantTP)))           newTP = wantTP;

        // 2) กำไรถึงขั้น -> เลื่อน SL ล็อกกำไร (เลื่อนได้แค่ทางดีขึ้น)
        if(lockUSC >= 0 && lockUSC > slUSC + 0.01)
        {
            double px = buy ? bid : ask;
            bool ok = buy ? (px - lockSL > stops) : (lockSL - px > stops);
            if(ok) newSL = lockSL;
        }

        if(!SameP(newSL, sl) || !SameP(newTP, tp))
        {
            if(trade.PositionModify(tk, NP(newSL), NP(newTP)))
                Print((newSL == lockSL && !SameP(sl, lockSL)) ? "🔒 ล็อกกำไร " : "🛡️ ตั้ง SL/TP ",
                      "#", tk, (buy ? " Buy " : " Sell "), DoubleToString(lot, 2),
                      " SL ", DoubleToString(NP(newSL), _Digits), " TP ", DoubleToString(NP(newTP), _Digits));
            else
                Print("⚠️ แก้ SL/TP #", tk, " ไม่ผ่าน: ", trade.ResultRetcodeDescription());
            sl = newSL;
            if(newSL == lockSL) { locked = true; slUSC = lockUSC; }
        }

        info += StringFormat("\n#%I64u %s %.2f @%s | P/L %.2f USC | SL %s | TP %s %s",
                             tk, (buy ? "Buy" : "Sell"), lot, DoubleToString(op, _Digits), pl,
                             DoubleToString(sl, _Digits), DoubleToString(newTP, _Digits),
                             (locked ? "🔒 ล็อกกำไร " + DoubleToString(slUSC, 0) : ""));
    }

    Comment("EA_POSEIDON_MANUAL | SL -", DoubleToString(Risk_USC, 0), " / TP +", DoubleToString(Risk_USC * RR, 0),
            " USC | ล็อก ", Lock_Steps,
            (n == 0 ? "\nรอเปิดไม้มือ..." : info));
}
//+------------------------------------------------------------------+
