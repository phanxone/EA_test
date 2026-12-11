//+------------------------------------------------------------------+
//|                                              Grid_Basket_EA.mq5  |
//+------------------------------------------------------------------+
#property copyright "Your Name"
#property link      ""
#property version   "1.0" // EA_POSEIDON_TURBO_GOD_V1

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>

CTrade         trade;         
CPositionInfo  m_position;    
// Magic ที่ใช้นับ: ไม้มือ (Magic 0) นับเป็นของ EA ตามฝั่ง ถ้าเปิด Adopt_Manual
ulong PMagic()
{
    ulong mg = m_position.Magic();
    if(Adopt_Manual && mg == 0)
        return (m_position.PositionType() == POSITION_TYPE_BUY) ? Magic_Buy : Magic_Sell;
    return mg;
}
CSymbolInfo    m_symbol;      

//+------------------------------------------------------------------+
//| INPUT PARAMETERS (ตั้งค่าการทำงานของ EA)                         |
//+------------------------------------------------------------------+

input group "=== 1. ระบบเปิด-ปิดออเดอร์ (Trading Modes) ==="
input bool   Enable_Buy      = true;     // 🟢 อนุญาตให้ EA เปิด Buy
input bool   Enable_Sell     = true;      // 🔴 อนุญาตให้ EA เปิด Sell
input ulong  Magic_Buy       = 67777;    // 🔑 รหัสแยกออเดอร์ Buy
input ulong  Magic_Sell      = 68888;    // 🔑 รหัสแยกออเดอร์ Sell

input group "=== 2.1 ปรับเป้ากำไร/ขาดทุนตามขนาด Lot อัตโนมัติ ==="
input bool   Auto_Scale_By_Lot   = true;  // 📐 คูณเป้า USC ทั้งหมดตาม Lot เริ่มต้น (ตัวเลขในหมวด 4-5 คือค่าของ 0.01 Lot)
input bool   Scale_Loss_Triggers = false; // 📐 คูณจุดเริ่มโหมดกู้คืน (ติดลบ 100/1000) ตาม Lot ด้วย

input group "=== 2. การจัดการเงินทุน (Lot Settings) ==="
input double Initial_Lot     = 0.01;   // 📦 ขนาด Lot เริ่มต้น (ตั้ง 0.0001 ได้เพื่อชะลอการคูณ)
input double Lot_Multiplier  = 1.50;     // ✖️ ตัวคูณ Lot เมื่อผิดทาง (ยิ่งน้อยยิ่งปลอดภัย, 1.0 = Lot คงที่)
input int    Max_Lot_Step    = 100;      // 🛑 จำนวนออเดอร์สูงสุดที่จะคูณ Lot
input bool   Use_Time_Lot    = false;    // ⏱️ Lot ไม้ถัวตามเวลา (แทนตัวคูณ): นาทีที่ 1 นับจากไม้แรกของฝั่งนั้น = Initial_Lot x1, นาทีที่ 2 = x2 ...
input int    Time_Lot_Minutes = 1;       // ⏱️ ทุกกี่นาทีเพิ่ม Lot อีก 1 ขั้น
input bool   Use_Spike_Pause = true;     // 🚀 ถัวอยู่แล้วกราฟพุ่งสวนแรง -> หยุดถัว รอราคาย่อกลับก่อนค่อยถัวต่อ
input ENUM_TIMEFRAMES Spike_TF = PERIOD_M5; // 🚀 TF ที่ใช้จับการพุ่งแรง
input double Spike_ATR_Mult  = 2.5;      // 🚀 แท่งพุ่งสวนยาวเกิน ATR(14) x เท่านี้ = พุ่งแรง
input double Spike_Retrace_Pct = 30.0;   // 🚀 ราคาย่อกลับจากจุดสุดกี่ % ของระยะที่พุ่ง -> ถัวต่อ
input int    Spike_Max_Wait_Min = 60;    // 🚀 รอนานสุดกี่นาที (เกินแล้วถัวต่อตามปกติ)
input bool   Use_Margin_Guard  = true;    // 🔒 กันมาร์จิ้นหมด: Margin Level ต่ำ -> หยุดถัว / ล็อกไม้
input double Margin_Stop_Grid  = 400.0;   // 🔒 Margin Level ต่ำกว่านี้ (%) -> หยุดถัว + ไม่เปิดไม้ใหม่
input double Margin_Lock_Pct   = 300.0;   // 🔒 Margin Level ต่ำกว่านี้ (%) -> ล็อกไม้ (เปิดฝั่งตรงข้ามล็อตเท่าส่วนต่าง)
input ENUM_TIMEFRAMES Unlock_TF = PERIOD_M15; // 🔒 ปลดล็อกเมื่อเทรนด์ TF นี้กลับมาทางฝั่งที่ติด
input int    Lock_Cooldown_Min = 60;      // 🔒 ปลดล็อกแล้วรอกี่นาทีก่อนล็อกซ้ำได้
input double Relock_Gap_USD    = 1.0;     // 🔒 ปลดล็อกแล้วราคาสวนกลับเกินจุดปลดกี่ $ -> ล็อกใหม่ทันที (0 = ปิด)
input double Unlock_Max_Spread = 0.60;    // 🔒 Spread เกินกี่ $ -> ยังไม่ปลดล็อก
input int    No_Unlock_From    = 1350;    // 🔒 ห้ามปลดล็อกตั้งแต่ (นาทีของวัน เวลาไทย, 1350 = 22:30)
input int    No_Unlock_To      = 60;      // 🔒 ห้ามปลดล็อกถึง (นาทีของวัน เวลาไทย, 60 = 01:00)
input int    Lock_Mode         = 1;       // 🔒 0 = ปลดตามเทรนด์ | 1 = แบบสวิง (ปิดไม้ล็อกที่ทุน / เพิ่มฝั่งที่ติดตอนย่อ / ล็อกซ้ำตอนพุ่ง)
input ENUM_TIMEFRAMES Swing_TF = PERIOD_M15; // 🔒 สวิง: แท่งที่ใช้วัดความยาว
input double Swing_Add_Pct     = 60.0;    // 🔒 สวิง: ราคาสวนแล้วย่อจากจุดสุด % ของแท่ง -> เปิดฝั่งที่ติดเพิ่ม (ล็อตเท่าที่ติด)
input double Swing_Relock_Pct  = 70.0;    // 🔒 สวิง: เปิดเพิ่มแล้วราคาพุ่งสวนต่อ % ของแท่ง -> ล็อกซ้ำ
input double Swing_Arm_USD     = 3.0;     // 🔒 สวิง: ไม้ล็อกต้องเคยกำไรถึงกี่ $ ก่อน ถึงจะรอปิดที่ทุน
input double Swing_Arm_Pct     = 50.0;     // 🔒 สวิง: หรือต้องเคยกำไรถึงกี่ % ของแท่ง (ใช้ค่าที่มากกว่า)
input double Swing_Margin_X    = 1.2;     // 🔒 สวิง: มาร์จิ้นว่างต้องพอล็อกกลับได้กี่เท่า ถึงจะปิดไม้ล็อก/เปิดเพิ่มได้
input bool   Lock_Grid         = true;    // 🧩 ระหว่างล็อก: ยังถัวฝั่งที่ติดต่อได้ (ชุดแยก ไม่ติดเกณฑ์หยุดถัว)
input double Lock_Grid_TP_USD  = 2.0;     // 🧩 ชุดถัวระหว่างล็อก: ปิดเมื่อราคาเลยทุนของชุดนี้กี่ $
input double Swing_BE_Buffer   = 0.5;     // 🔒 สวิง: ปิดไม้ล็อกตอนกำไรเหลือกี่ $ (กันราคากระโดดข้ามทุน)
input bool   Lot_Round_Nearest = true;   // 🔢 ปัด Lot แบบปกติ (true) / ปัดลง (false) - ปัดปกติ Lot จะขึ้นเร็วกว่า

input group "=== 3. ระยะห่างและเป้าหมาย (Grid & TP Settings) ==="
input int    First_TP_Points = 0;        // 🎯 ระยะ TP สำหรับไม้แรก (จุด)
input int    Base_Distance   = 800;      // 📏 ระยะห่างพื้นฐานเปิดไม้แก้ (จุด)
input int    Distance_Step   = 1;        // 🔢 จำนวนออเดอร์ก่อนเริ่มคูณระยะห่าง
input double Dist_Multiplier = 1.0;     // ↔️ ตัวคูณขยายระยะห่าง

input group "=== 3.1 ระบบยืดระยะเมื่อ Lot สูง (Dynamic Distance) ==="
input bool   Use_Dynamic_Distance  = false;   // 📏 เปิด/ปิด ขยายระยะเมื่อ Lot ถึงกำหนด
input double Dynamic_Lot_Threshold = 0.5;    // 📈 ขนาด Lot ที่จะให้เริ่มยืดระยะ
input int    Dynamic_Base_Distance = 1000;   // 📏 ระยะห่างใหม่ (จุด) เมื่อ Lot ถึงเกณฑ์

input group "=== 3.1.1 ขยายระยะกริดตามจำนวนไม้ (ลด DD) ==="
input bool   Use_Grid_Tiers        = false;   // 📏 ไม้เยอะขึ้น -> ถัวห่างขึ้น
input int    Tier1_Orders          = 10;     // 📏 ตั้งแต่ไม้ที่เท่านี้ ...
input int    Tier1_Distance        = 180;    // 📏 ... ใช้ระยะ (จุด) เท่านี้
input int    Tier2_Orders          = 20;     // 📏 ตั้งแต่ไม้ที่เท่านี้ ...
input int    Tier2_Distance        = 220;   // 📏 ... ใช้ระยะ (จุด) เท่านี้
input int    Tier3_Orders          = 30;     // 📏 ตั้งแต่ไม้ที่เท่านี้ ...
input int    Tier3_Distance        = 250;      // 📏 ... ใช้ระยะ (จุด) เท่านี้ (0 = ไม่ใช้ขั้นที่ 3)

input group "=== 3.1.2 หยุดถัวเมื่อสวนเทรนด์ใหญ่แรง (ลด DD) ==="
input bool   Use_Trend_Grid_Stop   = false;  // 🛑 เทรนด์ใหญ่สวนแรง -> หยุดเปิดไม้ถัว
input ENUM_TIMEFRAMES Trend_Stop_TF = PERIOD_H4; // 🛑 TF ที่ใช้ดูเทรนด์ใหญ่ (EMA ตาม Trend_MA_Period)
input double Trend_Stop_Min_USD    = 10.0;   // 🛑 ราคาห่าง EMA เกินกี่ $ ถึงนับว่า "แรง"

input group "=== 3.0 ไม้แรกตามเทรนด์ H4 + M15 รอย่อ (เปิดใช้ = แทนวิธีเข้าไม้แรกแบบอื่น) ==="
input bool   Use_HTF_Pullback     = true;        // 🧭 H4 + M15 ขาขึ้น -> รอย่อมาแถว EMA M15 แล้ว Buy / ขาลง -> รอเด้งขึ้นแล้ว Sell
input ENUM_TIMEFRAMES HP_Big_TF   = PERIOD_H4;   // 🧭 TF ใหญ่ (แท่งปิดเหนือ EMA = ขึ้น / ใต้ = ลง)
input int    HP_Big_EMA           = 50;          // 🧭 EMA ของ TF ใหญ่
input ENUM_TIMEFRAMES HP_Mid_TF   = PERIOD_M15;  // 🧭 TF กลาง (EMA เร็ว > ช้า = ขึ้น)
input int    HP_Fast_EMA          = 20;          // 🧭 EMA เร็ว (ใช้เป็นจุดรอย่อด้วย)
input int    HP_Slow_EMA          = 50;          // 🧭 EMA ช้า
input double HP_Zone_USD          = 1.0;         // 🎣 ย่อ: ราคาลงมาใกล้ EMA เร็ว ไม่เกินกี่ $ (Sell = เด้งขึ้นไปใกล้)
input int    HP_Touch_Bars        = 3;           // 🎣 ต้องแตะโซนภายในกี่แท่งล่าสุดของ TF กลาง (รวมแท่งปัจจุบัน)
input bool   HP_Need_Turn         = true;        // 🕯️ แตะแล้วรอแท่ง TF เล็กกลับตัวก่อน (Buy = เขียว / Sell = แดง)
input ENUM_TIMEFRAMES HP_Turn_TF  = PERIOD_M5;   // 🕯️ TF เล็กที่ใช้ยืนยันกลับตัว
int  h_hp_big = INVALID_HANDLE, h_hp_fast = INVALID_HANDLE, h_hp_slow = INVALID_HANDLE;
int  g_hp_big = 0, g_hp_mid = 0;


input group "=== 3.2 ดูกราฟก่อนเข้าเทรด (Entry Filter) ==="
input ENUM_TIMEFRAMES Filter_Timeframe = PERIOD_M15; // 🕒 Timeframe ที่ใช้ดูกราฟ
input bool   Use_Trend_Filter    = false;   // 📈 ไม้แรก: Buy เฉพาะราคาอยู่เหนือ EMA (Sell เฉพาะใต้ EMA)
input int    Trend_MA_Period     = 50;     // 📈 คาบ EMA สำหรับดูเทรนด์
input bool   Use_RSI_Filter      = false;   // 📉 ไม้แรก: รอราคาย่อตัวก่อนเข้า (ดูจาก RSI)
input int    RSI_Period          = 14;     // 📉 คาบ RSI
input double RSI_Buy_Below       = 40.0;   // 🟢 ไม้แรก Buy เมื่อ RSI ต่ำกว่าค่านี้
input double RSI_Sell_Above      = 60.0;   // 🔴 ไม้แรก Sell เมื่อ RSI สูงกว่าค่านี้
input bool   Use_Grid_RSI_Filter = false;   // 🧱 ไม้แก้: เปิดเฉพาะตอน RSI Oversold/Overbought
input double Grid_RSI_Buy_Below  = 35.0;   // 🟢 ไม้แก้ Buy เมื่อ RSI ต่ำกว่าค่านี้
input double Grid_RSI_Sell_Above = 65.0;   // 🔴 ไม้แก้ Sell เมื่อ RSI สูงกว่าค่านี้

input group "=== 3.3 ดูแท่งเทียนก่อนเข้า + กันตลาดวิ่งแรง ==="
input bool   Use_Candle_Confirm    = false; // 🕯️ ไม้แรก: แท่งที่ปิดล่าสุดต้องเป็นสีตามทิศ (Buy=ขึ้น / Sell=ลง)
input int    Confirm_Bars          = 1;     // 🕯️ จำนวนแท่งล่าสุดที่ต้องปิดอยู่ฝั่งเดียวกับ EMA
input bool   Use_HTF_Filter        = false; // 🧭 ไม้แรก: เทรนด์ TF ใหญ่ต้องไปทางเดียวกัน
input ENUM_TIMEFRAMES HTF_Timeframe = PERIOD_H1; // 🧭 TF ใหญ่ที่ใช้ดูเทรนด์
input bool   Use_Volatility_Filter = true;  // 🌪️ ไม่เปิดไม้ (ไม้แรก+ไม้แก้) ตอนตลาดวิ่งแรง
input int    ATR_Period            = 14;    // 🌪️ คาบ ATR (วัดความแรงปกติของตลาด)
input double Max_Candle_ATR        = 2.0;   // 🌪️ แท่งยาวเกิน ATR x เท่านี้ = วิ่งแรง
input int    Spike_Cooldown_Min    = 5;     // 🌪️ หลังวิ่งแรง รอกี่นาทีค่อยเปิดไม้
input bool   Spike_First_Only      = true;  // 🌪️ true = พักเฉพาะไม้แรก (มีไม้แล้วถัวต่อไม่ต้องรอ)
input double Max_Spread_USD        = 0.60;   // 💱 Spread เกินกี่ $ ไม่เปิดไม้ (0 = ไม่เช็ค)
input bool   Use_Hedge_Start       = false; // ⚖️ ไม่มีไม้ทั้ง 2 ฝั่ง -> เปิด Buy+Sell พร้อมกันเลย (หลังจากนั้นใช้กฎเดิม)
input bool   Use_Combined_Basket   = true;  // 🧮 รวมกำไร Buy+Sell ทุกไม้เป็นยอดเดียว ถึงเป้าแล้วปิดทุกไม้ทั้ง 2 ฝั่ง

input group "=== 3.4 เปิดฝั่งตรงข้ามเมื่อราคาเด้งกลับ ==="
input bool   Use_Reverse_Entry     = true;  // 🔁 ฝั่งหนึ่งมีหลายไม้แล้วราคาเด้งกลับ -> เปิดอีกฝั่ง
input int    Reverse_After_Orders  = 4;     // 🔁 ฝั่งที่ติดอยู่ต้องมีอย่างน้อยกี่ไม้
input int    Reverse_At_Order      = 3;     // 🔁 ราคาเด้งกลับถึงราคาไม้ที่เท่าไหร่ (นับจากไม้แรก) ถึงเปิด
input double Reverse_Early_USD     = 0.3;   // 🔁 เปิดก่อนถึงราคาไม้นั้นกี่ $ ("เกือบถึง")
input bool   Reverse_Wait_Bar      = true;  // 🔁 ราคาถึงจุดแล้ว รอแท่งถัดไปของ TF นี้ก่อนค่อยเปิด
input ENUM_TIMEFRAMES Reverse_Wait_TF = PERIOD_M5; // 🔁 TF ของแท่งที่รอ
input bool   Use_Trend_Rescue      = true;  // 🛟 ถัวสวนเทรนด์หลายไม้แล้ว -> เปิดฝั่งตามเทรนด์เลย (ไม่ต้องรอราคาเด้ง)
input int    Rescue_After_Orders   = 8;     // 🛟 ฝั่งที่ติดต้องมีอย่างน้อยกี่ไม้
input ENUM_TIMEFRAMES Rescue_Candle_TF = PERIOD_M5; // 🛟 แท่งยืนยัน (เทรนด์ดูจาก Struct_Timeframe)
input bool   Rescue_Cover          = true;  // 🛟 ไม้ช่วยล็อต = ล็อตรวมฝั่งที่ติด + ล็อตเริ่ม (แทน 0.01)
input bool   Rescue_Hold           = false; // 🛟 มีไม้ช่วยอยู่: ฝั่งไม้ช่วยไม่ถัว / ไม้ช่วยเคยกำไรแล้วย่อกลับ -> ปิดไม้ช่วยก่อนติดลบ
input double Rescue_Arm_USD        = 1.0;   // 🛟 ไม้ช่วยต้องเคยกำไรถึงราคาขยับกี่ $ ก่อนเริ่มรอปิด
input double Rescue_Close_Profit   = 0.10;  // 🛟 ปิดไม้ช่วยเมื่อกำไรลดเหลือเท่านี้ (USC)
datetime g_rev_trig_b = 0, g_rev_trig_s = 0; // แท่งที่ราคาถึงจุดเปิดกลับทาง (รอแท่งถัดไป)
input bool   Reverse_Bar_Check     = false; // 🔁 แบบใหม่: ฝั่งติดครบ N ไม้ -> ทุกครั้งที่แท่ง TF นี้ปิด ถ้าฝั่งนั้นยังไม่กำไร เปิดฝั่งตรงข้าม 1 ไม้ (แทนการรอราคาเด้งถึงไม้ที่ N)
input ENUM_TIMEFRAMES Reverse_Check_TF = PERIOD_M15; // 🔁 TF ของแท่งที่ใช้เช็ค
input bool   Opp_Only_Reverse      = false; // 🔁 ฝั่งตรงข้ามเปิดได้เฉพาะจากกติกาเปิดกลับทาง (ไม่ใช้สัญญาณไม้แรก/แท่งกลับสี)

input group "=== 3.5 แนวรับ / แนวต้าน (กรองเฉพาะไม้แรก) ==="
input bool   Use_SR_Filter         = false; // 📏 ไม้แรก: Buy ใกล้แนวรับ / Sell ใกล้แนวต้านเท่านั้น
input ENUM_TIMEFRAMES SR_Timeframe = PERIOD_H1; // 📏 TF ที่ใช้หาแนว
input int    SR_Lookback           = 24;    // 📏 ดูย้อนหลังกี่แท่ง (จุดต่ำสุด = แนวรับ, สูงสุด = แนวต้าน)
input double SR_Zone_USD           = 2.0;   // 📏 ราคาห่างจากแนวไม่เกินกี่ $ ถึงเปิดได้
input bool   SR_Draw               = true;  // 📏 วาดเส้นแนวรับ/ต้านบนกราฟ
input bool   SR_Skip_Trend         = true;  // 📏 ใช้แนวแล้วไม่ต้องเช็ค EMA TF เล็ก (ใช้แค่เทรนด์ TF ใหญ่)

input group "=== 3.8 โหมดเปิดทุกแท่ง (SPEED) ==="
input bool   Entry_Candle_Only     = false; // ⚡ ไม้แรกดูแค่สีแท่งที่ปิดล่าสุด (เขียว=Buy แดง=Sell) ไม่รอตัวกรองอื่น ปิดกำไรแล้วเปิดใหม่ทันที
input bool   Use_Entry_Confirm2    = false; // 🕯️ (ใช้กับโหมด SPEED) แท่ง TF ที่ 2 ที่ปิดล่าสุดต้องสีเดียวกันด้วย ถึงเปิดไม้แรก
input ENUM_TIMEFRAMES Entry_Confirm2_TF = PERIOD_M5; // 🕯️ TF ที่ 2
input bool   Use_Ladder_Mode       = false; // 🪜 โหมดบันได 2 ฝั่ง: ไม้แรกสวนแท่ง M15 / ขั้นแรกฝั่งเดียว ขั้นต่อไปเปิด Buy+Sell / Lot +Initial_Lot ทุกขั้น
input double Ladder_Step_USD       = 1.5;   // 🪜 ระยะห่างแต่ละขั้น ($)
input double Ladder_Close_USD      = 10.0;  // 🪜 กำไรรวมขั้นต่ำ (USC): ถึงแล้วเริ่มตามกำไร และไม่ปิดต่ำกว่านี้
input int    Ladder_Pair_Every     = 5;     // 🪜 ราคาวิ่งสวน: ทุกไม้ที่เท่านี้ (5,10,15..) เปิดฝั่งตรงข้ามเพิ่ม (0 = ไม่เปิด)
input bool   Ladder_First_Vs_Trend = false; // 🪜 ไม้แรกสวนเทรนด์ยอด/ก้น (ขึ้น=Sell ลง=Buy, ไม่ชัด=สวนสีแท่ง M15)
input ENUM_TIMEFRAMES Ladder_Trend_TF = PERIOD_M15; // 🪜 TF ที่ดูเทรนด์ยอด/ก้น
input bool   Ladder_Use_SR         = false; // 🧱 ชนแนวรับ/ต้าน -> หยุดถัว / หลุด-ทะลุ -> เปิดตามกระแส
input ENUM_TIMEFRAMES Ladder_SR_TF = PERIOD_M15; // 🧱 TF ที่หาแนว
input int    Ladder_SR_Bars        = 48;    // 🧱 ก้น/ยอด จากกี่แท่งล่าสุด (48 แท่ง M15 = 12 ชม.)
input double Ladder_SR_Zone_USD    = 1.0;   // 🧱 ห่างแนวไม่เกินกี่ $ = ชนแนว หยุดรอ
input bool   Ladder_SR_Follow      = false; // 🧱 หลุด/ทะลุแนว -> เปิดตามกระแส (false = แค่หยุดถัว)
input bool   Ladder_SR_Cover       = false; // 🧱 ตอนเปิดตามกระแส: ฝั่งตรงข้ามค้างมากกว่า -> เปิดทับให้ล็อตเกินฝั่งนั้น 1 ขั้น
input double Ladder_SR_Break_USD   = 0.5;   // 🧱 เลยแนวเกินกี่ $ = หลุด/ทะลุ เปิดตามกระแส
input double Ladder_Trail_Pct      = 30.0;  // 🪜 ปิดเมื่อกำไรย่อจากจุดสูงสุดกี่ % (0 = ปิดทันทีที่ถึงขั้นต่ำ)
input bool   Use_Opp_Candle        = false; // 🕯️ มีไม้ฝั่งหนึ่งที่กำไรอยู่ -> เปิดฝั่งตรงข้ามเมื่อแท่ง TF เล็กกลับสี (Sell กำไร + แท่งเขียว = เปิด Buy)
input ENUM_TIMEFRAMES Opp_TF       = PERIOD_M5; // 🕯️ TF ของแท่งที่ใช้เปิดฝั่งตรงข้าม
datetime g_opp_bar = 0;   // แท่งที่ใช้เปิดฝั่งตรงข้ามไปแล้ว
input bool   Use_Opp_Touch         = true;  // 📍 มีไม้แรกฝั่งเดียว (1 ไม้): เปิดฝั่งตรงข้ามเมื่อราคาย้อนแตะราคาเปิดของแท่งก่อนหน้า (แทนแท่ง M5)
input bool   Use_Opp_Run           = true;  // 🏃 ฝั่งเดียวมี 1-Opp_Run_Max ไม้ แล้วราคาวิ่งไปทางกำไรเกินกี่จุดจากไม้แรก -> เปิดฝั่งตรงข้าม 0.01
input bool   Adopt_Manual          = true;  // ✋ รับไม้ที่เปิดด้วยมือ (Magic 0) เข้าตะกร้า: นับรวม ถัวต่อ ปิดให้
input int    Opp_Run_Max           = 3;     // 🏃 ฝั่งนั้นมีไม่เกินกี่ไม้
input int    Opp_Run_Points        = 2000;  // 🏃 ระยะจากไม้แรก (จุด, 2000 = $20)
input ENUM_TIMEFRAMES Opp_Touch_TF = PERIOD_M15; // 📍 TF ของแท่งที่ใช้ราคาเปิด
input bool   Use_Trend_Candle_Entry = true;  // 🕯️ ไม้แรก: เทรนด์ (Struct_Timeframe) + สีแท่ง TF เล็กตรงเทรนด์ (แทนโซนครึ่งกรอบ) และรอแท่งใหม่หลังปิดกำไร
input ENUM_TIMEFRAMES Trend_Candle_TF = PERIOD_M5; // 🕯️ TF ของแท่งยืนยันไม้แรก
input bool   Use_Trend2            = true;  // 🕯️ ไม้แรก: เทรนด์ TF ใหญ่ (ยอด/ก้น) ต้องไม่สวนทาง
input ENUM_TIMEFRAMES Trend2_TF    = PERIOD_H1; // 🕯️ TF ใหญ่ที่ใช้ดูเทรนด์เพิ่ม
datetime g_last_close = 0; // เวลาปิดตะกร้าล่าสุด
input bool   Use_Post_Close_Wait  = true;  // ⏸️ หลังปิดกำไร: รอราคาย่อ + ตะกร้าใหญ่พักนานขึ้น
input double Post_Pullback_USD    = 0.0;   // ⏸️ ไม้แรกใหม่: Buy ต้องต่ำกว่าราคาที่ปิด / Sell ต้องสูงกว่า อย่างน้อยกี่ $
input int    Post_Pullback_Max_Min = 60;   // ⏸️ รอราคาย่อนานสุดกี่นาที (เกินแล้วไม่ต้องรอย่อ)
input int    Post_Big_Orders      = 0;     // ⏸️ ตะกร้าที่ปิดมีไม้ตั้งแต่เท่านี้ = ตะกร้าใหญ่
input int    Post_Big_Wait_Min    = 60;    // ⏸️ ตะกร้าใหญ่: พักกี่นาทีก่อนเปิดรอบใหม่
input bool   Use_Quiet_Hours      = true;  // 🌙 ช่วงเวลาเทรดน้อย: ไม่เริ่มรอบใหม่ (มีไม้ค้างอยู่ยังถัว/ปิด/เปิดฝั่งตรงข้ามได้)
input int    Quiet_Start_Hour     = 18;    // 🌙 เริ่ม (ชั่วโมง เวลาไทย)
input int    Quiet_End_Hour       = 22;    // 🌙 สิ้นสุด (ชั่วโมง เวลาไทย, ไม่รวมชั่วโมงนี้)
input bool   Quiet_Block_All      = false;  // 🌙 true = ไม่เริ่มรอบใหม่เลย / false = เริ่มได้แต่เงื่อนไขเข้มขึ้น (H1 ต้องตรงทาง + แท่งยืนยัน 2 แท่ง)
bool     g_quiet_strict = false; // อยู่ในช่วงเทรดน้อยแบบเงื่อนไขเข้ม
input bool   Use_Open_Wait        = false; // ⏸️ ตลาดเพิ่งเปิด (หลังปิดพัก/เสาร์-อาทิตย์) รอก่อนค่อยเทรด
input int    Open_Gap_Min         = 30;    // ⏸️ ไม่มี tick นานเกินกี่นาที = ตลาดเพิ่งเปิดใหม่
input int    Open_Wait_Min        = 60;    // ⏸️ รอกี่นาทีหลังตลาดเปิด
input bool   Use_Stop_Hours       = false; // 🛑 ช่วงหยุดเริ่มรอบใหม่ (ไม้ค้างยังถัว/ปิดได้)
input int    Stop_Start_Hour      = 22;    // 🛑 เริ่มหยุด (ชั่วโมง เวลาไทย)
input int    Stop_End_Hour        = 6;     // 🛑 เทรดได้อีกครั้ง (ชั่วโมง เวลาไทย)
datetime g_last_tick = 0, g_open_wait_until = 0;
bool     g_open_block = false;
bool     g_sp_on[2]    = {false, false};   // 🚀 หยุดถัวเพราะพุ่งแรง [0]=Buy [1]=Sell
double   g_sp_start[2] = {0, 0};
double   g_sp_ext[2]   = {0, 0};
datetime g_sp_time[2]  = {0, 0};
input int    Tester_Server_GMT    = 2;     // 🧪 เทสเท่านั้น: เวลาเซิร์ฟเวอร์เป็น GMT+กี่ชั่วโมง (MetaQuotes-Demo = 2)
double   g_close_price  = 0;  // ราคาตอนปิดตะกร้าล่าสุด
int      g_close_orders = 0;  // จำนวนไม้ของตะกร้าที่ปิดล่าสุด

input group "=== 3.9 ข่าวแรง (ใช้ได้เฉพาะเทรดจริง/Demo ไม่ทำงานใน Strategy Tester) ==="
input bool   Use_News_Filter       = false; // 📰 เปิด/ปิด ระบบหลบข่าว
input string News_Currency         = "USD"; // 📰 สกุลเงินของข่าวที่ดู
input int    News_Before_Min       = 30;    // 📰 ก่อนข่าวกี่นาที: ไม่เปิดไม้แรก + หยุดถัว
input int    News_After_Min        = 30;    // 📰 หลังข่าวกี่นาที: ไม่เปิดไม้แรก + หยุดถัว
input int    News_Close_Min        = 10;    // 📰 ก่อนข่าวกี่นาที: ถ้ากำไรรวม > 0 ปิดเก็บทั้งหมด (0 = ไม่ปิด)
bool     g_news_block = false;   // อยู่ในช่วงข่าว: ไม่เปิดไม้แรก/ไม่ถัว
bool     g_news_close = false;   // ใกล้ข่าว: ปิดตะกร้าที่กำไร
string   g_news_text  = "";
datetime g_news_chk   = 0;

input group "=== 3.7 โหมดไม้เดียว: เปิดทีละ 1 ไม้ ตามเทรนด์ มี SL/TP (ไม่ถัว) ==="
input bool   Use_Single_Trade      = false; // 🎯 เปิดทีละ 1 ไม้ ไม่ถัว ไม่เปิดกลับทาง ปิดด้วย SL/TP
input bool   Single_SL_Swing       = true;  // 🎯 SL ใต้ก้น/เหนือยอดล่าสุด (false = ใช้ Single_SL_USD)
input int    Single_Swing_Bars     = 10;    // 🎯 หาก้น/ยอดจากกี่แท่งล่าสุด (TF ของ Struct_Timeframe)
input double Single_SL_Buffer_USD  = 0.50;  // 🎯 เผื่อ SL เลยก้น/ยอดไปอีกกี่ $
input double Single_SL_USD         = 5.0;   // 🎯 SL คงที่ ($) เมื่อไม่ใช้ก้น/ยอด
input double Single_SL_Min_USD     = 2.0;   // 🎯 SL แคบสุด ($)
input double Single_SL_Max_USD     = 10.0;  // 🎯 SL กว้างสุด ($)
input double Single_RR             = 2.0;   // 🎯 TP = SL x เท่านี้ (2 = เสี่ยง 1 ได้ 2)
input bool   Single_Use_Session    = false; // 🕒 เปิดไม้เฉพาะช่วงเวลา (เวลาเซิร์ฟเวอร์)
input int    Single_Start_Hour     = 10;    // 🕒 เริ่ม (ชั่วโมง เวลาเซิร์ฟเวอร์ ~ตลาดยุโรปเปิด)
input int    Single_End_Hour       = 22;    // 🕒 หยุดเปิดไม้ใหม่ (ชั่วโมง เวลาเซิร์ฟเวอร์)
input bool   Single_Use_BE         = false; // 🔒 กำไรถึง X เท่าของ SL -> เลื่อน SL มาที่ทุน
input double Single_BE_At_R        = 1.0;   // 🔒 กำไรถึงกี่เท่าของ SL ถึงเลื่อนมาทุน
input double Single_BE_Lock_USD    = 0.30;  // 🔒 เลื่อน SL เลยทุนไปอีกกี่ $ (กันค่าสเปรด)
input bool   Single_Use_Trail      = false; // 🏃 ไล่ SL ตามราคา
input double Single_Trail_Start_R  = 1.0;   // 🏃 เริ่มไล่เมื่อกำไรถึงกี่เท่าของ SL
input double Single_Trail_Dist_R   = 1.0;   // 🏃 SL ตามหลังราคาสูงสุดกี่เท่าของ SL เดิม
input bool   Single_Use_Trend_TF   = false; // 🧭 เปิดเฉพาะตามเทรนด์ TF ใหญ่ (EMA) และไม่เล่นไซด์เวย์
input ENUM_TIMEFRAMES Single_Trend_TF = PERIOD_H4; // 🧭 TF ใหญ่ที่ใช้ดูเทรนด์
input bool   Single_Use_Pullback   = false; // 🎣 เข้าแบบรอราคาย่อแตะ EMA + แท่งกลืนกิน (แทนยอด/ก้น)
input ENUM_TIMEFRAMES Pull_TF      = PERIOD_H1; // 🎣 TF ที่ดูการย่อ + แท่งเทียน
input int    Pull_EMA_Period       = 20;    // 🎣 EMA ที่รอให้ราคาย่อมาแตะ
input double Pull_Touch_USD        = 1.0;   // 🎣 ไส้เทียนห่าง EMA ไม่เกินกี่ $ ถือว่า "แตะ"
input bool   Pull_Need_Engulf      = true;  // 🎣 ต้องเป็นแท่งกลืนกิน (false = แค่แท่งสีตามทิศ)

input group "=== 3.6 โครงสร้างราคา ยอด/ก้น (Market Structure) - ไม้แรก ==="
input bool   Use_Structure_Filter  = true;  // 📐 ใช้ยอด/ก้นดูเทรนด์แทน EMA (ขึ้น=Buy, ลง=Sell, ไซด์เวย์=Buy ก้น/Sell ยอด)
input ENUM_TIMEFRAMES Struct_Timeframe = PERIOD_M15; // 📐 TF ที่ใช้หายอด/ก้น
input int    Struct_Swing_Bars     = 3;     // 📐 ยอด/ก้น ต้องสูง/ต่ำกว่าแท่งข้างๆ ฝั่งละกี่แท่ง
input int    Struct_Lookback       = 200;   // 📐 ดูย้อนหลังสูงสุดกี่แท่ง
input double Struct_Equal_USD      = 2.0;   // 📐 ยอด/ก้นต่างกันไม่เกินกี่ $ ถือว่า "เท่ากัน" (ไซด์เวย์)
input double Struct_Zone_USD       = 2.0;   // 📐 ไซด์เวย์: ห่างก้น/ยอดไม่เกินกี่ $ ถึงเปิด

input group "=== 4. การรวบกำไรยกแผง (Basket Close) ==="
input double USC_Target_Per_01_Lot = 1.0;// 💰 เป้าหมายกำไรรวม ต่อ 0.01 Lot (USC)
input bool   Use_Fixed_Basket_Target = true;  // 💰 เปิด/ปิด ปิดทุกไม้เมื่อกำไรรวมถึงยอดคงที่
input double Fixed_Basket_Target     = 10.0;  // 💵 กำไรรวม (USC) ที่จะปิดทุกไม้ทันที
input int    Min_Hold_Seconds        = 0;   // ⏳ ต้องถือไม้ล่าสุดอย่างน้อยกี่วินาทีก่อนปิด (0 = ไม่จำกัด)
input double Min_Close_Profit        = 0.0;  // 💵 ต้องมีกำไรรวมอย่างน้อยเท่านี้ (USC) ถึงจะปิด
input bool   Use_Lot_Target          = true;  // 📦 เป้าโตตาม Lot รวม (แทนเป้าแบบอื่น)
input double Lot_Target_USD          = 1.0;   // 📦 ราคาต้องเลยจุดคุ้มทุนกี่ $ ถึงถึงเป้า
input bool   Use_Basket_Trail        = true;  // 📈 ถึงเป้าแล้วยังไม่ปิด ให้ตามกำไรต่อ
input double Close_Buffer_USD        = 0.0;   // 🛡️ ตัวเผื่อ (USC): เริ่มตาม/ล็อกกำไรที่ เป้า + เท่านี้ กันปิดจริงได้ต่ำกว่าเป้า
input double Basket_Trail_Pct        = 15.0;  // 📈 ปิดเมื่อกำไรย่อจากจุดสูงสุดกี่ % (ไม่ต่ำกว่าเป้า)
input bool   Use_Small_Target        = false; // 🎯 ฝั่งเดียว (ยังไม่มีไม้สวน) ไม่เกิน Small_Max_Orders ไม้ -> ปิดที่กำไรตามล็อตรวม
input int    Small_Max_Orders        = 3;     // 🎯 ไม่เกินกี่ไม้
input double Small_Per_01_Lot        = 20.0;  // 🎯 กำไรต่อ 0.01 Lot รวม (0.01=20, 0.02=40, 0.03=60)
input bool   Use_Emergency_DD        = false; // 🚨 ตะกร้าเคยติดลบเกิน % ของ Balance -> ลดเป้า ปิดทันทีที่กำไรถึงยอดฉุกเฉิน
input double Emergency_DD_Pct        = 50.0;  // 🚨 ติดลบเกินกี่ % ของ Balance
input double Emergency_DD_Profit     = 100.0; // 🚨 กำไรรวม (USC) ที่จะปิดทันทีในโหมดฉุกเฉิน

input group "=== 4.1 โหมดกู้คืน: ถ้าเคยติดลบหนัก ให้รอกำไรมากขึ้นก่อนปิด ==="
input bool   Use_Recovery_Target    = true;    // 🔄 เปิด/ปิด โหมดกู้คืน
input double Recovery_Trigger_Loss  = 100.0;   // 📉 ถ้าชุดนี้เคยติดลบเกินเท่านี้ (USC)
input double Recovery_Profit_Target = 10.0;    // 💰 ให้ปิดเมื่อกำไรรวมถึงเท่านี้ (USC)
input bool   Use_Small_Recovery     = true;    // 🔄 เปิด/ปิด โหมดกู้คืนขั้นแรก
input double Small_Trigger_Loss     = 10.0;    // 📉 ถ้าชุดนี้เคยติดลบเกินเท่านี้ (USC)
input double Small_Profit_Target    = 1.0;     // 💰 ให้ปิดเมื่อกำไรรวมถึงเท่านี้ (USC)
input bool   Use_Big_Recovery       = true;    // 🛡️ เปิด/ปิด โหมดกู้คืนขั้นใหญ่
input double Big_Trigger_Loss       = 1000.0;  // 📉 ถ้าชุดนี้เคยติดลบเกินเท่านี้ (USC)
input double Big_Profit_Target      = 100.0;   // 💰 ให้ปิดเมื่อกำไรรวมถึงเท่านี้ (USC)

input group "=== 4.2 เป้ากำไรแบบขั้นบันได (ใช้แทนเป้าอื่นทั้งหมด) ==="
input bool   Use_Ladder_Target = false;  // 🪜 ปิดเฉพาะเมื่อกำไรรวมถึงเป้าขั้นบันไดเท่านั้น
input double Ladder_Base       = 300.0;  // 🪜 Lot รวม 0.01 ปิดที่กำไรเท่านี้ (USC)
input double Ladder_Step       = 50.0;   // 🪜 Lot รวมเพิ่มทุก 0.01 เป้าเพิ่มเท่านี้ (0.02=350, 0.03=400...)

input group "=== 5. ระบบตัดกำไรฉุกเฉินเมื่อ Lot สูง (Emergency Cut) ==="
input bool   Use_Emergency_Cut       = true;  // 🚨 เปิด/ปิด ระบบรวบเมื่อ Lot สะสมสูง
input double Emergency_Lot_Threshold = 0.30;  // 📈 Lot สะสมตั้งแต่เท่าไหร่ขึ้นไปถึงเริ่มใช้
input double Emergency_Profit_Target = 10.0;  // 💵 กำไรเป้าหมายที่ต้องการรวบตัดจบ

input group "=== 6. เป้าหมายรายวันและเวลา (อิงเวลาไทย GMT+7 เสมอ) ==="
input bool   Use_Daily_Profit   = false;    // ⏱️ เปิด/ปิด ระบบหยุดเมื่อได้กำไรครบ
input double Daily_Profit_Goal  = 2000.0;    // 💵 กำไรเป้าหมายต่อวัน (ยอดรวมที่ต้องการหยุด)
input int    Start_Hour         = 0;        // ⏰ เวลาไทย: ชั่วโมงที่ให้เริ่มงานวันถัดไป (0-23)
input int    Start_Minute       = 0;        // ⏰ เวลาไทย: นาทีที่ให้เริ่มงานวันถัดไป (0-59)

input group "=== 7. ระบบปกป้องพอร์ต (Account Protection) ==="
input bool   Use_Equity_Target  = false;    // 🚀 เปิด/ปิด หยุดเมื่อพอร์ตโตตามเป้า
input double Account_Equity_Max = 15000.0;  // 📈 มูลค่า Equity สูงสุดที่จะให้ EA หยุด
input bool   Use_Equity_Risk    = false;    // ⚠️ เปิด/ปิด คัทลอสเมื่อทุนลดลงเกินกำหนด
input double Account_Equity_Min = 5000.0;   // 📉 มูลค่า Equity ต่ำสุดที่จะให้คัทลอส

input group "=== 8. ตั้งค่าการแสดงผล (Display Settings) ==="
input color  Color_Buy_Line  = clrLimeGreen; // 🟢 สีเส้นรวบไม้ Buy
input color  Color_Sell_Line = clrOrangeRed; // 🔴 สีเส้นรวบไม้ Sell

input group "=== 9. รายงานรายวัน (เฉพาะ Strategy Tester) ==="
input bool   Export_Daily_Report = true; // 📊 บันทึกกำไร/ขาดทุนรายวันเป็นไฟล์ CSV

input group "=== 10. สั่งงานผ่าน Telegram ==="
input bool   Use_Telegram     = false; // 📱 เปิด/ปิด สั่งงานผ่าน Telegram
input string TG_Bot_Token     = "";    // 🔑 Bot Token จาก @BotFather
input string TG_Chat_ID       = "";    // 👤 Chat ID ของคุณ (เว้นว่างไว้ก่อน แล้วส่ง /start ให้บอท จะได้เลขมา)
input int    TG_Poll_Seconds  = 5;     // ⏱️ เช็คคำสั่งทุกกี่วินาที
input bool   TG_Notify_Close  = true;  // 🔔 แจ้งเตือนเมื่อปิดชุดกำไร

// --- Global Variables ---
double lot_step;
double min_lot; 
bool   daily_target_reached = false;
int    last_registered_day = -1;
int    h_ma  = INVALID_HANDLE;
int    h_rsi = INVALID_HANDLE;

// --- ตัวกรองแท่งเทียน / ตลาดวิ่งแรง ---
int      h_atr     = INVALID_HANDLE;
int      h_ma_htf  = INVALID_HANDLE;
int      h_ma_stop = INVALID_HANDLE;   // EMA TF ใหญ่ สำหรับหยุดถัวสวนเทรนด์
int      h_ma_single = INVALID_HANDLE; // EMA TF ใหญ่ สำหรับโหมดไม้เดียว
int      h_pull_ema  = INVALID_HANDLE; // EMA สำหรับรอราคาย่อ
datetime spike_until = 0;
bool     g_calm      = true;
string   g_calm_why  = "";
// โครงสร้างราคา (คำนวณใหม่ทุกแท่งใหม่ของ Struct_Timeframe)
datetime g_st_bar   = 0;
int      g_st_trend = 0;      // 1 ขาขึ้น, -1 ขาลง, 2 ไซด์เวย์, 0 ไม่ชัด
double   g_stH1 = 0, g_stH0 = 0, g_stL1 = 0, g_stL0 = 0;   // H0/L0 = ล่าสุด, H1/L1 = ก่อนหน้า
bool     g_spread_ok = true;   // Spread ไม่กว้าง (ใช้กับไม้แก้เมื่อ Spike_First_Only)

// --- ค่าที่ใช้จริงหลังคูณตาม Lot (คำนวณใน OnInit) ---
double g_scale = 1.0;
double g_FixedTarget, g_MinClose, g_RecProfit, g_SmallProfit, g_RecTrigger, g_SmallTrigger;
double g_EmLot, g_EmProfit, g_DynLot;
double g_BigTrigger, g_BigProfit;

void ComputeScaledSettings()
{
    double base = MathMax(Initial_Lot, min_lot);
    g_scale = Auto_Scale_By_Lot ? base / 0.01 : 1.0;
    double ls = Scale_Loss_Triggers ? g_scale : 1.0;
    g_FixedTarget  = Fixed_Basket_Target     * g_scale;
    g_MinClose     = Min_Close_Profit        * g_scale;
    g_RecProfit    = Recovery_Profit_Target  * g_scale;
    g_SmallProfit  = Small_Profit_Target     * g_scale;
    g_EmProfit     = Emergency_Profit_Target * g_scale;
    g_EmLot        = Emergency_Lot_Threshold * g_scale;
    g_DynLot       = Dynamic_Lot_Threshold   * g_scale;
    g_RecTrigger   = Recovery_Trigger_Loss   * ls;
    g_SmallTrigger = Small_Trigger_Loss      * ls;
    g_BigTrigger   = Big_Trigger_Loss        * ls;
    g_BigProfit    = Big_Profit_Target       * g_scale;
    Print(StringFormat("Scale x%.2f (Lot %.2f): ปิดขั้นต่ำ %.2f | เป้าคงที่ %.2f | ติดลบ>%.0f ปิด %.2f | ติดลบ>%.0f ปิด %.2f",
                       g_scale, base, g_MinClose, g_FixedTarget, g_SmallTrigger, g_SmallProfit, g_RecTrigger, g_RecProfit));
}

// --- Telegram ---
bool   ea_paused      = false;  // หยุดเปิดไม้ใหม่ (สั่งผ่าน /pause)
long   tg_last_update = 0;
bool   tg_ready       = false;

// --- Daily report (Strategy Tester) ---
struct DayRecord
{
    datetime day;
    double   start_balance;
    double   end_balance;
    double   min_equity;
};
DayRecord day_records[];
datetime  rep_day = 0;
double    rep_start_balance = 0;
double    rep_min_equity = 0;

//+------------------------------------------------------------------+
//| OnInit Function                                                  |
//+------------------------------------------------------------------+
int OnInit()
{
    m_symbol.Name(_Symbol);
    lot_step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    min_lot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN); 
    
    if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
    {
        Alert("EA นี้ต้องการบัญชีประเภท Hedging เท่านั้น!");
        return(INIT_FAILED);
    }

    if(Use_Trend_Filter)
    {
        h_ma = iMA(_Symbol, Filter_Timeframe, Trend_MA_Period, 0, MODE_EMA, PRICE_CLOSE);
        if(h_ma == INVALID_HANDLE) { Print("สร้าง EMA ไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_RSI_Filter || Use_Grid_RSI_Filter)
    {
        h_rsi = iRSI(_Symbol, Filter_Timeframe, RSI_Period, PRICE_CLOSE);
        if(h_rsi == INVALID_HANDLE) { Print("สร้าง RSI ไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_HTF_Filter)
    {
        h_ma_htf = iMA(_Symbol, HTF_Timeframe, Trend_MA_Period, 0, MODE_EMA, PRICE_CLOSE);
        if(h_ma_htf == INVALID_HANDLE) { Print("สร้าง EMA TF ใหญ่ไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_Single_Trade && Single_Use_Trend_TF)
    {
        h_ma_single = iMA(_Symbol, Single_Trend_TF, Trend_MA_Period, 0, MODE_EMA, PRICE_CLOSE);
        if(h_ma_single == INVALID_HANDLE) { Print("สร้าง EMA โหมดไม้เดียวไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_Single_Trade && Single_Use_Pullback)
    {
        h_pull_ema = iMA(_Symbol, Pull_TF, Pull_EMA_Period, 0, MODE_EMA, PRICE_CLOSE);
        if(h_pull_ema == INVALID_HANDLE) { Print("สร้าง EMA ย่อไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_Trend_Grid_Stop)
    {
        h_ma_stop = iMA(_Symbol, Trend_Stop_TF, Trend_MA_Period, 0, MODE_EMA, PRICE_CLOSE);
        if(h_ma_stop == INVALID_HANDLE) { Print("สร้าง EMA หยุดถัวไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_HTF_Pullback)
    {
        h_hp_big  = iMA(_Symbol, HP_Big_TF, HP_Big_EMA, 0, MODE_EMA, PRICE_CLOSE);
        h_hp_fast = iMA(_Symbol, HP_Mid_TF, HP_Fast_EMA, 0, MODE_EMA, PRICE_CLOSE);
        h_hp_slow = iMA(_Symbol, HP_Mid_TF, HP_Slow_EMA, 0, MODE_EMA, PRICE_CLOSE);
        if(h_hp_big == INVALID_HANDLE || h_hp_fast == INVALID_HANDLE || h_hp_slow == INVALID_HANDLE)
        { Print("สร้าง EMA H4/M15 ไม่สำเร็จ"); return(INIT_FAILED); }
    }
    if(Use_Volatility_Filter)
    {
        h_atr = iATR(_Symbol, Filter_Timeframe, ATR_Period);
        if(h_atr == INVALID_HANDLE) { Print("สร้าง ATR ไม่สำเร็จ"); return(INIT_FAILED); }
    }

    last_registered_day = -1;
    daily_target_reached = false;

    ComputeScaledSettings();
    ea_paused = GlobalVariableCheck(PauseGV()) && GlobalVariableGet(PauseGV()) > 0.5;
    if(Use_Telegram && !MQLInfoInteger(MQL_TESTER))
    {
        tg_last_update = GlobalVariableCheck(TgGV()) ? (long)GlobalVariableGet(TgGV()) : 0;
        tg_ready = false;
        EventSetTimer(MathMax(2, TG_Poll_Seconds));
        TgSend("✅ " + MQLInfoString(MQL_PROGRAM_NAME) + " (" + _Symbol + ") เริ่มทำงานแล้ว\nพิมพ์ /status ดูสถานะ");
    }
    return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| OnDeinit Function                                                |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
    ObjectDelete(0, "TURBOGOD3_Basket_TP_Buy_Line");
    ObjectDelete(0, "TURBOGOD3_Basket_TP_Sell_Line");
    ObjectDelete(0, SRName("Sup"));
    ObjectDelete(0, SRName("Res"));
    if(h_ma  != INVALID_HANDLE) IndicatorRelease(h_ma);
    if(h_rsi != INVALID_HANDLE) IndicatorRelease(h_rsi);
    if(h_ma_htf != INVALID_HANDLE) IndicatorRelease(h_ma_htf);
    if(h_ma_stop != INVALID_HANDLE) IndicatorRelease(h_ma_stop);
    if(h_ma_single != INVALID_HANDLE) IndicatorRelease(h_ma_single);
    if(h_pull_ema != INVALID_HANDLE) IndicatorRelease(h_pull_ema);
    if(h_atr != INVALID_HANDLE) IndicatorRelease(h_atr);
    if(h_hp_big  != INVALID_HANDLE) IndicatorRelease(h_hp_big);
    if(h_hp_fast != INVALID_HANDLE) IndicatorRelease(h_hp_fast);
    if(h_hp_slow != INVALID_HANDLE) IndicatorRelease(h_hp_slow);
    Comment("");
    EventKillTimer();
    if(Export_Daily_Report && MQLInfoInteger(MQL_TESTER)) WriteDailyReport();
}

//+------------------------------------------------------------------+
//| เก็บสถิติรายวัน: ยอดต้นวัน/ปลายวัน และ Equity ต่ำสุดของวัน          |
//+------------------------------------------------------------------+
void PushDayRecord()
{
    int n = ArraySize(day_records);
    ArrayResize(day_records, n + 1);
    day_records[n].day           = rep_day;
    day_records[n].start_balance = rep_start_balance;
    day_records[n].end_balance   = AccountInfoDouble(ACCOUNT_BALANCE);
    day_records[n].min_equity    = rep_min_equity;
}

void TrackDaily()
{
    datetime now = TimeCurrent();
    datetime d = now - (now % 86400);
    double eq = AccountInfoDouble(ACCOUNT_EQUITY);
    if(d != rep_day)
    {
        if(rep_day != 0) PushDayRecord();
        rep_day = d;
        rep_start_balance = AccountInfoDouble(ACCOUNT_BALANCE);
        rep_min_equity = eq;
    }
    if(eq < rep_min_equity) rep_min_equity = eq;
}

void WriteDailyReport()
{
    if(rep_day != 0) PushDayRecord();
    string name = "POSEIDON_TURBOGOD3_daily_" + _Symbol + ".csv";
    int fh = FileOpen(name, FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ',');
    if(fh == INVALID_HANDLE) { Print("เขียนรายงานรายวันไม่สำเร็จ: ", GetLastError()); return; }
    FileWrite(fh, "date", "start_balance", "end_balance", "closed_profit", "min_equity", "worst_floating");
    for(int i = 0; i < ArraySize(day_records); i++)
    {
        FileWrite(fh, TimeToString(day_records[i].day, TIME_DATE),
                  DoubleToString(day_records[i].start_balance, 2),
                  DoubleToString(day_records[i].end_balance, 2),
                  DoubleToString(day_records[i].end_balance - day_records[i].start_balance, 2),
                  DoubleToString(day_records[i].min_equity, 2),
                  DoubleToString(day_records[i].min_equity - day_records[i].start_balance, 2));
    }
    FileClose(fh);
    Print("บันทึกรายงานรายวันแล้ว: Common\\Files\\", name, " (", ArraySize(day_records), " วัน)");
}

//+------------------------------------------------------------------+
//| อ่านค่า Indicator จากแท่งที่ปิดแล้ว (แท่งก่อนหน้า)                 |
//+------------------------------------------------------------------+
bool GetIndicatorValue(int handle, double &value)
{
    if(handle == INVALID_HANDLE) return false;
    double buf[];
    if(CopyBuffer(handle, 0, 1, 1, buf) != 1) return false;
    value = buf[0];
    return true;
}

//+------------------------------------------------------------------+
//| ไม้แรก: ดูเทรนด์ (EMA) + รอย่อตัว (RSI) ก่อนเข้า                    |
//+------------------------------------------------------------------+
double HPBuf(int h, int shift)
{
    double b[1];
    if(h == INVALID_HANDLE || CopyBuffer(h, 0, shift, 1, b) != 1) return 0;
    return b[0];
}

// 🧭 H4 + M15 ตามเทรนด์ + รอย่อ: 1 = ทิศเดียวกัน (อัปเดต g_hp_big / g_hp_mid)
bool HTFPullbackSignal(ENUM_POSITION_TYPE pos_type)
{
    double eb = HPBuf(h_hp_big, 1), cb = iClose(_Symbol, HP_Big_TF, 1);
    g_hp_big = (eb <= 0 || cb <= 0) ? 0 : (cb > eb ? 1 : (cb < eb ? -1 : 0));
    double f = HPBuf(h_hp_fast, 1), sl = HPBuf(h_hp_slow, 1);
    g_hp_mid = (f <= 0 || sl <= 0) ? 0 : (f > sl ? 1 : (f < sl ? -1 : 0));
    int dir = (pos_type == POSITION_TYPE_BUY) ? 1 : -1;
    if(g_hp_big != dir || g_hp_mid != dir) return false;

    // ปิดตะกร้าแล้ว -> รอแท่ง TF เล็กใหม่ก่อน (ไม่เปิดซ้ำในแท่งเดียวกับที่ปิด)
    int ps = PeriodSeconds(HP_Turn_TF);
    datetime b0 = iTime(_Symbol, HP_Turn_TF, 0);
    if(g_last_close > 0 && ps > 0 && b0 <= g_last_close - (g_last_close % ps)) return false;

    // 🎣 ย่อ: ภายใน N แท่ง M15 ล่าสุด ราคาเคยลงมาแตะโซน EMA เร็ว (Buy) / ขึ้นไปแตะ (Sell)
    double fast0 = HPBuf(h_hp_fast, 0), slow0 = HPBuf(h_hp_slow, 0);
    if(fast0 <= 0 || slow0 <= 0) return false;
    bool touched = false;
    for(int i = 0; i < MathMax(1, HP_Touch_Bars); i++)
    {
        double lo = iLow(_Symbol, HP_Mid_TF, i), hi = iHigh(_Symbol, HP_Mid_TF, i);
        if(dir == 1  && lo > 0 && lo <= fast0 + HP_Zone_USD) { touched = true; break; }
        if(dir == -1 && hi > 0 && hi >= fast0 - HP_Zone_USD) { touched = true; break; }
    }
    if(!touched) return false;
    // ไม่หลุด EMA ช้า (หลุดแล้ว = ไม่ใช่แค่ย่อ)
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    if(dir == 1  && bid < slow0) return false;
    if(dir == -1 && bid > slow0) return false;
    if(HP_Need_Turn)
    {
        double o = iOpen(_Symbol, HP_Turn_TF, 1), c = iClose(_Symbol, HP_Turn_TF, 1);
        if(o <= 0 || c <= 0) return false;
        if(dir == 1  && c <= o) return false;
        if(dir == -1 && c >= o) return false;
    }
    return true;
}

bool EntrySignal(ENUM_POSITION_TYPE pos_type)
{
    if(Entry_Candle_Only)
    {
        // ⚡ เปิดตามสีแท่งที่ปิดล่าสุดเท่านั้น
        double o = iOpen(_Symbol, Filter_Timeframe, 1), c = iClose(_Symbol, Filter_Timeframe, 1);
        if(o <= 0 || c <= 0) return false;
        bool ok = (pos_type == POSITION_TYPE_BUY) ? (c > o) : (c < o);
        if(ok && Use_Entry_Confirm2)
        {
            // 🕯️ แท่ง TF ที่ 2 (เช่น M5) ที่ปิดล่าสุด ต้องสีเดียวกันด้วย ไม่งั้นรอ
            double o5 = iOpen(_Symbol, Entry_Confirm2_TF, 1), c5 = iClose(_Symbol, Entry_Confirm2_TF, 1);
            if(o5 <= 0 || c5 <= 0) return false;
            ok = (pos_type == POSITION_TYPE_BUY) ? (c5 > o5) : (c5 < o5);
        }
        if(ok && g_quiet_strict)
        {
            // 🌙 ช่วงเทรดน้อย: เทรนด์ Trend2_TF ต้องไปทางเดียวกัน + แท่งก่อนหน้าสีเดียวกัน (2 แท่งติด)
            int tq = StructTrendTF(Trend2_TF);
            if(pos_type == POSITION_TYPE_BUY  && tq != 1)  return false;
            if(pos_type == POSITION_TYPE_SELL && tq != -1) return false;
            double o2 = iOpen(_Symbol, Filter_Timeframe, 2), c2 = iClose(_Symbol, Filter_Timeframe, 2);
            if(o2 <= 0 || c2 <= 0) return false;
            if(pos_type == POSITION_TYPE_BUY  && c2 <= o2) return false;
            if(pos_type == POSITION_TYPE_SELL && c2 >= o2) return false;
        }
        return ok;
    }
    if(Use_Post_Close_Wait && g_last_close > 0)
    {
        int since = (int)(TimeCurrent() - g_last_close);
        // ตะกร้าใหญ่ = ตลาดเพิ่งผันผวนหนัก -> พักนานขึ้น
        if(g_close_orders >= Post_Big_Orders && since < Post_Big_Wait_Min * 60) return false;
        // รอราคาย่อก่อน: Buy ถูกกว่าราคาที่ปิด / Sell แพงกว่า (หมดเวลาแล้วไม่ต้องรอ)
        if(Post_Pullback_USD > 0 && g_close_price > 0 && since < Post_Pullback_Max_Min * 60)
        {
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            if(pos_type == POSITION_TYPE_BUY  && bid > g_close_price - Post_Pullback_USD) return false;
            if(pos_type == POSITION_TYPE_SELL && bid < g_close_price + Post_Pullback_USD) return false;
        }
    }
    if(Use_HTF_Pullback) return HTFPullbackSignal(pos_type);
    if(Use_Trend_Candle_Entry)
    {
        // รอให้แท่งที่ปิดกำไรจบก่อน (ไม่เปิดในแท่งเดียวกับที่ปิด)
        int ps = PeriodSeconds(Trend_Candle_TF);
        datetime b0 = iTime(_Symbol, Trend_Candle_TF, 0);
        if(g_last_close > 0 && ps > 0 && b0 <= g_last_close - (g_last_close % ps)) return false;
        // เทรนด์จากยอด/ก้น: ขึ้น=Buy เท่านั้น, ลง=Sell เท่านั้น, ไซด์เวย์=ตามสีแท่ง, ไม่ชัด=ไม่เปิด
        UpdateStructure();
        if(g_st_trend == 0) return false;
        if(g_st_trend == 1  && pos_type != POSITION_TYPE_BUY)  return false;
        if(g_st_trend == -1 && pos_type != POSITION_TYPE_SELL) return false;
        if(Use_Trend2)
        {
            // TF ใหญ่ต้องไม่สวนทาง: ขึ้น = ห้าม Sell, ลง = ห้าม Buy (ไซด์เวย์/ไม่ชัด ผ่าน)
            int t2 = StructTrendTF(Trend2_TF);
            if(t2 == 1  && pos_type == POSITION_TYPE_SELL) return false;
            if(t2 == -1 && pos_type == POSITION_TYPE_BUY)  return false;
        }
        if(g_quiet_strict)
        {
            // 🌙 ช่วงเทรดน้อย: H1 ต้องไปทางเดียวกัน + แท่งยืนยัน 2 แท่งติดกัน
            int tq = StructTrendTF(Trend2_TF);
            if(pos_type == POSITION_TYPE_BUY  && tq != 1)  return false;
            if(pos_type == POSITION_TYPE_SELL && tq != -1) return false;
            double o2 = iOpen(_Symbol, Trend_Candle_TF, 2), c2 = iClose(_Symbol, Trend_Candle_TF, 2);
            if(o2 <= 0 || c2 <= 0) return false;
            if(pos_type == POSITION_TYPE_BUY  && c2 <= o2) return false;
            if(pos_type == POSITION_TYPE_SELL && c2 >= o2) return false;
        }
        double o = iOpen(_Symbol, Trend_Candle_TF, 1), c = iClose(_Symbol, Trend_Candle_TF, 1);
        if(o <= 0 || c <= 0) return false;
        return (pos_type == POSITION_TYPE_BUY) ? (c > o) : (c < o);
    }
    // ใช้แนวรับ/ต้าน: ไม่เช็ค EMA TF เล็ก (ราคาถึงแนวมักอยู่ฝั่งตรงข้าม EMA เสมอ จะขัดกัน)
    if(Use_Structure_Filter && !StructureAllows(pos_type)) return false;
    if(Use_Trend_Filter && !(Use_SR_Filter && SR_Skip_Trend) && !Use_Structure_Filter)
    {
        // แท่งที่ปิดแล้ว N แท่งล่าสุด ต้องปิดอยู่ฝั่งเดียวกับ EMA ทั้งหมด
        int nb = MathMax(1, Confirm_Bars);
        double mab[];
        if(CopyBuffer(h_ma, 0, 1, nb, mab) != nb) return false;
        for(int k = 0; k < nb; k++) // mab[0] = แท่งเก่าสุด, mab[nb-1] = แท่งล่าสุด
        {
            double c = iClose(_Symbol, Filter_Timeframe, nb - k);
            if(c <= 0) return false;
            if(pos_type == POSITION_TYPE_BUY  && c <= mab[k]) return false;
            if(pos_type == POSITION_TYPE_SELL && c >= mab[k]) return false;
        }
    }
    if(Use_Candle_Confirm)
    {
        // แท่งที่ปิดล่าสุดต้องเป็นแท่งตามทิศ
        double o = iOpen(_Symbol, Filter_Timeframe, 1);
        double c = iClose(_Symbol, Filter_Timeframe, 1);
        if(pos_type == POSITION_TYPE_BUY  && c <= o) return false;
        if(pos_type == POSITION_TYPE_SELL && c >= o) return false;
    }
    if(Use_HTF_Filter && !Use_Structure_Filter)
    {
        // เทรนด์ TF ใหญ่ต้องไปทางเดียวกัน
        double mh;
        if(!GetIndicatorValue(h_ma_htf, mh)) return false;
        double ch = iClose(_Symbol, HTF_Timeframe, 1);
        if(ch <= 0) return false;
        if(pos_type == POSITION_TYPE_BUY  && ch <= mh) return false;
        if(pos_type == POSITION_TYPE_SELL && ch >= mh) return false;
    }
    if(Use_RSI_Filter)
    {
        double rsi;
        if(!GetIndicatorValue(h_rsi, rsi)) return false;
        if(pos_type == POSITION_TYPE_BUY  && rsi > RSI_Buy_Below)  return false;
        if(pos_type == POSITION_TYPE_SELL && rsi < RSI_Sell_Above) return false;
    }
    if(Use_SR_Filter)
    {
        // Buy เฉพาะตอนราคาอยู่ใกล้แนวรับ / Sell เฉพาะตอนใกล้แนวต้าน
        double sup, res;
        if(!GetSR(sup, res)) return false;
        if(pos_type == POSITION_TYPE_BUY  && MathAbs(SymbolInfoDouble(_Symbol, SYMBOL_BID) - sup) > SR_Zone_USD) return false;
        if(pos_type == POSITION_TYPE_SELL && MathAbs(SymbolInfoDouble(_Symbol, SYMBOL_ASK) - res) > SR_Zone_USD) return false;
    }
    return true;
}

//+------------------------------------------------------------------+
//| แนวรับ = จุดต่ำสุด, แนวต้าน = จุดสูงสุด ของ N แท่งที่ปิดแล้ว         |
//+------------------------------------------------------------------+
string SRName(string side) { return MQLInfoString(MQL_PROGRAM_NAME) + "_SR_" + side; }

//+------------------------------------------------------------------+
//| 📐 โครงสร้างราคา: หายอด/ก้น 2 ชุดล่าสุด แล้วดูว่าขึ้น/ลง/ไซด์เวย์   |
//+------------------------------------------------------------------+
bool IsSwingHigh(int i, int n)
{
    double h = iHigh(_Symbol, Struct_Timeframe, i);
    for(int k = 1; k <= n; k++)
        if(iHigh(_Symbol, Struct_Timeframe, i - k) >= h || iHigh(_Symbol, Struct_Timeframe, i + k) > h) return false;
    return true;
}
bool IsSwingLow(int i, int n)
{
    double l = iLow(_Symbol, Struct_Timeframe, i);
    for(int k = 1; k <= n; k++)
        if(iLow(_Symbol, Struct_Timeframe, i - k) <= l || iLow(_Symbol, Struct_Timeframe, i + k) < l) return false;
    return true;
}

void UpdateStructure()
{
    datetime bt = iTime(_Symbol, Struct_Timeframe, 0);
    if(bt == g_st_bar) return;
    int n = MathMax(1, Struct_Swing_Bars);
    int maxb = MathMin(Struct_Lookback, iBars(_Symbol, Struct_Timeframe) - n - 1);
    double hs[2], ls[2];
    int nh = 0, nl = 0;
    for(int i = n + 1; i <= maxb && (nh < 2 || nl < 2); i++)   // เริ่มจากแท่งที่มีแท่งปิดแล้วครบด้านขวา
    {
        if(nh < 2 && IsSwingHigh(i, n)) hs[nh++] = iHigh(_Symbol, Struct_Timeframe, i);
        if(nl < 2 && IsSwingLow(i, n))  ls[nl++] = iLow(_Symbol, Struct_Timeframe, i);
    }
    if(nh < 2 || nl < 2) { g_st_trend = 0; return; }   // ข้อมูลยังไม่พอ ลองใหม่ tick ถัดไป
    g_st_bar = bt;
    g_stH0 = hs[0]; g_stH1 = hs[1]; g_stL0 = ls[0]; g_stL1 = ls[1];
    double e = Struct_Equal_USD;
    bool hh = g_stH0 > g_stH1 + e, lh = g_stH0 < g_stH1 - e;
    bool hl = g_stL0 > g_stL1 + e, ll = g_stL0 < g_stL1 - e;
    bool eqh = !hh && !lh, eql = !hl && !ll;
    if(hh && hl)        g_st_trend = 1;
    else if(lh && ll)   g_st_trend = -1;
    else if(eqh && eql) g_st_trend = 2;
    else if(hh && eql)  g_st_trend = 1;    // ยอดสูงขึ้น ก้นเท่าเดิม = ยังเอียงขึ้น
    else if(ll && eqh)  g_st_trend = -1;   // ก้นต่ำลง ยอดเท่าเดิม = ยังเอียงลง
    else if(hl && eqh)  g_st_trend = 1;
    else if(lh && eql)  g_st_trend = -1;
    else                g_st_trend = 0;    // ยอดสูงขึ้นแต่ก้นต่ำลง (หรือกลับกัน) = ไม่ชัด
}

// เทรนด์จากยอด/ก้นของ TF ใดก็ได้ (1 ขึ้น, -1 ลง, 2 ไซด์เวย์, 0 ไม่ชัด) - คำนวณใหม่ทุกแท่งใหม่
int StructTrendTF(ENUM_TIMEFRAMES tf)
{
    static datetime last_bar = 0; static int last_tf = -1; static int last_tr = 0;
    datetime bt = iTime(_Symbol, tf, 0);
    if(bt == last_bar && (int)tf == last_tf) return last_tr;
    int n = MathMax(1, Struct_Swing_Bars);
    int maxb = MathMin(Struct_Lookback, iBars(_Symbol, tf) - n - 1);
    double hs[2], ls[2]; int nh = 0, nl = 0;
    for(int i = n + 1; i <= maxb && (nh < 2 || nl < 2); i++)
    {
        double h = iHigh(_Symbol, tf, i), l = iLow(_Symbol, tf, i);
        bool sh = true, sl = true;
        for(int k = 1; k <= n; k++)
        {
            if(iHigh(_Symbol, tf, i - k) >= h || iHigh(_Symbol, tf, i + k) > h) sh = false;
            if(iLow(_Symbol, tf, i - k) <= l || iLow(_Symbol, tf, i + k) < l)   sl = false;
        }
        if(nh < 2 && sh) hs[nh++] = h;
        if(nl < 2 && sl) ls[nl++] = l;
    }
    if(nh < 2 || nl < 2) return 0;
    double e = Struct_Equal_USD;
    bool hh = hs[0] > hs[1] + e, lh = hs[0] < hs[1] - e, hl = ls[0] > ls[1] + e, ll = ls[0] < ls[1] - e;
    bool eqh = !hh && !lh, eql = !hl && !ll;
    int tr = 0;
    if((hh && hl) || (hh && eql) || (hl && eqh))      tr = 1;
    else if((lh && ll) || (ll && eqh) || (lh && eql)) tr = -1;
    else if(eqh && eql)                               tr = 2;
    last_bar = bt; last_tf = (int)tf; last_tr = tr;
    return tr;
}

string StructText()
{
    switch(g_st_trend)
    {
        case 1:  return "ขาขึ้น (ยอด/ก้นสูงขึ้น) -> Buy ตอนย่อ";
        case -1: return "ขาลง (ยอด/ก้นต่ำลง) -> Sell ตอนเด้ง";
        case 2:  return "ไซด์เวย์ -> Buy ที่ก้น / Sell ที่ยอด";
    }
    return "ไม่ชัด -> รอก่อน";
}

bool StructureAllows(ENUM_POSITION_TYPE pos_type)
{
    UpdateStructure();
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double top = MathMax(g_stH0, g_stH1), bot = MathMin(g_stL0, g_stL1);
    double mid = (g_stH0 + g_stL0) / 2.0;   // กลางกรอบล่าสุด
    if(g_st_trend == 1)    // ขาขึ้น: Buy เฉพาะตอนราคาย่อลงมาครึ่งล่างของกรอบล่าสุด
        return pos_type == POSITION_TYPE_BUY && bid <= mid;
    if(g_st_trend == -1)   // ขาลง: Sell เฉพาะตอนราคาเด้งขึ้นมาครึ่งบน
        return pos_type == POSITION_TYPE_SELL && bid >= mid;
    if(g_st_trend == 2)    // ไซด์เวย์: Buy ใกล้ก้น / Sell ใกล้ยอด
    {
        if(pos_type == POSITION_TYPE_BUY)  return MathAbs(bid - bot) <= Struct_Zone_USD;
        return MathAbs(bid - top) <= Struct_Zone_USD;
    }
    return false;
}

bool GetSR(double &sup, double &res)
{
    int n  = MathMax(2, SR_Lookback);
    int lo = iLowest(_Symbol, SR_Timeframe, MODE_LOW, n, 1);
    int hi = iHighest(_Symbol, SR_Timeframe, MODE_HIGH, n, 1);
    if(lo < 0 || hi < 0) return false;
    sup = iLow(_Symbol, SR_Timeframe, lo);
    res = iHigh(_Symbol, SR_Timeframe, hi);
    return (sup > 0 && res > 0);
}

void DrawSR()
{
    if(!Use_SR_Filter || !SR_Draw) return;
    double sup, res;
    if(!GetSR(sup, res)) return;
    string names[2]  = {SRName("Sup"), SRName("Res")};
    double prices[2] = {sup, res};
    color  cols[2]   = {clrMediumPurple, clrSilver};
    string txt[2]    = {"แนวรับ", "แนวต้าน"};
    for(int k = 0; k < 2; k++)
    {
        if(ObjectFind(0, names[k]) < 0)
        {
            ObjectCreate(0, names[k], OBJ_HLINE, 0, 0, prices[k]);
            ObjectSetInteger(0, names[k], OBJPROP_COLOR, cols[k]);
            ObjectSetInteger(0, names[k], OBJPROP_WIDTH, 2);
            ObjectSetInteger(0, names[k], OBJPROP_SELECTABLE, false);
            ObjectSetString(0, names[k], OBJPROP_TEXT, txt[k]);
        }
        else ObjectSetDouble(0, names[k], OBJPROP_PRICE, prices[k]);
    }
}

//+------------------------------------------------------------------+
//| ตลาดสงบพอจะเปิดไม้ไหม: Spread ไม่กว้าง + ไม่มีแท่งวิ่งแรงผิดปกติ     |
//| ถ้าเจอแท่งยาวเกิน ATR x Max_Candle_ATR จะพักเปิดไม้ตาม Cooldown       |
//+------------------------------------------------------------------+
bool MarketCalm(string &why)
{
    why = "";
    g_spread_ok = true;
    if(Max_Spread_USD > 0)
    {
        double spr = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
        if(spr > Max_Spread_USD)
        {
            why = StringFormat("Spread กว้าง %.2f (เกิน %.2f)", spr, Max_Spread_USD);
            g_spread_ok = false;
            return false;
        }
    }
    if(!Use_Volatility_Filter) return true;

    double atr;
    if(!GetIndicatorValue(h_atr, atr) || atr <= 0) return true;
    double r1 = iHigh(_Symbol, Filter_Timeframe, 1) - iLow(_Symbol, Filter_Timeframe, 1); // แท่งที่ปิดล่าสุด
    double r0 = iHigh(_Symbol, Filter_Timeframe, 0) - iLow(_Symbol, Filter_Timeframe, 0); // แท่งที่กำลังวิ่ง
    double limit = Max_Candle_ATR * atr;
    if(r1 > limit || r0 > limit)
        spike_until = TimeCurrent() + Spike_Cooldown_Min * 60;

    if(TimeCurrent() < spike_until)
    {
        int mins = (int)((spike_until - TimeCurrent()) / 60) + 1;
        why = StringFormat("ตลาดวิ่งแรง (แท่ง %.2f > %.2f) รออีก ~%d นาที", MathMax(r0, r1), limit, mins);
        return false;
    }
    return true;
}

//+------------------------------------------------------------------+
//| ไม้แก้: เปิดเฉพาะตอนราคาลง/ขึ้นสุดโต่ง (RSI)                       |
//+------------------------------------------------------------------+
// เทรนด์ใหญ่สวนทางชุดไม้แรงเกินไหม (Buy ติด แต่ราคาอยู่ใต้ EMA เกิน X$ / Sell ติด แต่ราคาอยู่เหนือ EMA เกิน X$)
bool TrendAgainst(ENUM_POSITION_TYPE pos_type)
{
    if(!Use_Trend_Grid_Stop) return false;
    double ma;
    if(!GetIndicatorValue(h_ma_stop, ma) || ma <= 0) return false;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    if(pos_type == POSITION_TYPE_BUY)  return (ma - bid) > Trend_Stop_Min_USD;
    return (bid - ma) > Trend_Stop_Min_USD;
}

bool GridSignal(ENUM_POSITION_TYPE pos_type)
{
    if(TrendAgainst(pos_type)) return false;   // 🛑 สวนเทรนด์ใหญ่แรง: หยุดถัว
    if(!Use_Grid_RSI_Filter) return true;
    double rsi;
    if(!GetIndicatorValue(h_rsi, rsi)) return false;
    if(pos_type == POSITION_TYPE_BUY  && rsi > Grid_RSI_Buy_Below)  return false;
    if(pos_type == POSITION_TYPE_SELL && rsi < Grid_RSI_Sell_Above) return false;
    return true;
}

//+------------------------------------------------------------------+
//| TELEGRAM: /status /pause /resume /closeall                       |
//+------------------------------------------------------------------+
string PauseGV() { return "POSEIDON_PAUSE_" + _Symbol + "_" + IntegerToString((long)Magic_Buy); }
string TgGV()    { return "POSEIDON_TG_"    + _Symbol + "_" + IntegerToString((long)Magic_Buy); }

void SetPaused(bool p)
{
    ea_paused = p;
    GlobalVariableSet(PauseGV(), p ? 1.0 : 0.0);
}

string UrlEncode(string s)
{
    uchar b[];
    int n = StringToCharArray(s, b, 0, WHOLE_ARRAY, CP_UTF8) - 1; // ไม่เอาตัวปิดท้าย \0
    string out = "";
    for(int i = 0; i < n; i++)
    {
        uchar c = b[i];
        if((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
           c == '-' || c == '_' || c == '.' || c == '~')
            out += CharToString(c);
        else
            out += StringFormat("%%%02X", c);
    }
    return out;
}

bool TgRequest(string method, string params, string &response)
{
    if(TG_Bot_Token == "") return false;
    string url = "https://api.telegram.org/bot" + TG_Bot_Token + "/" + method;
    char data[], result[];
    string rh;
    StringToCharArray(params, data, 0, StringLen(params));
    ResetLastError();
    int code = WebRequest("POST", url, "Content-Type: application/x-www-form-urlencoded\r\n", 5000, data, result, rh);
    if(code == -1)
    {
        static datetime warned = 0;
        if(TimeLocal() - warned > 600)
        {
            Print("Telegram: WebRequest ไม่ได้ (error ", GetLastError(),
                  ") -> เพิ่ม https://api.telegram.org ใน Tools > Options > Expert Advisors > Allow WebRequest");
            warned = TimeLocal();
        }
        return false;
    }
    response = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
    return (code == 200);
}

void TgSend(string text, string chat = "")
{
    if(!Use_Telegram || MQLInfoInteger(MQL_TESTER)) return;
    if(chat == "") chat = TG_Chat_ID;
    if(chat == "") return;
    string resp;
    TgRequest("sendMessage", "chat_id=" + chat + "&text=" + UrlEncode(text), resp);
}

// อ่านค่าหลัง key ใน JSON (ตัวเลข หรือข้อความในเครื่องหมายคำพูด)
string JsonValueAfter(string json, string key, int from, int &pos)
{
    pos = StringFind(json, key, from);
    if(pos < 0) return "";
    int len = StringLen(json);
    int i = pos + StringLen(key);
    if(i < len && StringGetCharacter(json, i) == '"')
    {
        int start = ++i;
        while(i < len)
        {
            ushort ch = StringGetCharacter(json, i);
            if(ch == '\\') { i += 2; continue; }
            if(ch == '"') break;
            i++;
        }
        return StringSubstr(json, start, i - start);
    }
    int start = i;
    while(i < len)
    {
        ushort ch = StringGetCharacter(json, i);
        if(!((ch >= '0' && ch <= '9') || ch == '-')) break;
        i++;
    }
    return StringSubstr(json, start, i - start);
}

string StatusText()
{
    int nb = 0, ns = 0;
    double lb = 0, ls = 0, pb = 0, ps = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!m_position.SelectByIndex(i) || m_position.Symbol() != _Symbol) continue;
        double pr = m_position.Profit() + m_position.Swap() + m_position.Commission();
        if(PMagic() == Magic_Buy && m_position.PositionType() == POSITION_TYPE_BUY)
        { nb++; lb += m_position.Volume(); pb += pr; }
        if(PMagic() == Magic_Sell && m_position.PositionType() == POSITION_TYPE_SELL)
        { ns++; ls += m_position.Volume(); ps += pr; }
    }
    string s = StringFormat("📊 %s (%s)\nสถานะ: %s\n", MQLInfoString(MQL_PROGRAM_NAME), _Symbol,
                            ea_paused ? "⏸ หยุดพัก" : "▶️ ทำงาน");
    if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) s += "⚠️ ปุ่ม Algo Trading ปิดอยู่\n";
    s += StringFormat("Balance: %.2f\nEquity: %.2f\n", AccountInfoDouble(ACCOUNT_BALANCE), AccountInfoDouble(ACCOUNT_EQUITY));
    s += StringFormat("BUY: %d ไม้ (%.2f lot) กำไรค้าง %.2f\n", nb, lb, pb);
    s += StringFormat("SELL: %d ไม้ (%.2f lot) กำไรค้าง %.2f", ns, ls, ps);
    return s;
}

void TgHandle(string chat, string text)
{
    if(TG_Chat_ID == "")
    {
        TgSend("Chat ID ของคุณคือ " + chat + "\nนำเลขนี้ไปใส่ช่อง TG_Chat_ID ในการตั้งค่า EA", chat);
        return;
    }
    if(chat != TG_Chat_ID) return; // รับคำสั่งเฉพาะเจ้าของเท่านั้น

    StringToLower(text);
    int at = StringFind(text, "@");
    if(at > 0) text = StringSubstr(text, 0, at);
    StringTrimLeft(text);
    StringTrimRight(text);

    string name = MQLInfoString(MQL_PROGRAM_NAME) + " (" + _Symbol + ")";
    if(text == "/status" || text == "/start")
        TgSend(StatusText());
    else if(text == "/pause")
    {
        SetPaused(true);
        TgSend("⏸ " + name + " หยุดเปิดไม้ใหม่แล้ว\n(ไม้ที่มีอยู่ยังปิดกำไรตามปกติ)\nพิมพ์ /resume เพื่อเทรดต่อ");
    }
    else if(text == "/resume")
    {
        SetPaused(false);
        TgSend("▶️ " + name + " กลับมาเทรดต่อแล้ว");
    }
    else if(text == "/closeall")
    {
        SetPaused(true);
        CloseAllPositions();
        TgSend("🛑 " + name + " ปิดทุกไม้และหยุดพักแล้ว\nพิมพ์ /resume เพื่อเทรดต่อ\n\n" + StatusText());
    }
    else
        TgSend("คำสั่งที่ใช้ได้:\n/status ดูสถานะ\n/pause หยุดเปิดไม้ใหม่\n/resume เทรดต่อ\n/closeall ปิดทุกไม้แล้วหยุด");
}

void TgPoll()
{
    string params = "timeout=0";
    if(tg_last_update > 0) params += "&offset=" + IntegerToString(tg_last_update + 1);
    string resp;
    if(!TgRequest("getUpdates", params, resp)) return;

    int p = 0;
    while(true)
    {
        int pos;
        string uid = JsonValueAfter(resp, "\"update_id\":", p, pos);
        if(uid == "") break;
        int next = StringFind(resp, "\"update_id\":", pos + 1);
        string seg = (next < 0) ? StringSubstr(resp, pos) : StringSubstr(resp, pos, next - pos);
        p = pos + 1;

        long id = StringToInteger(uid);
        if(id <= tg_last_update) continue;
        tg_last_update = id;
        GlobalVariableSet(TgGV(), (double)tg_last_update);
        if(!tg_ready) continue; // ข้ามข้อความเก่าที่ค้างอยู่ตอนเพิ่งเปิด EA

        int tmp;
        string chat = JsonValueAfter(seg, "\"chat\":{\"id\":", 0, tmp);
        string text = JsonValueAfter(seg, "\"text\":", 0, tmp);
        if(chat != "" && text != "") TgHandle(chat, text);
    }
    tg_ready = true;
}

void OnTimer()
{
    if(Use_Telegram && !MQLInfoInteger(MQL_TESTER)) TgPoll();
}

//+------------------------------------------------------------------+
//| โหมดกู้คืน: เก็บยอดติดลบหนักสุดของแต่ละชุดใน Global Variable        |
//| (ไม่หายแม้ปิด-เปิด MT5 หรือใส่ EA ใหม่)                            |
//+------------------------------------------------------------------+
string WFName(ulong magic_num)
{
    // magic 0 = ชุดรวม Buy+Sell -> ผูกกับ Magic_Buy ของ EA ตัวนี้ จะได้ไม่ปนกับ EA ตัวอื่น
    if(magic_num == 0) return "POSEIDON_WF_" + _Symbol + "_ALL_" + IntegerToString((long)Magic_Buy);
    return "POSEIDON_WF_" + _Symbol + "_" + IntegerToString((long)magic_num);
}
double GetWorstFloat(ulong magic_num)
{
    string n = WFName(magic_num);
    return GlobalVariableCheck(n) ? GlobalVariableGet(n) : 0.0;
}
void SetWorstFloat(ulong magic_num, double v)
{
    GlobalVariableSet(WFName(magic_num), v);
    if(v == 0) GlobalVariableSet(WFName(magic_num) + "_pk", 0); // เริ่มชุดใหม่ ล้างกำไรสูงสุดของ Trailing
}
double GetTrailPeak(ulong k) { string n = WFName(k) + "_pk"; return GlobalVariableCheck(n) ? GlobalVariableGet(n) : 0.0; }
void   SetTrailPeak(ulong k, double v) { GlobalVariableSet(WFName(k) + "_pk", v); }

// 📦 เป้าโตตาม Lot: ราคาเลยจุดคุ้มทุน Lot_Target_USD -> กำไร = Lot รวม x ระยะ x มูลค่าต่อ $1 ต่อ 1 Lot
double LotTarget(double total_lot)
{
    double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    double per_usd = (ts > 0) ? tv / ts : 100.0;
    return MathMax(total_lot * Lot_Target_USD * per_usd, g_MinClose);
}
// คืนค่าเป้ากำไรของโหมดกู้คืน (-1 = ไม่อยู่ในโหมดกู้คืน)
// ติดลบเกิน 1000 -> รอ +100 / ติดลบเกิน 100 -> รอ +2
// 🪜 เป้าขั้นบันได: Lot รวม 0.01 = 300, 0.02 = 350, 0.03 = 400 ... (เพิ่ม Ladder_Step ทุก 0.01 lot)
double LadderTarget(double total_lot)
{
    double n = MathMax(1.0, MathRound(total_lot / 0.01));
    return Ladder_Base + Ladder_Step * (n - 1.0);
}

double GetRecoveryTarget(ulong magic_num)
{
    if(Use_Ladder_Target) return -1; // ใช้เป้าขั้นบันไดอย่างเดียว ไม่ใช้โหมดกู้คืน
    double w = GetWorstFloat(magic_num);
    if(Use_Big_Recovery    && w <= -g_BigTrigger) return g_BigProfit;
    if(Use_Small_Recovery  && w <= -g_SmallTrigger)    return g_SmallProfit;
    return -1;
}
bool RecoveryMode(ulong magic_num)
{
    return GetRecoveryTarget(magic_num) > 0;
}

//+------------------------------------------------------------------+
//| แสดงสถานะที่มุมซ้ายบนของกราฟ: EA กำลังรออะไรอยู่                   |
//+------------------------------------------------------------------+
void ShowStatus()
{
    if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return;

    string tf = EnumToString(Filter_Timeframe);
    StringReplace(tf, "PERIOD_", "");
    string s = MQLInfoString(MQL_PROGRAM_NAME) + "\n";
    if(ea_paused) s += "⏸ หยุดพัก (สั่งผ่าน Telegram) - ไม่เปิดไม้ใหม่\n";
    s += StringFormat("Lot เริ่ม %.2f (x%.0f): ปิดขั้นต่ำ %.2f | ติดลบ>%.0f ปิด %.2f | ติดลบ>%.0f ปิด %.2f\n",
                      MathMax(Initial_Lot, min_lot), g_scale, g_MinClose, g_SmallTrigger, g_SmallProfit, g_RecTrigger, g_RecProfit);
    if(Use_Volatility_Filter || Max_Spread_USD > 0)
        s += g_calm ? "ตลาด: ปกติ พร้อมเปิดไม้\n"
             : "ตลาด: " + g_calm_why + ((Spike_First_Only && g_spread_ok) ? " -> งดไม้แรก (ไม้แก้เปิดต่อได้)\n" : " -> งดเปิดไม้\n");
    if(Use_Single_Trade && Single_Use_Pullback)
        s += StringFormat("🎣 เข้าไม้: รอราคาย่อแตะ EMA%d (%s)%s\n", Pull_EMA_Period,
                          StringSubstr(EnumToString(Pull_TF), 7), Pull_Need_Engulf ? " + แท่งกลืนกิน" : " + แท่งตามทิศ");
    if(Use_Single_Trade)
        s += StringFormat("🎯 โหมดไม้เดียว: ไม่ถัว | SL %s (%.1f-%.1f$) | TP = SL x %.1f\n",
                          Single_SL_Swing ? "ใต้ก้น/เหนือยอด" : DoubleToString(Single_SL_USD, 1) + "$",
                          Single_SL_Min_USD, Single_SL_Max_USD, Single_RR);
    if(Use_Structure_Filter)
    {
        UpdateStructure();
        string tfx = EnumToString(Struct_Timeframe);
        StringReplace(tfx, "PERIOD_", "");
        s += StringFormat("โครงสร้าง %s: %s\n   ยอด %.2f -> %.2f | ก้น %.2f -> %.2f\n", tfx, StructText(),
                          g_stH1, g_stH0, g_stL1, g_stL0);
    }
    if(Use_Trend_Grid_Stop)
    {
        string tfs = EnumToString(Trend_Stop_TF);
        StringReplace(tfs, "PERIOD_", "");
        if(TrendAgainst(POSITION_TYPE_BUY))       s += tfs + " ขาลงแรง -> หยุดถัว Buy\n";
        else if(TrendAgainst(POSITION_TYPE_SELL)) s += tfs + " ขาขึ้นแรง -> หยุดถัว Sell\n";
        else                                      s += tfs + " ไม่สวนแรง -> ถัวได้ทั้ง 2 ฝั่ง\n";
    }
    if(Use_News_Filter)
    {
        if(MQLInfoInteger(MQL_TESTER)) s += "ข่าว: ไม่ทำงานใน Strategy Tester\n";
        else s += StringFormat("ข่าว: %s%s\n", g_news_block ? "⛔ ช่วงข่าว หยุดเปิด/ถัว " : "ปกติ ",
                               g_news_text == "" ? "" : "(" + g_news_text + ")");
    }
    if(Use_SR_Filter)
    {
        double sup, res;
        if(GetSR(sup, res))
        {
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            s += StringFormat("แนวรับ %.2f (ห่าง %.2f%s) | แนวต้าน %.2f (ห่าง %.2f%s)\n",
                              sup, bid - sup, (MathAbs(bid - sup) <= SR_Zone_USD) ? " ✅Buy" : "",
                              res, res - ask, (MathAbs(ask - res) <= SR_Zone_USD) ? " ✅Sell" : "");
        }
    }
    if(Use_HTF_Filter && !Use_Structure_Filter)
    {
        double mh;
        string htf = EnumToString(HTF_Timeframe);
        StringReplace(htf, "PERIOD_", "");
        if(GetIndicatorValue(h_ma_htf, mh))
            s += StringFormat("Trend %s: Close %.2f / EMA%d %.2f -> %s\n", htf, iClose(_Symbol, HTF_Timeframe, 1),
                              Trend_MA_Period, mh, (iClose(_Symbol, HTF_Timeframe, 1) > mh) ? "ขาขึ้น" : "ขาลง");
    }
    if(Use_Candle_Confirm)
    {
        double o = iOpen(_Symbol, Filter_Timeframe, 1), c = iClose(_Symbol, Filter_Timeframe, 1);
        s += StringFormat("แท่งล่าสุด: %s\n", (c > o) ? "แท่งขึ้น" : (c < o) ? "แท่งลง" : "แท่งเสมอ");
    }

    if(Use_Trend_Filter && !(Use_SR_Filter && SR_Skip_Trend) && !Use_Structure_Filter)
    {
        double ma;
        double close1 = iClose(_Symbol, Filter_Timeframe, 1);
        if(GetIndicatorValue(h_ma, ma))
            s += StringFormat("Trend %s: Close %.2f / EMA%d %.2f  -> %s\n", tf, close1, Trend_MA_Period, ma,
                              (close1 > ma) ? "ขาขึ้น (ฝั่ง Buy)" : "ขาลง (ฝั่ง Sell)");
    }
    if(Use_RSI_Filter || Use_Grid_RSI_Filter)
    {
        double rsi;
        if(GetIndicatorValue(h_rsi, rsi))
        {
            s += StringFormat("RSI %s: %.1f", tf, rsi);
            if(Use_RSI_Filter)      s += StringFormat("  (ไม้แรก Buy < %.0f / Sell > %.0f)", RSI_Buy_Below, RSI_Sell_Above);
            if(Use_Grid_RSI_Filter) s += StringFormat("  (ไม้แก้ Buy < %.0f / Sell > %.0f)", Grid_RSI_Buy_Below, Grid_RSI_Sell_Above);
            s += "\n";
        }
    }

    if(Enable_Buy)  s += SideStatus("BUY ", POSITION_TYPE_BUY,  Magic_Buy);
    if(Enable_Sell) s += SideStatus("SELL", POSITION_TYPE_SELL, Magic_Sell);
    if(Use_Reverse_Entry)
    {
        int nb = CountPositions(POSITION_TYPE_BUY, Magic_Buy), ns = CountPositions(POSITION_TYPE_SELL, Magic_Sell);
        if(nb >= Reverse_After_Orders && ns == 0 && !RevUsed(Magic_Buy))
            s += StringFormat("🔁 รอเปิด Sell ถ้าราคาเด้งขึ้นถึง %.2f (ไม้ Buy ที่ %d)\n",
                              NthOrderPrice(POSITION_TYPE_BUY, Magic_Buy, Reverse_At_Order), Reverse_At_Order);
        else if(ns >= Reverse_After_Orders && nb == 0 && !RevUsed(Magic_Sell))
            s += StringFormat("🔁 รอเปิด Buy ถ้าราคาย่อลงถึง %.2f (ไม้ Sell ที่ %d)\n",
                              NthOrderPrice(POSITION_TYPE_SELL, Magic_Sell, Reverse_At_Order), Reverse_At_Order);
    }
    if(Use_Combined_Basket)
    {
        double cp = 0, cl = 0;
        for(int i = PositionsTotal() - 1; i >= 0; i--)
            if(m_position.SelectByIndex(i) && InBasket(POSITION_TYPE_BUY, 0, true))
            { cp += m_position.Profit() + m_position.Swap() + m_position.Commission(); cl += m_position.Volume(); }
        if(cl > 0)
            s += StringFormat("รวม BUY+SELL: กำไร %.2f / เป้า %.2f (Lot รวม %.2f)%s\n", cp, BasketTarget(cl, 0), cl,
                              RecoveryMode(0) ? " [โหมดกู้คืน]" : "");
    }
    Comment(s);
}

string SideStatus(string label, ENUM_POSITION_TYPE pos_type, ulong magic_num)
{
    int n = CountPositions(pos_type, magic_num);
    string st;
    if(n == 0) st = EntrySignal(pos_type) ? "พร้อมเปิดไม้แรก" : "รอสัญญาณไม้แรก";
    else if(RecoveryMode(magic_num))
               st = StringFormat("โหมดกู้คืน (เคยติดลบ %.2f) รอกำไร %.2f", GetWorstFloat(magic_num), GetRecoveryTarget(magic_num));
    else       st = "ถือออเดอร์อยู่ รอปิดกำไรรวม";
    return StringFormat("%s: %d ไม้  -> %s\n", label, n, st);
}

//+------------------------------------------------------------------+
datetime GetThaiTime()
{
    // ใน Strategy Tester TimeGMT() ไม่ถูกต้อง -> ใช้เวลาเซิร์ฟเวอร์ลบ GMT ของเซิร์ฟเวอร์
    if(MQLInfoInteger(MQL_TESTER)) return TimeCurrent() - Tester_Server_GMT * 3600 + (7 * 3600);
    return TimeGMT() + (7 * 3600);
}

//+------------------------------------------------------------------+
datetime GetThaiMidnightServerTime()
{
    datetime thai_now = GetThaiTime();
    MqlDateTime thai_struct;
    TimeToStruct(thai_now, thai_struct);
    
    thai_struct.hour = 0; thai_struct.min = 0; thai_struct.sec = 0;
    datetime thai_midnight = StructToTime(thai_struct);
    
    ulong seconds_since_thai_midnight = thai_now - thai_midnight;
    return TimeCurrent() - seconds_since_thai_midnight;
}

//+------------------------------------------------------------------+
double GetDailyClosedProfit()
{
    datetime start_time = GetThaiMidnightServerTime();
    datetime end_time = TimeCurrent();
    double daily_profit = 0;
    
    if(HistorySelect(start_time, end_time + 5))
    {
        for(int i = 0; i < HistoryDealsTotal(); i++)
        {
            ulong ticket = HistoryDealGetTicket(i);
            if(ticket > 0)
            {
                long entry_type = HistoryDealGetInteger(ticket, DEAL_ENTRY);
                long magic = HistoryDealGetInteger(ticket, DEAL_MAGIC);
                
                if((entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_INOUT) && 
                   (magic == Magic_Buy || magic == Magic_Sell))
                {
                    daily_profit += HistoryDealGetDouble(ticket, DEAL_PROFIT) + 
                                    HistoryDealGetDouble(ticket, DEAL_SWAP) + 
                                    HistoryDealGetDouble(ticket, DEAL_COMMISSION);
                }
            }
        }
    }
    return daily_profit;
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 📰 เช็คข่าวแรงจากปฏิทินเศรษฐกิจ MT5 (เช็คทุก 60 วินาที)              |
//+------------------------------------------------------------------+
void NewsUpdate()
{
    if(!Use_News_Filter || MQLInfoInteger(MQL_TESTER)) { g_news_block = false; g_news_close = false; g_news_text = ""; return; }
    datetime now = TimeTradeServer();
    if(now - g_news_chk < 60) return;
    g_news_chk = now;
    g_news_block = false; g_news_close = false; g_news_text = "";

    MqlCalendarValue vals[];
    int before = MathMax(News_Before_Min, News_Close_Min);
    if(CalendarValueHistory(vals, now - News_After_Min * 60, now + before * 60, NULL, News_Currency) <= 0) return;
    for(int i = 0; i < ArraySize(vals); i++)
    {
        MqlCalendarEvent ev;
        if(!CalendarEventById(vals[i].event_id, ev)) continue;
        if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
        datetime t = vals[i].time;
        if(t >= now - News_After_Min * 60 && t <= now + News_Before_Min * 60) g_news_block = true;
        if(News_Close_Min > 0 && t >= now && t <= now + News_Close_Min * 60) g_news_close = true;
        if(g_news_text == "") g_news_text = StringFormat("%s %s %s", News_Currency, ev.name, TimeToString(t, TIME_MINUTES));
    }
}

//+------------------------------------------------------------------+
//| 🕯️ ฝั่งตรงข้ามกำไรอยู่ + แท่ง Opp_TF ที่ปิดล่าสุดกลับสี -> เปิดไม้แรกฝั่งนี้ |
//+------------------------------------------------------------------+
bool OppCandleSignal(ENUM_POSITION_TYPE pos_type)
{
    ENUM_POSITION_TYPE opp = (pos_type == POSITION_TYPE_BUY) ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
    ulong opp_magic = (opp == POSITION_TYPE_BUY) ? Magic_Buy : Magic_Sell;
    double p = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           PMagic() == opp_magic && m_position.PositionType() == opp)
            p += m_position.Profit() + m_position.Swap() + m_position.Commission();
    if(p <= 0) return false;                                   // ฝั่งตรงข้ามต้องกำไรอยู่ (ราคาวิ่งไปทางนั้นแล้ว)
    datetime bt = iTime(_Symbol, Opp_TF, 0);
    if(bt == g_opp_bar) return false;                          // แท่งนี้ใช้ไปแล้ว
    double o = iOpen(_Symbol, Opp_TF, 1), c = iClose(_Symbol, Opp_TF, 1);
    if(o <= 0 || c <= 0) return false;
    bool ok = (pos_type == POSITION_TYPE_BUY) ? (c > o) : (c < o);
    if(ok) g_opp_bar = bt;
    return ok;
}

//+------------------------------------------------------------------+
//| 📍 ฝั่งตรงข้ามมีแค่ไม้แรก: เริ่มดูตั้งแต่แท่งถัดจากแท่งที่เปิด            |
//|    Buy อยู่ -> ราคาลงมาแตะ Open แท่งก่อนหน้า = เปิด Sell (Sell กลับกัน) |
//+------------------------------------------------------------------+
bool OppTouchSignal(ENUM_POSITION_TYPE pos_type)
{
    ENUM_POSITION_TYPE opp = (pos_type == POSITION_TYPE_BUY) ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
    ulong opp_magic = (opp == POSITION_TYPE_BUY) ? Magic_Buy : Magic_Sell;
    int n = 0; datetime t_open = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           PMagic() == opp_magic && m_position.PositionType() == opp)
        { n++; t_open = m_position.Time(); }
    if(n != 1) return false;                                   // ถัวแล้ว (ติดลบ) -> ใช้กติกาเปิดกลับทางแบบเดิม
    int ps = PeriodSeconds(Opp_Touch_TF);
    datetime b0 = iTime(_Symbol, Opp_Touch_TF, 0);
    if(ps <= 0 || b0 <= t_open - (t_open % ps)) return false;  // ยังอยู่ในแท่งที่เปิดไม้แรก
    double lvl = iOpen(_Symbol, Opp_Touch_TF, 1);
    if(lvl <= 0) return false;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    return (pos_type == POSITION_TYPE_SELL) ? (bid <= lvl) : (bid >= lvl);
}

//+------------------------------------------------------------------+
//| 🛟 ฝั่งตรงข้ามติดหลายไม้ + เทรนด์ (Struct_Timeframe) ไปทางนี้ + แท่งยืนยัน |
//+------------------------------------------------------------------+
bool OppRunSignal(ENUM_POSITION_TYPE pos_type)   // pos_type = ฝั่งที่จะเปิด
{
    if(!Use_Opp_Run) return false;
    ENUM_POSITION_TYPE ot = (pos_type == POSITION_TYPE_BUY) ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
    ulong om = (ot == POSITION_TYPE_BUY) ? Magic_Buy : Magic_Sell;
    int n = 0; datetime ft = 0; double fp = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == om && m_position.PositionType() == ot)
        {
            n++;
            if(ft == 0 || m_position.Time() < ft) { ft = m_position.Time(); fp = m_position.PriceOpen(); }
        }
    if(n < 1 || n > Opp_Run_Max) return false;
    double d = Opp_Run_Points * _Point;
    bool ok = (ot == POSITION_TYPE_BUY) ? (SymbolInfoDouble(_Symbol, SYMBOL_BID) >= fp + d)
                                        : (SymbolInfoDouble(_Symbol, SYMBOL_ASK) <= fp - d);
    if(ok) Print("🏃 ", (ot == POSITION_TYPE_BUY ? "Buy " : "Sell "), n, " ไม้ ราคาวิ่งเกิน ", DoubleToString(d, 2), "$ จากไม้แรก -> เปิด ", (pos_type == POSITION_TYPE_BUY ? "Buy" : "Sell"), " สวน");
    return ok;
}

bool RescueSignal(ENUM_POSITION_TYPE pos_type)
{
    if(!Use_Trend_Rescue) return false;
    int n_opp = (pos_type == POSITION_TYPE_BUY) ? CountPositions(POSITION_TYPE_SELL, Magic_Sell)
                                                : CountPositions(POSITION_TYPE_BUY,  Magic_Buy);
    if(n_opp < Rescue_After_Orders) return false;
    UpdateStructure();
    if(pos_type == POSITION_TYPE_BUY  && g_st_trend != 1)  return false;
    if(pos_type == POSITION_TYPE_SELL && g_st_trend != -1) return false;
    double o = iOpen(_Symbol, Rescue_Candle_TF, 1), c = iClose(_Symbol, Rescue_Candle_TF, 1);
    if(o <= 0 || c <= 0) return false;
    return (pos_type == POSITION_TYPE_BUY) ? (c > o) : (c < o);
}

double SideProfit(ENUM_POSITION_TYPE t, ulong magic)
{
    double p = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           PMagic() == magic && m_position.PositionType() == t)
            p += m_position.Profit() + m_position.Swap() + m_position.Commission();
    return p;
}

double GetCurrentFloatingProfit()
{
    double floating_profit = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(m_position.SelectByIndex(i))
        {
            if(m_position.Symbol() == _Symbol && (PMagic() == Magic_Buy || PMagic() == Magic_Sell))
            {
                floating_profit += m_position.Profit() + m_position.Swap() + m_position.Commission();
            }
        }
    }
    return floating_profit;
}

//+------------------------------------------------------------------+
void CloseAllPositions()
{
    g_last_close   = TimeCurrent();
    g_close_price  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    g_close_orders = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           (PMagic() == Magic_Buy || PMagic() == Magic_Sell)) g_close_orders++;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(m_position.SelectByIndex(i))
        {
            if(m_position.Symbol() == _Symbol && (PMagic() == Magic_Buy || PMagic() == Magic_Sell))
            {
                trade.PositionClose(m_position.Ticket());
            }
        }
    }
}

//+------------------------------------------------------------------+
bool IsAllowedToTrade()
{
    datetime thai_time = GetThaiTime();
    MqlDateTime current_thai_time;
    TimeToStruct(thai_time, current_thai_time);
    
    if(current_thai_time.day != last_registered_day)
    {
        daily_target_reached = false;
        last_registered_day = current_thai_time.day;
    }
    
    if(Use_Daily_Profit && daily_target_reached) return false;
    
    if(Use_Daily_Profit)
    {
        if(current_thai_time.hour < Start_Hour) return false;
        if(current_thai_time.hour == Start_Hour && current_thai_time.min < Start_Minute) return false;
    }
    
    return true;
}

//+------------------------------------------------------------------+
bool CheckAccountProtection()
{
    double current_equity = AccountInfoDouble(ACCOUNT_EQUITY);
    
    if(Use_Equity_Target && current_equity >= Account_Equity_Max)
    {
        CloseAllPositions();
        ExpertRemove(); 
        Alert("🚀 พอร์ตโตถึงเป้าหมาย! สั่งปิดออเดอร์และถอด EA ออกจากกราฟ");
        return false;
    }
    
    if(Use_Equity_Risk && current_equity <= Account_Equity_Min)
    {
        CloseAllPositions();
        ExpertRemove(); 
        Alert("⚠️ ทุนลดลงถึงจุดเสี่ยง! สั่งคัทลอสและถอด EA ออกจากกราฟเพื่อเซฟทุน");
        return false;
    }
    
    return true;
}

//+------------------------------------------------------------------+
int CountPositions(ENUM_POSITION_TYPE pos_type, ulong magic_num)
{
    int count = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(m_position.SelectByIndex(i))
        {
            if(m_position.Symbol() == _Symbol && PMagic() == magic_num && m_position.PositionType() == pos_type) count++;
        }
    }
    return count;
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 🎯 โหมดไม้เดียว: เปิด 1 ไม้ พร้อม SL/TP                             |
//+------------------------------------------------------------------+
double SingleSLDistance(ENUM_POSITION_TYPE pos_type, double entry)
{
    double d = Single_SL_USD;
    if(Single_SL_Swing)
    {
        int n = MathMax(2, Single_Swing_Bars);
        if(pos_type == POSITION_TYPE_BUY)
        {
            int i = iLowest(_Symbol, Struct_Timeframe, MODE_LOW, n, 1);
            if(i >= 0) d = entry - (iLow(_Symbol, Struct_Timeframe, i) - Single_SL_Buffer_USD);
        }
        else
        {
            int i = iHighest(_Symbol, Struct_Timeframe, MODE_HIGH, n, 1);
            if(i >= 0) d = (iHigh(_Symbol, Struct_Timeframe, i) + Single_SL_Buffer_USD) - entry;
        }
    }
    return MathMin(MathMax(d, Single_SL_Min_USD), Single_SL_Max_USD);
}

datetime g_single_bar = 0;   // แท่งที่เปิดไม้เดียวล่าสุด (กันเปิดซ้ำในแท่งเดียวหลังโดน SL)

// 🎣 ราคาย่อแตะ EMA แล้วแท่งที่ปิดล่าสุดกลืนกินกลับตามทิศ  (sl_level = จุด SL จากไส้ 2 แท่งล่าสุด)
datetime g_pull_used = 0;   // แท่งสัญญาณที่ใช้ไปแล้ว (ไม่เปิดซ้ำจากสัญญาณเดิม)

bool PullbackSignal(ENUM_POSITION_TYPE pos_type, double &sl_level)
{
    double ema[];
    if(CopyBuffer(h_pull_ema, 0, 1, 1, ema) != 1) return false;
    double e  = ema[0];
    double o1 = iOpen(_Symbol, Pull_TF, 1), c1 = iClose(_Symbol, Pull_TF, 1);
    double h1 = iHigh(_Symbol, Pull_TF, 1), l1 = iLow(_Symbol, Pull_TF, 1);
    double o2 = iOpen(_Symbol, Pull_TF, 2), c2 = iClose(_Symbol, Pull_TF, 2);
    double h2 = iHigh(_Symbol, Pull_TF, 2), l2 = iLow(_Symbol, Pull_TF, 2);
    if(o1 <= 0 || o2 <= 0 || e <= 0) return false;
    if(pos_type == POSITION_TYPE_BUY)
    {
        bool touch = MathMin(l1, l2) <= e + Pull_Touch_USD && c1 > e;      // ย่อลงมาแตะ แล้วปิดกลับเหนือ EMA
        bool candle = c1 > o1 && (!Pull_Need_Engulf || (c2 < o2 && c1 >= o2 && o1 <= c2));
        sl_level = MathMin(l1, l2) - Single_SL_Buffer_USD;
        return touch && candle;
    }
    bool touch = MathMax(h1, h2) >= e - Pull_Touch_USD && c1 < e;          // เด้งขึ้นมาแตะ แล้วปิดกลับใต้ EMA
    bool candle = c1 < o1 && (!Pull_Need_Engulf || (c2 > o2 && c1 <= o2 && o1 >= c2));
    sl_level = MathMax(h1, h2) + Single_SL_Buffer_USD;
    return touch && candle;
}

void OpenSingleTrade(ENUM_POSITION_TYPE pos_type, double sl_level = 0)
{
    double lot = MathMax(Initial_Lot, min_lot);
    bool buy = (pos_type == POSITION_TYPE_BUY);
    double entry = buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double sl_d = (sl_level > 0)
                  ? MathMin(MathMax(buy ? entry - sl_level : sl_level - entry, Single_SL_Min_USD), Single_SL_Max_USD)
                  : SingleSLDistance(pos_type, entry);
    double tp_d = sl_d * Single_RR;
    double sl = NormalizeDouble(buy ? entry - sl_d : entry + sl_d, _Digits);
    double tp = NormalizeDouble(buy ? entry + tp_d : entry - tp_d, _Digits);
    trade.SetExpertMagicNumber(buy ? Magic_Buy : Magic_Sell);
    bool ok = buy ? trade.Buy(lot, _Symbol, 0, sl, tp, "Single Buy")
                  : trade.Sell(lot, _Symbol, 0, sl, tp, "Single Sell");
    if(ok)
    {
        g_single_bar = iTime(_Symbol, Filter_Timeframe, 0);
        Print("🎯 เปิด ", buy ? "Buy" : "Sell", " ไม้เดียว ", DoubleToString(lot, 2), " @ ", DoubleToString(entry, _Digits),
              " SL ", DoubleToString(sl, _Digits), " (", DoubleToString(sl_d, 2), "$) TP ", DoubleToString(tp, _Digits),
              " (", DoubleToString(tp_d, 2), "$)");
    }
}

// 🔒🏃 เลื่อน SL มาทุน / ไล่ SL (ระยะเสี่ยงเดิม R คำนวณจาก TP: R = |TP-ทุน| / Single_RR)
void ManageSingleTrades()
{
    if(!Single_Use_BE && !Single_Use_Trail) return;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!m_position.SelectByIndex(i) || m_position.Symbol() != _Symbol) continue;
        bool buy = (m_position.PositionType() == POSITION_TYPE_BUY);
        if(PMagic() != (buy ? Magic_Buy : Magic_Sell)) continue;
        double open = m_position.PriceOpen(), sl = m_position.StopLoss(), tp = m_position.TakeProfit();
        if(tp <= 0 || Single_RR <= 0) continue;
        double R = MathAbs(tp - open) / Single_RR;
        if(R <= 0) continue;
        double px = buy ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        double gain = buy ? px - open : open - px;
        double new_sl = sl;
        if(Single_Use_BE && gain >= Single_BE_At_R * R)
        {
            double be = buy ? open + Single_BE_Lock_USD : open - Single_BE_Lock_USD;
            if(buy ? (new_sl < be) : (new_sl > be || new_sl == 0)) new_sl = be;
        }
        if(Single_Use_Trail && gain >= Single_Trail_Start_R * R)
        {
            double tr = buy ? px - Single_Trail_Dist_R * R : px + Single_Trail_Dist_R * R;
            if(buy ? (tr > new_sl) : (tr < new_sl || new_sl == 0)) new_sl = tr;
        }
        new_sl = NormalizeDouble(new_sl, _Digits);
        // ขยับเฉพาะเมื่อดีขึ้นอย่างน้อย 0.10$ (ลดการส่งคำสั่งถี่)
        if(MathAbs(new_sl - sl) >= 0.10 && (buy ? new_sl > sl : (sl == 0 || new_sl < sl)))
        {
            double stops = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
            if(buy ? (px - new_sl > stops) : (new_sl - px > stops))
                trade.PositionModify(m_position.Ticket(), new_sl, tp);
        }
    }
}

// 🧭 เทรนด์ TF ใหญ่: Buy เมื่อราคาอยู่เหนือ EMA, Sell เมื่ออยู่ใต้ EMA
bool SingleTrendOK(ENUM_POSITION_TYPE pos_type)
{
    if(!Single_Use_Trend_TF) return true;
    double ma;
    if(!GetIndicatorValue(h_ma_single, ma) || ma <= 0) return false;
    double c = iClose(_Symbol, Single_Trend_TF, 1);
    if(c <= 0) return false;
    if(Use_Structure_Filter) { UpdateStructure(); if(g_st_trend == 2) return false; }   // ไม่เล่นไซด์เวย์
    return (pos_type == POSITION_TYPE_BUY) ? (c > ma) : (c < ma);
}

void RunSingleTrade(bool trading_allowed)
{
    ObjectDelete(0, "TURBOGOD3_Basket_TP_Buy_Line");
    ObjectDelete(0, "TURBOGOD3_Basket_TP_Sell_Line");
    ManageSingleTrades();
    if(CountPositions(POSITION_TYPE_BUY, Magic_Buy) + CountPositions(POSITION_TYPE_SELL, Magic_Sell) > 0) return;
    if(!trading_allowed) return;
    if(iTime(_Symbol, Filter_Timeframe, 0) == g_single_bar) return;   // รอแท่งใหม่ก่อนเปิดไม้ถัดไป
    if(Single_Use_Session)
    {
        MqlDateTime t; TimeToStruct(TimeCurrent(), t);
        if(t.hour < Single_Start_Hour || t.hour >= Single_End_Hour) return;   // นอกช่วงเวลาเทรด
    }
    if(Single_Use_Pullback)
    {
        datetime sb = iTime(_Symbol, Pull_TF, 1);
        if(sb == g_pull_used) return;
        double lv = 0;
        if(Enable_Buy && SingleTrendOK(POSITION_TYPE_BUY) && PullbackSignal(POSITION_TYPE_BUY, lv))
        { OpenSingleTrade(POSITION_TYPE_BUY, lv); g_pull_used = sb; }
        else if(Enable_Sell && SingleTrendOK(POSITION_TYPE_SELL) && PullbackSignal(POSITION_TYPE_SELL, lv))
        { OpenSingleTrade(POSITION_TYPE_SELL, lv); g_pull_used = sb; }
        return;
    }
    if(Enable_Buy && SingleTrendOK(POSITION_TYPE_BUY) && EntrySignal(POSITION_TYPE_BUY))
        OpenSingleTrade(POSITION_TYPE_BUY);
    else if(Enable_Sell && SingleTrendOK(POSITION_TYPE_SELL) && EntrySignal(POSITION_TYPE_SELL))
        OpenSingleTrade(POSITION_TYPE_SELL);
}

//+------------------------------------------------------------------+
//| 🪜 โหมดบันไดสองฝั่ง (Ladder):                                       |
//| ไม้แรกสวนแท่ง M15 ปัจจุบัน (เขียว=Sell แดง=Buy) เปิดทันที             |
//| ราคาขึ้นทุกขั้น = เปิด Sell / ราคาลงทุกขั้น = เปิด Buy (Lot +Initial_Lot) |
//| ทุกไม้ที่ Ladder_Pair_Every เปิดฝั่งตรงข้ามเพิ่ม                        |
//| กำไรรวมถึงขั้นต่ำ -> ตามกำไร ปิดเมื่อย่อลง Ladder_Trail_Pct %            |
//+------------------------------------------------------------------+
double g_ld_anchor = 0;     // ราคาไม้แรก
int    g_ld_sign   = 0;     // +1 = ไม้แรก Sell / -1 = ไม้แรก Buy

double LadderProfit()
{
    double p = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           (PMagic() == Magic_Buy || PMagic() == Magic_Sell))
            p += m_position.Profit() + m_position.Swap() + m_position.Commission();
    return p;
}

double LadderLots(ENUM_POSITION_TYPE t)
{
    double v = 0;
    ulong mg = (t == POSITION_TYPE_BUY) ? Magic_Buy : Magic_Sell;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           PMagic() == mg && m_position.PositionType() == t)
            v += m_position.Volume();
    return v;
}

bool LadderOpen(ENUM_POSITION_TYPE t, double lot, string cmt)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    if(step <= 0) step = 0.01;
    lot = MathRound(lot / step) * step;
    lot = MathMax(lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
    lot = MathMin(lot, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
    if(t == POSITION_TYPE_BUY)
    {
        if(!Enable_Buy) return false;
        trade.SetExpertMagicNumber(Magic_Buy);
        return trade.Buy(lot, _Symbol, 0, 0, 0, cmt);
    }
    if(!Enable_Sell) return false;
    trade.SetExpertMagicNumber(Magic_Sell);
    return trade.Sell(lot, _Symbol, 0, 0, 0, cmt);
}

double g_ld_peak   = 0;     // กำไรรวมสูงสุดของตะกร้านี้ (หลังถึงยอดขั้นต่ำ)
int    g_ld_up     = 0;     // ขั้นขึ้นที่เปิดไปแล้ว (เปิด Sell)
int    g_ld_dn     = 0;     // ขั้นลงที่เปิดไปแล้ว (เปิด Buy)
double g_up_ref = 0, g_dn_ref = 0;   // ราคาไม้ล่าสุดของฝั่งขึ้น/ลง (ขั้นถัดไปห่างจากนี้ 1 ขั้น)
double g_brk_up = 0, g_brk_dn = 0;   // แนวต้าน/แนวรับที่ทะลุ/หลุด (0 = ยังไม่หลุด)
void LadderReset() { g_ld_anchor = 0; g_ld_sign = 0; g_ld_up = 0; g_ld_dn = 0; g_ld_peak = 0;
                     g_up_ref = 0; g_dn_ref = 0; g_brk_up = 0; g_brk_dn = 0; }

// เปิดไม่ติด (EA รีสตาร์ท) -> สร้างสถานะจากไม้ที่มีอยู่
void LadderRebuild()
{
    datetime oldest = 0; double maxlot = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           (PMagic() == Magic_Buy || PMagic() == Magic_Sell))
        {
            if(oldest == 0 || m_position.Time() < oldest)
            {
                oldest = m_position.Time();
                g_ld_anchor = m_position.PriceOpen();
                g_ld_sign = (m_position.PositionType() == POSITION_TYPE_SELL) ? 1 : -1;
            }
            maxlot = MathMax(maxlot, m_position.Volume());
        }
    if(oldest == 0) return;
    double st = Ladder_Step_USD;
    int lo = 0, hi = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol &&
           (PMagic() == Magic_Buy || PMagic() == Magic_Sell))
        {
            int a = (int)MathRound((m_position.PriceOpen() - g_ld_anchor) / st);
            if(a > hi) hi = a;
            if(a < lo) lo = a;
        }
    g_ld_up = hi;
    g_ld_dn = -lo;
    g_up_ref = g_ld_anchor + hi * st;
    g_dn_ref = g_ld_anchor + lo * st;
    Print("🪜 Ladder: สร้างสถานะจากไม้เดิม anchor=", DoubleToString(g_ld_anchor, _Digits), " ขึ้น=", hi, " ลง=", -lo, " maxlot=", DoubleToString(maxlot, 2));
}

void RunLadder(bool trading_allowed)
{
    int n = CountPositions(POSITION_TYPE_BUY, Magic_Buy) + CountPositions(POSITION_TYPE_SELL, Magic_Sell);

    // 💰 กำไรรวมถึงยอดขั้นต่ำ -> เริ่มตามกำไร ปิดเมื่อย่อลง Ladder_Trail_Pct % จากจุดสูงสุด (ไม่ต่ำกว่ายอดขั้นต่ำ)
    if(n > 0)
    {
        double p = LadderProfit();
        double fl = Ladder_Close_USD + Close_Buffer_USD;   // ตัวเผื่อ กันปิดจริงได้ต่ำกว่ายอดขั้นต่ำ
        if(p >= fl && p > g_ld_peak) g_ld_peak = p;
        if(g_ld_peak >= fl)
        {
            double lock = MathMax(fl, g_ld_peak * (1.0 - Ladder_Trail_Pct / 100.0));
            if(Ladder_Trail_Pct <= 0 || p <= lock)
            {
                CloseAllPositions();
                Print("🪜 Ladder ปิดทั้งหมด ", n, " ไม้ กำไรรวม ", DoubleToString(p, 2),
                      " (สูงสุด ", DoubleToString(g_ld_peak, 2), " ล็อก ", DoubleToString(lock, 2), ")");
                LadderReset();
                return;
            }
        }
    }

    // ไม้แรก: สวนแท่ง M15 ปัจจุบัน (เขียว = Sell / แดง = Buy) เปิดทันที
    if(n == 0)
    {
        LadderReset();
        if(!trading_allowed) return;
        double o = iOpen(_Symbol, Filter_Timeframe, 0), c = iClose(_Symbol, Filter_Timeframe, 0);
        if(o <= 0 || c <= 0) return;
        if(c == o) { o = iOpen(_Symbol, Filter_Timeframe, 1); c = iClose(_Symbol, Filter_Timeframe, 1); }
        if(c == o) return;
        ENUM_POSITION_TYPE t = (c > o) ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
        if(Ladder_First_Vs_Trend)
        {
            // สวนเทรนด์ยอด/ก้น: ขึ้น = Sell / ลง = Buy / ไม่ชัด = ใช้สีแท่ง
            int tr = StructTrendTF(Ladder_Trend_TF);
            if(tr == 1)  t = POSITION_TYPE_SELL;
            if(tr == -1) t = POSITION_TYPE_BUY;
        }
        if(LadderOpen(t, Initial_Lot, "Ladder First"))
        {
            g_ld_anchor = (t == POSITION_TYPE_SELL) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            g_ld_sign = (t == POSITION_TYPE_SELL) ? 1 : -1;
        }
        return;
    }
    if(g_ld_anchor <= 0 || g_ld_sign == 0) LadderRebuild();
    if(g_ld_anchor <= 0 || g_ld_sign == 0) return;

    // ตามทิศราคา (ไม่สนว่าไม้แรกเป็นอะไร):
    // ราคาขึ้นทุก Ladder_Step_USD จากไม้แรก -> เปิด Sell / ราคาลง -> เปิด Buy
    // ไม้ที่ n ของฝั่งนั้น (นับไม้แรกถ้าเป็นฝั่งเดียวกัน) Lot = n x Initial_Lot
    // ทุกไม้ที่ Ladder_Pair_Every (5,10,15..) เปิดฝั่งตรงข้ามเพิ่ม Lot = (n+1) x Initial_Lot
    // เช่น ราคาขึ้น: S0.01 -> S0.02 -> S0.03 -> S0.04 -> S0.05+B0.06 -> ... -> S0.10+B0.11
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double st  = Ladder_Step_USD;

    // 🧱 แนวรับ/แนวต้าน = ก้น/ยอดของ N แท่งที่ปิดแล้ว
    double sup = 0, res = 0;
    if(Ladder_Use_SR)
    {
        int lo = iLowest(_Symbol, Ladder_SR_TF, MODE_LOW, Ladder_SR_Bars, 1);
        int hi = iHighest(_Symbol, Ladder_SR_TF, MODE_HIGH, Ladder_SR_Bars, 1);
        if(lo >= 0) sup = iLow(_Symbol, Ladder_SR_TF, lo);
        if(hi >= 0) res = iHigh(_Symbol, Ladder_SR_TF, hi);
    }

    // 💱 spread กว้าง (เช่น ตลาดเปิดวันจันทร์) -> ไม่เปิดขั้นใหม่ และไม่นับว่าใช้ขั้นไปแล้ว
    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    if(Max_Spread_USD > 0 && ask - bid > Max_Spread_USD) return;
    if(g_open_block) return;   // ตลาดเพิ่งเปิด รอก่อน

    if(g_up_ref <= 0) g_up_ref = g_ld_anchor;
    if(g_dn_ref <= 0) g_dn_ref = g_ld_anchor;

    // 🔙 เคยหลุด/ทะลุแนว แล้วราคากลับเข้ามาในแนวเดิม -> กลับไปถัวแบบเดิม (เริ่มนับขั้นจากราคาตอนนี้)
    if(g_brk_dn > 0 && bid > g_brk_dn + Ladder_SR_Zone_USD)
    {
        Print("🪜 Ladder: ราคากลับขึ้นเหนือแนวรับเดิม ", DoubleToString(g_brk_dn, _Digits), " -> ถัว Buy แบบเดิม");
        g_brk_dn = 0; g_dn_ref = bid;
    }
    if(g_brk_up > 0 && bid < g_brk_up - Ladder_SR_Zone_USD)
    {
        Print("🪜 Ladder: ราคากลับลงใต้แนวต้านเดิม ", DoubleToString(g_brk_up, _Digits), " -> ถัว Sell แบบเดิม");
        g_brk_up = 0; g_up_ref = bid;
    }

    // ⬆️ ราคาขึ้น 1 ขั้นจากไม้ฝั่งขึ้นล่าสุด
    if(bid >= g_up_ref + st)
    {
        int no = g_ld_up + 1 + (g_ld_sign > 0 ? 1 : 0);
        bool brk = Ladder_SR_Follow && (g_brk_up > 0 || (res > 0 && bid > res + Ladder_SR_Break_USD));
        if(brk)
        {
            // ทะลุแนวต้าน -> เล่นตามกระแส เปิด Buy (Sell ค้างมากกว่า -> เปิดทับให้เกิน 1 ขั้น)
            if(g_brk_up <= 0) { g_brk_up = res; Print("🪜 Ladder: ทะลุแนวต้าน ", DoubleToString(res, _Digits), " -> เล่นตามกระแส Buy"); }
            g_ld_up++; g_up_ref = bid;
            double net = LadderLots(POSITION_TYPE_SELL) - LadderLots(POSITION_TYPE_BUY);
            double lot = (Ladder_SR_Cover && net > 0) ? net + Initial_Lot : Initial_Lot * no;
            LadderOpen(POSITION_TYPE_BUY, lot, "Ladder BRK B" + IntegerToString(no));
            return;
        }
        if(res > 0 && bid >= res - Ladder_SR_Zone_USD) return;   // ชนแนวต้าน -> หยุดรอ
        g_ld_up++; g_up_ref = bid;
        LadderOpen(POSITION_TYPE_SELL, Initial_Lot * no, "Ladder S" + IntegerToString(no));
        if(Ladder_Pair_Every > 0 && no % Ladder_Pair_Every == 0)
            LadderOpen(POSITION_TYPE_BUY, Initial_Lot * (no + 1), "Ladder S" + IntegerToString(no));
        return;
    }
    // ⬇️ ราคาลง 1 ขั้นจากไม้ฝั่งลงล่าสุด
    if(bid <= g_dn_ref - st)
    {
        int no = g_ld_dn + 1 + (g_ld_sign < 0 ? 1 : 0);
        bool brk = Ladder_SR_Follow && (g_brk_dn > 0 || (sup > 0 && bid < sup - Ladder_SR_Break_USD));
        if(brk)
        {
            // หลุดแนวรับ -> เล่นตามกระแส เปิด Sell (Buy ค้างมากกว่า -> เปิดทับให้เกิน 1 ขั้น)
            if(g_brk_dn <= 0) { g_brk_dn = sup; Print("🪜 Ladder: หลุดแนวรับ ", DoubleToString(sup, _Digits), " -> เล่นตามกระแส Sell"); }
            g_ld_dn++; g_dn_ref = bid;
            double net = LadderLots(POSITION_TYPE_BUY) - LadderLots(POSITION_TYPE_SELL);
            double lot = (Ladder_SR_Cover && net > 0) ? net + Initial_Lot : Initial_Lot * no;
            LadderOpen(POSITION_TYPE_SELL, lot, "Ladder BRK S" + IntegerToString(no));
            return;
        }
        if(sup > 0 && bid <= sup + Ladder_SR_Zone_USD) return;   // ชนแนวรับ -> หยุดรอ
        g_ld_dn++; g_dn_ref = bid;
        LadderOpen(POSITION_TYPE_BUY, Initial_Lot * no, "Ladder B" + IntegerToString(no));
        if(Ladder_Pair_Every > 0 && no % Ladder_Pair_Every == 0)
            LadderOpen(POSITION_TYPE_SELL, Initial_Lot * (no + 1), "Ladder B" + IntegerToString(no));
    }
}

double g_lot_override = 0;
string g_first_cmt = "";
bool   g_rs_armed[2] = {false, false};
// 🛟 true = ฝั่งนี้มีไม้ช่วยอยู่ (ไม่ต้องถัว)
bool RescueManage(ENUM_POSITION_TYPE t, ulong mg)
{
    if(!Rescue_Hold) return false;
    int k = (t == POSITION_TYPE_BUY) ? 0 : 1;
    double v = 0, pr = 0; int n = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == mg && m_position.PositionType() == t
           && StringFind(m_position.Comment(), "Rescue") == 0)
        { n++; v += m_position.Volume(); pr += m_position.Profit() + m_position.Swap() + m_position.Commission(); }
    if(n == 0) { g_rs_armed[k] = false; return false; }
    double cs = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE); if(cs <= 0) cs = 100;
    if(pr >= v * Rescue_Arm_USD * cs) g_rs_armed[k] = true;
    if(g_rs_armed[k] && pr <= Rescue_Close_Profit * g_scale)
    {
        for(int i = PositionsTotal() - 1; i >= 0; i--)
            if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == mg && m_position.PositionType() == t
               && StringFind(m_position.Comment(), "Rescue") == 0)
                trade.PositionClose(m_position.Ticket());
        g_rs_armed[k] = false;
        Print("🛟 ไม้ช่วย ", (t == POSITION_TYPE_BUY ? "Buy " : "Sell "), DoubleToString(v, 2), " กำไรย่อกลับ -> ปิดก่อนติดลบ (", DoubleToString(pr, 2), ")");
        return false;
    }
    return true;
}
double SideLots(ENUM_POSITION_TYPE t, ulong mg)
{
    double v = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        ulong tk = PositionGetTicket(i);
        if(tk == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
        ulong pm = (ulong)PositionGetInteger(POSITION_MAGIC);
        if(Adopt_Manual && pm == 0) pm = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? Magic_Buy : Magic_Sell;
        if(pm != mg) continue;
        if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != t) continue;
        v += PositionGetDouble(POSITION_VOLUME);
    }
    return v;
}

void OpenFirstOrder(ENUM_POSITION_TYPE pos_type, ulong magic_num)
{
    trade.SetExpertMagicNumber(magic_num);
    double price = 0, tp = 0;
    // ถ้ามีกฎถือขั้นต่ำ ไม่ตั้ง TP ที่โบรกเกอร์ (ให้ EA ปิดเองหลังครบเวลา)
    double tp_points = (Min_Hold_Seconds > 0) ? 0 : First_TP_Points * _Point;

    double first_lot = Initial_Lot;
    if(g_lot_override > 0) { first_lot = g_lot_override; g_lot_override = 0; }
    if(first_lot < min_lot) first_lot = min_lot; 
    double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(vmax > 0 && first_lot > vmax) first_lot = vmax;
    if(lot_step > 0) first_lot = MathFloor(first_lot / lot_step + 1e-9) * lot_step;

    if(pos_type == POSITION_TYPE_BUY)
    {
        price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        tp = (tp_points > 0) ? price + tp_points : 0;
        trade.Buy(first_lot, _Symbol, price, 0, tp, g_first_cmt != "" ? g_first_cmt : "First Buy");
    }
    else if(pos_type == POSITION_TYPE_SELL)
    {
        price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        tp = (tp_points > 0) ? price - tp_points : 0;
        trade.Sell(first_lot, _Symbol, price, 0, tp, g_first_cmt != "" ? g_first_cmt : "First Sell");
    }
    g_first_cmt = "";
}

//+------------------------------------------------------------------+
void RemoveAllTP(ENUM_POSITION_TYPE pos_type, ulong magic_num)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(m_position.SelectByIndex(i))
        {
            if(m_position.Symbol() == _Symbol && PMagic() == magic_num && m_position.PositionType() == pos_type)
            {
                if(m_position.TakeProfit() > 0) trade.PositionModify(m_position.Ticket(), m_position.StopLoss(), 0);
            }
        }
    }
}

//+------------------------------------------------------------------+
double CalculateNextLot(int current_orders)
{
    int step = current_orders;
    if(step > Max_Lot_Step) step = Max_Lot_Step;
    
    double calc_lot = Initial_Lot * MathPow(Lot_Multiplier, step - 1);
    double final_lot = (Lot_Round_Nearest ? MathRound(calc_lot / lot_step) : MathFloor(calc_lot / lot_step + 1e-9)) * lot_step;
    
    if(final_lot < min_lot) final_lot = min_lot;
    
    return final_lot;
}

//+------------------------------------------------------------------+
//| 📌 แก้ไข CalculateDistance ให้รองรับ Dynamic Lot Threshold            |
//+------------------------------------------------------------------+
int CalculateDistance(int current_orders, double next_lot)
{
    // หากเปิดใช้งานระบบขยายระยะ และ Lot ถัดไปถึงเกณฑ์ที่กำหนด (เช่น >= 0.5)
    if(Use_Dynamic_Distance && next_lot >= g_DynLot)
    {
        int order_threshold_hit = 1;
        // หาว่าไม้ที่เท่าไหร่ที่ Lot เริ่มแตะหรือเกิน g_DynLot
        for (int i = 1; i <= current_orders + 1; i++) 
        {
            if (CalculateNextLot(i) >= g_DynLot) 
            {
                order_threshold_hit = i - 1; 
                break;
            }
        }
        
        int extra_steps = current_orders - order_threshold_hit; 
        if (extra_steps < 0) extra_steps = 0;
        
        // ขยับฐานระยะเป็น Dynamic_Base_Distance (เช่น 1000) แล้วคูณต่อด้วย 1.05 ปกติ
        double new_distance = Dynamic_Base_Distance * MathPow(Dist_Multiplier, extra_steps);
        return (int)MathRound(new_distance);
    }

    // กรณีปกติที่ Lot ยังไม่ถึงเกณฑ์
    int d = Base_Distance;
    if(current_orders > Distance_Step)
        d = (int)MathRound(Base_Distance * MathPow(Dist_Multiplier, current_orders - Distance_Step));
    // ไม้เยอะขึ้น -> ถัวห่างขึ้น (current_orders = จำนวนไม้ที่มีอยู่, ไม้ถัดไปคือ +1)
    if(Use_Grid_Tiers)
    {
        if(Tier3_Distance > 0 && current_orders + 1 >= Tier3_Orders) d = MathMax(d, Tier3_Distance);
        else if(current_orders + 1 >= Tier2_Orders) d = MathMax(d, Tier2_Distance);
        else if(current_orders + 1 >= Tier1_Orders) d = MathMax(d, Tier1_Distance);
    }
    return d;
}

//+------------------------------------------------------------------+
//| 🔁 เปิดฝั่งตรงข้ามเมื่อราคาเด้งกลับ                                  |
//| เช่น Buy เปิดไปแล้ว 3 ไม้ แล้วราคาเด้งกลับขึ้นถึงราคาไม้ Buy ที่ 2     |
//| -> เปิด Sell ไม้แรกตรงนั้น จากนั้น Sell ใช้ Grid ทุกระยะตามปกติ       |
//+------------------------------------------------------------------+
// ราคาเปิดของไม้ที่ n (เรียงตามเวลาเปิด 1 = ไม้แรก), 0 = ยังไม่มีไม้ที่ n
double NthOrderPrice(ENUM_POSITION_TYPE pos_type, ulong magic_num, int n)
{
    datetime t[];
    double   p[];
    int c = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(!m_position.SelectByIndex(i)) continue;
        if(m_position.Symbol() != _Symbol || PMagic() != magic_num || m_position.PositionType() != pos_type) continue;
        ArrayResize(t, c + 1);
        ArrayResize(p, c + 1);
        t[c] = m_position.Time();
        p[c] = m_position.PriceOpen();
        c++;
    }
    if(n < 1 || c < n) return 0;
    for(int i = 0; i < c - 1; i++)          // เรียงจากเก่าไปใหม่
        for(int j = i + 1; j < c; j++)
            if(t[j] < t[i])
            {
                datetime tt = t[i]; t[i] = t[j]; t[j] = tt;
                double   pp = p[i]; p[i] = p[j]; p[j] = pp;
            }
    return p[n - 1];
}

// ใช้สิทธิ์เปิดกลับทางไปแล้วหรือยัง (1 ครั้งต่อ 1 ชุด กันเปิดซ้ำ)
string RevGV(ulong magic_num) { return "POSEIDON_REV_" + _Symbol + "_" + IntegerToString((long)magic_num); }
bool   RevUsed(ulong magic_num) { return GlobalVariableCheck(RevGV(magic_num)) && GlobalVariableGet(RevGV(magic_num)) > 0.5; }
void   SetRevUsed(ulong magic_num, bool v) { GlobalVariableSet(RevGV(magic_num), v ? 1.0 : 0.0); }

void CheckReverseEntry(bool trading_allowed)
{
    int nb = CountPositions(POSITION_TYPE_BUY,  Magic_Buy);
    int ns = CountPositions(POSITION_TYPE_SELL, Magic_Sell);

    // ชุดไหนปิดหมดแล้ว -> คืนสิทธิ์เปิดกลับทางสำหรับรอบหน้า
    if(nb == 0) SetRevUsed(Magic_Buy,  false);
    if(ns == 0) SetRevUsed(Magic_Sell, false);
    if(nb < Reverse_After_Orders || ns > 0) g_rev_trig_b = 0;
    if(ns < Reverse_After_Orders || nb > 0) g_rev_trig_s = 0;
    if(!trading_allowed) return;

    if(Reverse_Bar_Check)
    {
        // ฝั่งที่ติดครบ N ไม้: รอแท่ง TF ปัจจุบันปิด แล้วดูว่าฝั่งนั้นกำไรไหม
        // กำไร -> ไม่เปิด (รอแท่งถัดไป) / ไม่กำไร -> เปิดฝั่งตรงข้าม 1 ไม้ แล้วทำงานปกติ
        datetime cb = iTime(_Symbol, Reverse_Check_TF, 0);
        if(Enable_Sell && nb >= Reverse_After_Orders && ns == 0 && !RevUsed(Magic_Buy))
        {
            if(g_rev_trig_b == 0) g_rev_trig_b = cb;
            else if(cb > g_rev_trig_b)
            {
                g_rev_trig_b = cb;
                double p = SideProfit(POSITION_TYPE_BUY, Magic_Buy);
                if(p <= 0)
                {
                    SetWorstFloat(Magic_Sell, 0);
                    OpenFirstOrder(POSITION_TYPE_SELL, Magic_Sell);
                    SetRevUsed(Magic_Buy, true);
                    Print("🔁 Buy ", nb, " ไม้ แท่งปิดแล้วยังไม่กำไร (", DoubleToString(p, 2), ") -> เปิด Sell 1 ไม้");
                }
            }
        }
        if(Enable_Buy && ns >= Reverse_After_Orders && nb == 0 && !RevUsed(Magic_Sell))
        {
            if(g_rev_trig_s == 0) g_rev_trig_s = cb;
            else if(cb > g_rev_trig_s)
            {
                g_rev_trig_s = cb;
                double p = SideProfit(POSITION_TYPE_SELL, Magic_Sell);
                if(p <= 0)
                {
                    SetWorstFloat(Magic_Buy, 0);
                    OpenFirstOrder(POSITION_TYPE_BUY, Magic_Buy);
                    SetRevUsed(Magic_Sell, true);
                    Print("🔁 Sell ", ns, " ไม้ แท่งปิดแล้วยังไม่กำไร (", DoubleToString(p, 2), ") -> เปิด Buy 1 ไม้");
                }
            }
        }
        return;
    }
    datetime wb = iTime(_Symbol, Reverse_Wait_TF, 0);

    // Buy ติดอยู่หลายไม้ -> ราคาเด้งขึ้นถึงราคาไม้ Buy ที่ N -> เปิด Sell (หรือรอแท่งถัดไปก่อน)
    if(Enable_Sell && nb >= Reverse_After_Orders && ns == 0 && !RevUsed(Magic_Buy))
    {
        double lvl = NthOrderPrice(POSITION_TYPE_BUY, Magic_Buy, Reverse_At_Order);
        bool hit = (lvl > 0 && SymbolInfoDouble(_Symbol, SYMBOL_BID) >= lvl - Reverse_Early_USD);
        if(Reverse_Wait_Bar && hit && g_rev_trig_b == 0)
        {
            g_rev_trig_b = wb;
            Print("🔁 ราคาถึงไม้ Buy ที่ ", Reverse_At_Order, " แล้ว -> รอแท่งถัดไปก่อนเปิด Sell");
        }
        bool go = Reverse_Wait_Bar ? (g_rev_trig_b > 0 && wb > g_rev_trig_b) : hit;
        if(go)
        {
            g_rev_trig_b = 0;
            SetWorstFloat(Magic_Sell, 0);
            OpenFirstOrder(POSITION_TYPE_SELL, Magic_Sell);
            SetRevUsed(Magic_Buy, true);
            Print("🔁 ราคาเด้งกลับถึงไม้ Buy ที่ ", Reverse_At_Order, " (", DoubleToString(lvl, _Digits), ") -> เปิด Sell");
        }
    }

    // Sell ติดอยู่หลายไม้ -> ราคาย่อลงถึงราคาไม้ Sell ที่ N -> เปิด Buy
    if(Enable_Buy && ns >= Reverse_After_Orders && nb == 0 && !RevUsed(Magic_Sell))
    {
        double lvl = NthOrderPrice(POSITION_TYPE_SELL, Magic_Sell, Reverse_At_Order);
        bool hit = (lvl > 0 && SymbolInfoDouble(_Symbol, SYMBOL_ASK) <= lvl + Reverse_Early_USD);
        if(Reverse_Wait_Bar && hit && g_rev_trig_s == 0)
        {
            g_rev_trig_s = wb;
            Print("🔁 ราคาถึงไม้ Sell ที่ ", Reverse_At_Order, " แล้ว -> รอแท่งถัดไปก่อนเปิด Buy");
        }
        bool go = Reverse_Wait_Bar ? (g_rev_trig_s > 0 && wb > g_rev_trig_s) : hit;
        if(go)
        {
            g_rev_trig_s = 0;
            SetWorstFloat(Magic_Buy, 0);
            OpenFirstOrder(POSITION_TYPE_BUY, Magic_Buy);
            SetRevUsed(Magic_Sell, true);
            Print("🔁 ราคาย่อกลับถึงไม้ Sell ที่ ", Reverse_At_Order, " (", DoubleToString(lvl, _Digits), ") -> เปิด Buy");
        }
    }
}

//+------------------------------------------------------------------+
//| ไม้ที่เลือกอยู่ (m_position) อยู่ในชุดนี้ไหม                         |
//| combined = true -> นับทั้ง Buy และ Sell ของ EA นี้รวมกันเป็นชุดเดียว  |
//+------------------------------------------------------------------+
bool InBasket(ENUM_POSITION_TYPE pos_type, ulong magic_num, bool combined)
{
    if(m_position.Symbol() != _Symbol) return false;
    if(combined)
        return (PMagic() == Magic_Buy  && m_position.PositionType() == POSITION_TYPE_BUY) ||
               (PMagic() == Magic_Sell && m_position.PositionType() == POSITION_TYPE_SELL);
    return PMagic() == magic_num && m_position.PositionType() == pos_type;
}

// เป้ากำไรของชุด (ใช้แสดงผล): โหมดกู้คืน / เป้าคงที่ / ฉุกเฉิน / ปกติ เอาตัวที่ถึงก่อน
double BasketTarget(double total_lot, ulong key)
{
    if(Use_Emergency_DD && -GetWorstFloat(key) >= AccountInfoDouble(ACCOUNT_BALANCE) * Emergency_DD_Pct / 100.0)
        return Emergency_DD_Profit;
    if(Use_Lot_Target) return LotTarget(total_lot);
    if(Use_Ladder_Target) return LadderTarget(total_lot);
    if(RecoveryMode(key)) return MathMax(GetRecoveryTarget(key), g_MinClose);
    double t = (total_lot / 0.01) * USC_Target_Per_01_Lot;
    if(Use_Fixed_Basket_Target) t = MathMin(t, g_FixedTarget);
    if(Use_Emergency_Cut && total_lot >= g_EmLot) t = MathMin(t, g_EmProfit);
    return MathMax(t, g_MinClose);
}

//+------------------------------------------------------------------+
void CheckBasketProfit(ENUM_POSITION_TYPE pos_type, ulong magic_num, bool combined = false)
{
    double total_profit = 0;
    double total_lot = 0;
    int n_orders = 0, n_b = 0, n_s = 0;
    datetime newest_open = 0;

    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(m_position.SelectByIndex(i))
        {
            if(InBasket(pos_type, magic_num, combined))
            {
                total_profit += m_position.Profit() + m_position.Swap() + m_position.Commission();
                total_lot += m_position.Volume();
                n_orders++;
                if(m_position.PositionType() == POSITION_TYPE_BUY) n_b++; else n_s++;
                if(m_position.Time() > newest_open) newest_open = m_position.Time();
            }
        }
    }

    // 🎯 ฝั่งเดียว ไม้น้อย: ปิดที่กำไรตามล็อตรวม (ไม่รอเป้าใหญ่/เทรล)
    if(Use_Small_Target && total_lot > 0 && n_orders <= Small_Max_Orders && (n_b == 0 || n_s == 0))
    {
        double st = (total_lot / 0.01) * Small_Per_01_Lot;
        if(total_profit >= st)
        {
            for(int i = PositionsTotal() - 1; i >= 0; i--)
                if(m_position.SelectByIndex(i) && InBasket(pos_type, magic_num, combined))
                    trade.PositionClose(m_position.Ticket());
            SetTrailPeak(magic_num, 0);
            g_last_close = TimeCurrent(); g_close_price = SymbolInfoDouble(_Symbol, SYMBOL_BID); g_close_orders = n_orders;
            Print("🎯 ฝั่งเดียว ", n_orders, " ไม้ (Lot ", DoubleToString(total_lot, 2), ") ถึงเป้า ", DoubleToString(st, 2), " -> ปิด กำไร ", DoubleToString(total_profit, 2));
            return;
        }
    }

    if(total_lot > 0)
    {
        double target_profit = (total_lot / 0.01) * USC_Target_Per_01_Lot;
        bool should_close = false;
        string close_reason = "";

        // จำยอดติดลบหนักสุดของชุดนี้ไว้
        if(total_profit < GetWorstFloat(magic_num)) SetWorstFloat(magic_num, total_profit);

        bool em_dd = Use_Emergency_DD &&
                     -GetWorstFloat(magic_num) >= AccountInfoDouble(ACCOUNT_BALANCE) * Emergency_DD_Pct / 100.0;
        if(em_dd)
        {
            should_close = (total_profit >= Emergency_DD_Profit);
            close_reason = StringFormat("ฉุกเฉิน เคยติดลบ %.0f ปิดที่กำไร %.0f", GetWorstFloat(magic_num), Emergency_DD_Profit);
        }
        else if(Use_Lot_Target)
        {
            double lt = LotTarget(total_lot);
            if(total_profit >= lt)
            {
                should_close = true;
                close_reason = "เป้าตาม Lot " + DoubleToString(lt, 2);
            }
        }
        else if(Use_Ladder_Target)
        {
            double lt = LadderTarget(total_lot);
            if(total_profit >= lt)
            {
                should_close = true;
                close_reason = "เป้าขั้นบันได " + DoubleToString(lt, 2);
            }
        }
        else if(RecoveryMode(magic_num))
        {
            double rec_target = GetRecoveryTarget(magic_num);
            if(total_profit >= rec_target)
            {
                should_close = true;
                close_reason = "โหมดกู้คืน กำไรถึง " + DoubleToString(rec_target, 2);
            }
        }
        else if(Use_Fixed_Basket_Target && total_profit >= g_FixedTarget)
        {
            should_close = true;
            close_reason = "กำไรรวมถึงเป้า " + DoubleToString(g_FixedTarget, 2) + " USC";
        }
        else if(Use_Emergency_Cut && total_lot >= g_EmLot && total_profit >= g_EmProfit)
        {
            should_close = true;
            close_reason = "ตัดกำไรฉุกเฉิน";
        }
        else if(total_profit >= target_profit)
        {
            should_close = true;
            close_reason = "รวบกำไรปกติ";
        }

        // เงื่อนไขก่อนปิด: ถือไม้ล่าสุดครบเวลา และกำไรรวมถึงขั้นต่ำ
        if(should_close)
        {
            bool hold_ok = (Min_Hold_Seconds <= 0) || (TimeCurrent() - newest_open >= Min_Hold_Seconds);
            if(!hold_ok || (!em_dd && total_profit < g_MinClose)) should_close = false;
        }

        // 📈 Trailing: ถึงเป้าแล้วยังไม่ปิด จำกำไรสูงสุด ปิดเมื่อย่อเกิน % (ไม่ต่ำกว่าเป้า) - โหมดฉุกเฉินปิดทันที
        if(Use_Basket_Trail && !em_dd)
        {
            double floor_t = BasketTarget(total_lot, magic_num);
            double pk = GetTrailPeak(magic_num);
            // ตัวเผื่อ: เริ่มตาม/ล็อกที่ เป้า + Close_Buffer_USD กันปิดจริงได้ต่ำกว่าเป้า (ราคาขยับระหว่างปิด/spread)
            double fl = floor_t + Close_Buffer_USD;
            if(should_close && total_profit >= fl && total_profit > pk) { pk = total_profit; SetTrailPeak(magic_num, pk); }
            if(pk > 0)
            {
                double lock = MathMax(fl, pk * (1.0 - Basket_Trail_Pct / 100.0));
                should_close = (total_profit <= lock && total_profit > 0); // ไม่ปิดตอนติดลบ
                if(should_close) close_reason = StringFormat("Trailing สูงสุด %.2f ล็อก %.2f", pk, lock);
            }
            else should_close = false;
        }

        if(should_close)
        {
            for(int i = PositionsTotal() - 1; i >= 0; i--)
            {
                if(m_position.SelectByIndex(i))
                {
                    if(InBasket(pos_type, magic_num, combined))
                    {
                        trade.PositionClose(m_position.Ticket());
                    }
                }
            }
            SetTrailPeak(magic_num, 0); // ล้างกำไรสูงสุด ไม่ให้ชุดใหม่ถูกปิดทันที
            g_last_close   = TimeCurrent();
            g_close_price  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            g_close_orders = n_orders;
            string side = combined ? "BUY+SELL" : ((pos_type == POSITION_TYPE_BUY) ? "BUY" : "SELL");
            Print("รวบยกแผงเรียบร้อย! ", side, " [", close_reason, "] กำไรรวม: ", total_profit, " Lot รวม: ", total_lot);
            if(TG_Notify_Close)
                TgSend(StringFormat("💰 ปิดชุด %s (%s)\n[%s]\nกำไร: %.2f | Lot รวม: %.2f\nBalance: %.2f",
                                    side, _Symbol, close_reason,
                                    total_profit, total_lot, AccountInfoDouble(ACCOUNT_BALANCE)));
        }
    }
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| 🚀 กราฟพุ่งสวนแรง -> หยุดถัว รอย่อกลับ Spike_Retrace_Pct %        |
//+------------------------------------------------------------------+
datetime g_unlock_time = 0, g_lock_try = 0;
double   g_unlock_price = 0; int g_unlock_dir = 0; // จุดที่ปลดล็อก / ฝั่งที่ติด (1=Buy, -1=Sell)
ulong LockMagic() { return Magic_Buy + 7; }
bool MarginLow() // Margin Level ต่ำกว่าเกณฑ์หยุดถัว
{
    if(!Use_Margin_Guard) return false;
    double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
    return (ml > 0 && ml < Margin_Stop_Grid);
}
void CloseLock()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == LockMagic())
            trade.PositionClose(m_position.Ticket());
}
bool g_flip_ok = false; // หลังล็อก: เทรนด์ต้องเคยหันไปทางอื่นก่อน ถึงจะปลดได้ (กันล็อก-ปลดวนซ้ำ)
// ส่งไม้ล็อกเท่าที่มาร์จิ้นพอ คืนค่าล็อตที่เปิดได้
double SendLock(double want, bool sell)
{
    double step = (lot_step > 0) ? lot_step : 0.01;
    double price = sell ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double m1 = 0;
    if(OrderCalcMargin(sell ? ORDER_TYPE_SELL : ORDER_TYPE_BUY, _Symbol, 1.0, price, m1) && m1 > 0)
    {
        double afford = MathFloor(AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.95 / m1 / step + 1e-9) * step;
        if(afford < want) want = afford;
    }
    want = MathFloor(want / step + 1e-9) * step;
    if(want < min_lot) return 0;
    double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX); if(vmax <= 0) vmax = want;
    trade.SetExpertMagicNumber(LockMagic());
    double done = 0, v = want;
    while(v >= min_lot)
    {
        double part = MathMin(v, vmax);
        bool ok = sell ? trade.Sell(part, _Symbol, 0, 0, 0, "Lock Sell") : trade.Buy(part, _Symbol, 0, 0, 0, "Lock Buy");
        if(!ok) break;
        done += part; v = NormalizeDouble(v - part, 2);
    }
    return done;
}
// ---------- 🔒 ล็อกแบบสวิง ----------
double g_sw_ref = 0, g_sw_hi = 0, g_sw_entry = 0;
bool   g_sw_armed = false, g_sw_init = false, g_want_hedged = true;
int    g_sw_state = -1;   // 0 = ล็อกเต็ม, 1 = เปิดรับฝั่งที่ติด
datetime g_sw_try = 0;
double LotMargin(double v, bool sell)
{
    double m = 0, price = sell ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    if(!OrderCalcMargin(sell ? ORDER_TYPE_SELL : ORDER_TYPE_BUY, _Symbol, v, price, m)) return DBL_MAX;
    return m;
}
void SwingReset() { g_sw_init = false; g_sw_state = -1; g_want_hedged = true; g_sw_armed = false; }
void CloseLockType(ENUM_POSITION_TYPE t)
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == LockMagic() && m_position.PositionType() == t)
            trade.PositionClose(m_position.Ticket());
}
// true = ยังอยู่ในโหมดล็อก (หยุดระบบปกติ), false = จบล็อก กลับระบบปกติ
bool SwingLock(double bl, double sl)
{
    bool stuck_buy = (bl > sl);
    double V = MathAbs(bl - sl);
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    double u = stuck_buy ? -bid : bid;   // u เพิ่ม = ราคาสวนฝั่งที่ติด
    ENUM_POSITION_TYPE lock_t = stuck_buy ? POSITION_TYPE_SELL : POSITION_TYPE_BUY;
    double lb = 0, ls = 0, lv = 0, lsum = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == LockMagic())
        {
            if(m_position.PositionType() == POSITION_TYPE_BUY) lb += m_position.Volume(); else ls += m_position.Volume();
            if(m_position.PositionType() == lock_t) { lv += m_position.Volume(); lsum += m_position.Volume() * m_position.PriceOpen(); }
        }
    double net  = (bl + lb) - (sl + ls);
    double expo = stuck_buy ? net : -net;         // ล็อตที่เปิดรับฝั่งที่ติดอยู่
    int st = (expo >= min_lot) ? 1 : 0;
    if(!g_sw_init) { g_sw_init = true; g_sw_ref = u; g_sw_hi = u; g_sw_entry = u; g_sw_armed = false; g_sw_state = st; }
    if(st != g_sw_state)
    {
        if(st == 0) { g_sw_ref = u; g_sw_hi = u; g_sw_armed = false; }
        else g_sw_entry = u;
        g_sw_state = st;
    }
    if(u > g_sw_hi) g_sw_hi = u;
    double R = iHigh(_Symbol, Swing_TF, 1) - iLow(_Symbol, Swing_TF, 1);
    if(R < 1.0) R = 1.0;
    bool spread_ok = (ask - bid) <= Unlock_Max_Spread;
    MqlDateTime ut; TimeToStruct(GetThaiTime(), ut);
    int um = ut.hour * 60 + ut.min;
    bool no_win = (No_Unlock_From <= No_Unlock_To) ? (um >= No_Unlock_From && um < No_Unlock_To)
                                                   : (um >= No_Unlock_From || um < No_Unlock_To);
    bool can_try = (TimeCurrent() - g_sw_try >= 5);
    string sd = stuck_buy ? "Buy" : "Sell", ld = stuck_buy ? "Sell" : "Buy";

    // (A) ราคากลับไปทางฝั่งที่ติด: ไม้ล็อกเคยกำไร -> ปิดตอนกำไรเหลือ Swing_BE_Buffer (ข้ามไปแล้วก็ปิดทันที)
    if(lv > 0)
    {
        double avgU = stuck_buy ? -(lsum / lv) : (lsum / lv);
        double pu = u - avgU;                     // กำไรไม้ล็อกต่อ 1 หน่วยราคา
        if(pu >= MathMax(Swing_Arm_USD, R * Swing_Arm_Pct / 100.0)) g_sw_armed = true;
        // มาร์จิ้นว่างต้องพอล็อกกลับได้เต็ม ถึงจะยอมปิดไม้ล็อก
        bool room = AccountInfoDouble(ACCOUNT_MARGIN_FREE) >= LotMargin(lv, stuck_buy) * Swing_Margin_X;
        if(g_sw_armed && pu <= Swing_BE_Buffer && spread_ok && !no_win && room)
        {
            CloseLockType(lock_t);
            g_sw_armed = false; g_want_hedged = false; g_sw_entry = u; g_sw_state = 1;
            Print("🔓 สวิง: ราคากลับทาง ", sd, " -> ปิดไม้ล็อก ", ld, " ", DoubleToString(lv, 2), " ที่ทุน (", DoubleToString(pu, 2), "$)");
            if(lb + ls - lv < min_lot)            // ไม่มีไม้ล็อกเหลือ -> กลับระบบปกติ
            {
                g_unlock_time = TimeCurrent(); g_unlock_dir = stuck_buy ? 1 : -1;
                g_unlock_price = stuck_buy ? bid : ask;
                SwingReset();
                return false;
            }
            return true;
        }
    }
    double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
    if(st == 1)
    {
        // (C) เปิดรับอยู่ แล้วราคาพุ่งสวน Swing_Relock_Pct ของแท่ง / มาร์จิ้นต่ำ / ล็อกยังไม่ครบ -> ล็อก
        bool relock = (u >= g_sw_entry + R * Swing_Relock_Pct / 100.0) || (ml > 0 && ml < Margin_Lock_Pct) || g_want_hedged;
        if(relock && can_try)
        {
            g_sw_try = TimeCurrent(); g_want_hedged = true;
            double d = SendLock(expo, stuck_buy);
            if(d > 0) Print("🔒 สวิง: ราคาพุ่งสวน -> ล็อก ", ld, " ", DoubleToString(d, 2), " / ", DoubleToString(expo, 2), " | Margin ", DoubleToString(ml, 1), "%");
        }
        return true;
    }
    // (B) ล็อกเต็มอยู่ ราคาสวนไปอย่างน้อย 1 แท่ง แล้วย่อจากจุดสุด Swing_Add_Pct ของแท่ง -> เปิดฝั่งที่ติดเพิ่ม
    bool room_add = AccountInfoDouble(ACCOUNT_MARGIN_FREE) >= (LotMargin(V, !stuck_buy) + LotMargin(V, stuck_buy)) * Swing_Margin_X;
    if(g_sw_hi >= g_sw_ref + R && u <= g_sw_hi - R * Swing_Add_Pct / 100.0 && spread_ok && can_try && V >= min_lot && room_add)
    {
        g_sw_try = TimeCurrent();
        double d = SendLock(V, !stuck_buy);
        if(d > 0)
        {
            g_want_hedged = false;
            Print("📉 สวิง: สวนแล้วย่อ ", DoubleToString(Swing_Add_Pct, 0), "% ของแท่ง -> เปิด ", sd, " เพิ่ม ", DoubleToString(d, 2));
        }
    }
    return true;
}

// true = ล็อกอยู่ -> หยุดระบบปกติทั้งหมด (ไม่ถัว/ไม่เปิด/ไม่ปิดตะกร้า)
bool MarginGuard()
{
    if(!Use_Margin_Guard) return false;
    double bl = SideLots(POSITION_TYPE_BUY, Magic_Buy), sl = SideLots(POSITION_TYPE_SELL, Magic_Sell);
    double lk = 0, lp = 0; int lt = -1;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == LockMagic())
        { lk += m_position.Volume(); lp += m_position.Profit() + m_position.Swap() + m_position.Commission(); lt = (int)m_position.PositionType(); }
    if(lk > 0)
    {
        if(bl + sl <= 0) { CloseLock(); SwingReset(); Print("🔓 ไม่มีไม้ค้างแล้ว -> ปิดไม้ล็อก"); return false; }
        double fl = GetCurrentFloatingProfit() + lp;
        if(fl >= 0)
        {
            CloseAllPositions(); CloseLock(); SwingReset();
            Print("🔓 ยอดรวม (รวมไม้ล็อก) กลับมาเป็นบวก ", DoubleToString(fl, 2), " -> ปิดทั้งหมด");
            return true;
        }
        if(Lock_Mode == 1) return SwingLock(bl, sl);
        bool stuck_buy = (lt == (int)POSITION_TYPE_SELL);
        // ล็อกยังไม่ครบ (มาร์จิ้นไม่พอตอนแรก) -> เติมเท่าที่มาร์จิ้นพอ ทุก 1 นาที
        double need = MathAbs(bl - sl) - lk;
        if(need >= min_lot && ((bl > sl) == stuck_buy) && TimeCurrent() - g_lock_try >= 60)
        {
            g_lock_try = TimeCurrent();
            double d = SendLock(need, stuck_buy);
            if(d > 0) Print("🔒 เติมไม้ล็อก ", DoubleToString(d, 2), " (ยังขาด ", DoubleToString(need - d, 2), ")");
        }
        int tr = StructTrendTF(Unlock_TF);
        bool fav = (stuck_buy && tr == 1) || (!stuck_buy && tr == -1);
        if(!fav) g_flip_ok = true;   // เทรนด์เคยหันไปทางอื่นแล้ว
        // ห้ามปลดตอน spread กว้าง / ช่วงตลาดปิด-เปิด
        double spr = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
        if(spr > Unlock_Max_Spread) return true;
        MqlDateTime ut; TimeToStruct(GetThaiTime(), ut);
        int um = ut.hour * 60 + ut.min;
        bool no_win = (No_Unlock_From <= No_Unlock_To) ? (um >= No_Unlock_From && um < No_Unlock_To)
                                                       : (um >= No_Unlock_From || um < No_Unlock_To);
        if(no_win) return true;
        if(fav && g_flip_ok)
        {
            CloseLock(); g_unlock_time = TimeCurrent(); g_flip_ok = false;
            g_unlock_dir = stuck_buy ? 1 : -1;
            g_unlock_price = stuck_buy ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            Print("🔓 เทรนด์ ", EnumToString(Unlock_TF), " กลับมาทาง ", (stuck_buy ? "Buy" : "Sell"), " -> ปลดล็อก (ไม้ล็อก ", DoubleToString(lp, 2), ")");
            return false;
        }
        return true;
    }
    if(bl + sl <= 0) { g_unlock_price = 0; g_unlock_dir = 0; return false; }
    double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
    // ปลดล็อกแล้วโดนหลอก: ราคาสวนกลับเกินจุดปลด -> ล็อกใหม่ทันที (ไม่ต้องรอเวลา/มาร์จิ้น)
    bool relock = false;
    if(Relock_Gap_USD > 0 && g_unlock_price > 0)
    {
        double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        if(g_unlock_dir == 1 && bl > sl && bid <= g_unlock_price - Relock_Gap_USD) relock = true;
        if(g_unlock_dir == -1 && sl > bl && ask >= g_unlock_price + Relock_Gap_USD) relock = true;
    }
    if(!relock)
    {
        if(ml <= 0 || ml >= Margin_Lock_Pct) return false;
        if(TimeCurrent() - g_unlock_time < Lock_Cooldown_Min * 60) return false;
    }
    if(TimeCurrent() - g_lock_try < (relock ? 5 : 60)) return false;
    g_lock_try = TimeCurrent();
    double net = bl - sl;
    if(MathAbs(net) < min_lot) return false;
    double d = SendLock(MathAbs(net), net > 0);
    bool ok = (d > 0);
    if(ok) { g_unlock_price = 0; g_unlock_dir = 0; g_flip_ok = false; }
    Print((relock ? "🔒 ปลดแล้วราคาสวนกลับ -> ล็อกใหม่ทันที | Margin " : "🔒 Margin Level "), DoubleToString(ml, 1), "% -> ล็อกไม้ ",
          (net > 0 ? "Sell " : "Buy "), DoubleToString(d, 2), " / ", DoubleToString(MathAbs(net), 2), (ok ? "" : " (มาร์จิ้นไม่พอ)"));
    return ok;
}

bool SpikePaused(ENUM_POSITION_TYPE pos_type)
{
    int k = (pos_type == POSITION_TYPE_BUY) ? 0 : 1;
    if(!Use_Spike_Pause) { g_sp_on[k] = false; return false; }
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    if(!g_sp_on[k])
    {
        double atr = 0; int n = 0;
        for(int i = 1; i <= 14; i++) { double h = iHigh(_Symbol, Spike_TF, i), l = iLow(_Symbol, Spike_TF, i); if(h > 0 && l > 0) { atr += h - l; n++; } }
        if(n == 0) return false;
        atr /= n;
        double lim = atr * Spike_ATR_Mult;
        // แท่งปัจจุบัน หรือแท่งที่เพิ่งปิด พุ่งสวนฝั่งที่ถืออยู่ (Buy ติด = พุ่งลง / Sell ติด = พุ่งขึ้น)
        for(int s = 0; s <= 1; s++)
        {
            double o = iOpen(_Symbol, Spike_TF, s);
            double c = (s == 0) ? bid : iClose(_Symbol, Spike_TF, s);
            if(o <= 0 || c <= 0) continue;
            double mv = (k == 0) ? (o - c) : (c - o);
            if(mv >= lim)
            {
                g_sp_on[k] = true; g_sp_start[k] = o; g_sp_ext[k] = bid; g_sp_time[k] = TimeCurrent();
                Print("🚀 ", (k == 0 ? "Buy" : "Sell"), ": กราฟพุ่งสวนแรง ", DoubleToString(mv, 2), "$ (ATR x", DoubleToString(Spike_ATR_Mult, 1), " = ", DoubleToString(lim, 2), "$) -> หยุดถัว รอย่อกลับ ", DoubleToString(Spike_Retrace_Pct, 0), "%");
                break;
            }
        }
        if(!g_sp_on[k]) return false;
    }
    // ตามจุดสุดของการพุ่ง
    if(k == 0 && bid < g_sp_ext[k]) g_sp_ext[k] = bid;
    if(k == 1 && bid > g_sp_ext[k]) g_sp_ext[k] = bid;
    double leg = MathAbs(g_sp_start[k] - g_sp_ext[k]);
    double back = (k == 0) ? (bid - g_sp_ext[k]) : (g_sp_ext[k] - bid);
    bool done = (leg > 0 && back >= leg * Spike_Retrace_Pct / 100.0);
    bool timeout = (Spike_Max_Wait_Min > 0 && TimeCurrent() - g_sp_time[k] >= Spike_Max_Wait_Min * 60);
    if(done || timeout)
    {
        g_sp_on[k] = false;
        Print("🚀 ", (k == 0 ? "Buy" : "Sell"), (done ? ": ราคาย่อกลับแล้ว " : ": รอครบเวลา "), "(จุดสุด ", DoubleToString(g_sp_ext[k], _Digits), ") -> ถัวต่อ");
        return false;
    }
    return true;
}

//| 📌 แก้ไข CheckAndOpenGrid ให้ส่งค่า next_lot ไปคำนวณระยะ             |
//+------------------------------------------------------------------+
// 🧩 ชุดถัวระหว่างล็อก (Magic แยก) : ปิดเองเมื่อได้กำไร, เปิดเพิ่มได้เฉพาะตอนล็อกอยู่
ulong RecMagic() { return Magic_Buy + 8; }
void RecoveryGrid()
{
    if(!Lock_Grid) return;
    double rl = 0, rp = 0; int rn = 0;
    double rlo = DBL_MAX, rhi = 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == RecMagic())
        {
            rn++; rl += m_position.Volume(); rp += m_position.Profit() + m_position.Swap() + m_position.Commission();
            rlo = MathMin(rlo, m_position.PriceOpen()); rhi = MathMax(rhi, m_position.PriceOpen());
        }
    double cs = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE); if(cs <= 0) cs = 100;
    if(rn > 0 && rp >= rl * Lock_Grid_TP_USD * cs)
    {
        for(int i = PositionsTotal() - 1; i >= 0; i--)
            if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == RecMagic())
                trade.PositionClose(m_position.Ticket());
        Print("🧩 ชุดถัวระหว่างล็อก ", rn, " ไม้ ปิดกำไร ", DoubleToString(rp, 2));
        return;
    }
    // เปิดเพิ่มได้เฉพาะตอนมีไม้ล็อกอยู่
    bool locked = false;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == LockMagic()) { locked = true; break; }
    if(!locked) return;
    double bl = SideLots(POSITION_TYPE_BUY, Magic_Buy), sl = SideLots(POSITION_TYPE_SELL, Magic_Sell);
    if(bl == sl) return;
    bool buy = (bl > sl);
    ENUM_POSITION_TYPE pt = buy ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
    ulong mg = buy ? Magic_Buy : Magic_Sell;
    int n = CountPositions(pt, mg) + rn;
    double ext = buy ? rlo : rhi;
    if(rn == 0) ext = buy ? DBL_MAX : 0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
        if(m_position.SelectByIndex(i) && m_position.Symbol() == _Symbol && PMagic() == mg && m_position.PositionType() == pt)
            ext = buy ? MathMin(ext, m_position.PriceOpen()) : MathMax(ext, m_position.PriceOpen());
    if(ext == DBL_MAX || ext == 0) return;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    if(ask - bid > Unlock_Max_Spread) return;
    double next_lot = CalculateNextLot(n + 1);
    int dist = CalculateDistance(n, next_lot);
    double price = buy ? ask : bid;
    bool far = buy ? (price <= ext - dist * _Point) : (price >= ext + dist * _Point);
    if(!far) return;
    if(SpikePaused(pt)) return;
    if(LotMargin(next_lot, !buy) > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.95) return;   // มาร์จิ้นไม่พอ
    trade.SetExpertMagicNumber(RecMagic());
    bool ok = buy ? trade.Buy(next_lot, _Symbol, 0, 0, 0, "Lock Grid Buy") : trade.Sell(next_lot, _Symbol, 0, 0, 0, "Lock Grid Sell");
    if(ok) Print("🧩 ล็อกอยู่ -> ถัว ", (buy ? "Buy " : "Sell "), DoubleToString(next_lot, 2), " (ไม้ที่ ", n + 1, ", ชุดแยก)");
}

void CheckAndOpenGrid(ENUM_POSITION_TYPE pos_type, ulong magic_num)
{
    if(ea_paused) return; // สั่งหยุดผ่าน Telegram: ไม่เปิดไม้แก้เพิ่ม
    if(g_news_block) return; // 📰 ช่วงข่าวแรง: หยุดถัว พ้นเวลาแล้วค่อยถัวต่อจากราคาปัจจุบัน
    if(g_open_block) return; // ⏸️ ตลาดเพิ่งเปิด: รอก่อน
    if(Spike_First_Only ? !g_spread_ok : !g_calm) return;   // Spread กว้าง (หรือวิ่งแรง ถ้าไม่ได้ตั้งพักเฉพาะไม้แรก): รอก่อน
    int total_orders = 0;
    double extreme_price = (pos_type == POSITION_TYPE_BUY) ? DBL_MAX : 0;
    datetime first_time = 0;
    
    for(int i = 0; i < PositionsTotal(); i++)
    {
        if(m_position.SelectByIndex(i))
        {
            if(m_position.Symbol() == _Symbol && PMagic() == magic_num && m_position.PositionType() == pos_type)
            {
                total_orders++;
                if(first_time == 0 || m_position.Time() < first_time) first_time = m_position.Time();
                if(pos_type == POSITION_TYPE_BUY && m_position.PriceOpen() < extreme_price) extreme_price = m_position.PriceOpen();
                if(pos_type == POSITION_TYPE_SELL && m_position.PriceOpen() > extreme_price) extreme_price = m_position.PriceOpen();
            }
        }
    }
    
    if(total_orders == 0) g_sp_on[(pos_type == POSITION_TYPE_BUY) ? 0 : 1] = false;   // 🚀 ตะกร้าปิดแล้ว ล้างสถานะพุ่งแรง
    if(total_orders > 0 && extreme_price != DBL_MAX && extreme_price != 0)
    {
        // คำนวณ Lot ก่อน แล้วจึงนำ Lot ไปเช็คว่าจะต้องยืดระยะห่างเป็น 1000 หรือไม่
        double next_lot = CalculateNextLot(total_orders + 1);
        if(Use_Time_Lot && first_time > 0)
        {
            int mins = (int)((TimeCurrent() - first_time) / (60 * MathMax(1, Time_Lot_Minutes))) + 1;
            next_lot = MathFloor(Initial_Lot * mins / lot_step + 1e-9) * lot_step;
            double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
            if(next_lot > vmax) next_lot = vmax;
            if(next_lot < min_lot) next_lot = min_lot;
        }
        int required_distance = CalculateDistance(total_orders, next_lot);
        
        m_symbol.RefreshRates();
        double current_price = (pos_type == POSITION_TYPE_BUY) ? m_symbol.Ask() : m_symbol.Bid();
        double distance_points = MathAbs(current_price - extreme_price) / _Point;
        
        if(MarginLow()) return;             // 🔒 มาร์จิ้นเหลือน้อย: หยุดถัว
        if(SpikePaused(pos_type)) return;   // 🚀 พุ่งแรง: หยุดถัว รอย่อกลับ
        if(distance_points >= required_distance && GridSignal(pos_type))
        {
            trade.SetExpertMagicNumber(magic_num);
            if(pos_type == POSITION_TYPE_BUY && current_price < extreme_price)
            {
                if(trade.Buy(next_lot, _Symbol, 0, 0, 0, "Grid Buy")) RemoveAllTP(POSITION_TYPE_BUY, magic_num);
            }
            else if(pos_type == POSITION_TYPE_SELL && current_price > extreme_price)
            {
                if(trade.Sell(next_lot, _Symbol, 0, 0, 0, "Grid Sell")) RemoveAllTP(POSITION_TYPE_SELL, magic_num);
            }
        }
    }
}

//+------------------------------------------------------------------+
void OnTick()
{
    if(Export_Daily_Report && MQLInfoInteger(MQL_TESTER)) TrackDaily();
    ShowStatus();
    // ปุ่ม Algo Trading ปิดอยู่ -> ไม่ส่งคำสั่ง (กัน log ขึ้นรัว ๆ)
    if(!MQLInfoInteger(MQL_TESTER) &&
       (!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)))
    {
        Comment("⚠️ Algo Trading ปิดอยู่ - กดปุ่ม Algo Trading ให้เป็นสีเขียว");
        return;
    }
    if(!CheckAccountProtection()) return;
    RecoveryGrid();                         // 🧩 ชุดถัวระหว่างล็อก
    if(MarginGuard()) return;               // 🔒 ล็อกไม้อยู่: หยุดระบบปกติ
    
    if(Use_Daily_Profit && !daily_target_reached)
    {
        double closed_profit = GetDailyClosedProfit();
        double floating_profit = GetCurrentFloatingProfit();
        double total_today_profit = closed_profit + floating_profit;
        
        if(total_today_profit >= Daily_Profit_Goal)
        {
            daily_target_reached = true;
            CloseAllPositions(); 
            Print("🎯 กำไรรวมวันนี้ถึงเป้าแล้ว! ยอดปิดจริง: ", closed_profit, " ยอดค้าง: ", floating_profit, " รวม: ", total_today_profit, " สั่งปิดระบบรอขึ้นวันใหม่ตามเวลาไทย");
        }
    }
    
    DrawSR();
    g_calm = MarketCalm(g_calm_why);
    NewsUpdate();
    if(g_news_close && PositionsTotal() > 0)
    {
        double fp = GetCurrentFloatingProfit();
        if(fp > 0)
        {
            CloseAllPositions();
            Print("📰 ใกล้ข่าวแรง (", g_news_text, ") ปิดเก็บกำไร: ", fp);
        }
    }
    bool trading_allowed = IsAllowedToTrade() && !ea_paused && g_calm && !g_news_block && !MarginLow();
    // 🌙 ช่วงเทรดน้อย: ถ้าไม่มีไม้ค้างเลย ไม่เริ่มรอบใหม่ (หรือเริ่มได้แต่เงื่อนไขเข้ม)
    g_quiet_strict = false;
    if(Use_Quiet_Hours && trading_allowed &&
       CountPositions(POSITION_TYPE_BUY, Magic_Buy) + CountPositions(POSITION_TYPE_SELL, Magic_Sell) == 0)
    {
        MqlDateTime qt; TimeToStruct(GetThaiTime(), qt);
        bool in_q = (Quiet_Start_Hour <= Quiet_End_Hour) ? (qt.hour >= Quiet_Start_Hour && qt.hour < Quiet_End_Hour)
                                                         : (qt.hour >= Quiet_Start_Hour || qt.hour < Quiet_End_Hour);
        if(in_q) { if(Quiet_Block_All) trading_allowed = false; else g_quiet_strict = true; }
    }

    // ⏸️ ตลาดเพิ่งเปิด (ไม่มี tick นานเกิน Open_Gap_Min นาที = ตลาดปิดพัก/เสาร์-อาทิตย์)
    //    -> รอ Open_Wait_Min นาที ไม่เปิดไม้ใหม่ทุกแบบ (ไม้แรก/ถัว/ฝั่งตรงข้าม) ปิดกำไรยังทำได้
    g_open_block = false;
    if(Use_Open_Wait)
    {
        datetime now = TimeCurrent();
        // tick แรก (เพิ่งเริ่ม EA/เริ่มเทส): ดูเวลาแท่ง M1 ก่อนหน้าแทน ว่าตลาดเพิ่งเปิดหรือเปล่า
        datetime last = (g_last_tick > 0) ? g_last_tick : iTime(_Symbol, PERIOD_M1, 1);
        if(last > 0 && now - last >= Open_Gap_Min * 60)
        {
            g_open_wait_until = now + Open_Wait_Min * 60;
            Print("⏸️ ตลาดเพิ่งเปิด (หยุด ", (int)((now - last) / 60), " นาที) -> รอ ", Open_Wait_Min, " นาทีก่อนเทรด");
        }
        g_last_tick = now;
        if(now < g_open_wait_until) { g_open_block = true; trading_allowed = false; }
    }

    // 🛑 ช่วงหยุดเทรด (เวลาไทย): ไม่เริ่มรอบใหม่ ไม้ที่ค้างยังถัว/ปิดได้ตามปกติ
    if(Use_Stop_Hours)
    {
        MqlDateTime st; TimeToStruct(GetThaiTime(), st);
        bool in_s = (Stop_Start_Hour <= Stop_End_Hour) ? (st.hour >= Stop_Start_Hour && st.hour < Stop_End_Hour)
                                                       : (st.hour >= Stop_Start_Hour || st.hour < Stop_End_Hour);
        if(in_s) trading_allowed = false;
    }

    // 🎯 โหมดไม้เดียว: ไม่ใช้ระบบถัว/ปิดรวม/เปิดกลับทาง ปล่อยให้ SL/TP ปิดเอง
    if(Use_Single_Trade) { RunSingleTrade(trading_allowed); return; }
    if(Use_Ladder_Mode)  { RunLadder(trading_allowed); return; }

    // ⚖️ เริ่มรอบใหม่แบบ 2 ฝั่ง: ถ้าไม่มีไม้ทั้ง Buy และ Sell ให้เปิดพร้อมกันเลย
    // (ไม่รอสัญญาณแท่งเทียน) จากนั้นฝั่งไหนปิดกำไรไปแล้ว ไม้แรกรอบถัดไปจะใช้กฎเดิม
    // 🧮 ปิดรวม Buy+Sell: เช็คยอดรวมทุกไม้ก่อน (ใช้ key 0 เก็บยอดติดลบหนักสุดของชุดรวม)
    if(Use_Combined_Basket)
    {
        if(CountPositions(POSITION_TYPE_BUY, Magic_Buy) + CountPositions(POSITION_TYPE_SELL, Magic_Sell) == 0)
            SetWorstFloat(0, 0);
        else
            CheckBasketProfit(POSITION_TYPE_BUY, 0, true);
    }

    // ไม้กลับทางเปิดตอนมีไม้อยู่แล้ว: ถ้า Spike_First_Only ไม่ต้องรอแท่งวิ่งแรง
    bool grid_allowed = IsAllowedToTrade() && !ea_paused && !g_news_block && !g_open_block && (Spike_First_Only ? g_spread_ok : g_calm);
    if(Use_Reverse_Entry) CheckReverseEntry(grid_allowed);

    if(Use_Hedge_Start && Enable_Buy && Enable_Sell && trading_allowed &&
       CountPositions(POSITION_TYPE_BUY, Magic_Buy) == 0 && CountPositions(POSITION_TYPE_SELL, Magic_Sell) == 0)
    {
        SetWorstFloat(Magic_Buy, 0);
        SetWorstFloat(Magic_Sell, 0);
        OpenFirstOrder(POSITION_TYPE_BUY,  Magic_Buy);
        OpenFirstOrder(POSITION_TYPE_SELL, Magic_Sell);
    }

    if(Enable_Buy)
    {
        int buy_count = CountPositions(POSITION_TYPE_BUY, Magic_Buy);
        if(buy_count == 0)
        {
            SetWorstFloat(Magic_Buy, 0); // เริ่มชุดใหม่ ล้างยอดติดลบเดิม
            bool opp_s = CountPositions(POSITION_TYPE_SELL, Magic_Sell) > 0;
            bool sig_b = (Opp_Only_Reverse && opp_s) ? false
                       : (Use_Opp_Touch && opp_s) ? OppTouchSignal(POSITION_TYPE_BUY)
                       : (Use_Opp_Candle && opp_s) ? OppCandleSignal(POSITION_TYPE_BUY) : EntrySignal(POSITION_TYPE_BUY);
            if(!sig_b && opp_s && OppRunSignal(POSITION_TYPE_BUY)) sig_b = true;
            bool rescue_b = !sig_b && opp_s && RescueSignal(POSITION_TYPE_BUY);
            if(trading_allowed && (sig_b || rescue_b))
            {
                if(rescue_b && Rescue_Cover) g_lot_override = SideLots(POSITION_TYPE_SELL, Magic_Sell) + Initial_Lot;
                if(rescue_b) g_first_cmt = "Rescue Buy";
                OpenFirstOrder(POSITION_TYPE_BUY, Magic_Buy);
                if(rescue_b) Print("🛟 Sell ติดหลายไม้ + เทรนด์ขึ้น + แท่งเขียว -> เปิด Buy ตามเทรนด์");
            }
        }
        else
        {
            if(!Use_Combined_Basket) CheckBasketProfit(POSITION_TYPE_BUY, Magic_Buy);
            if(!RescueManage(POSITION_TYPE_BUY, Magic_Buy)) CheckAndOpenGrid(POSITION_TYPE_BUY, Magic_Buy);
        }
        UpdateBasketLine(POSITION_TYPE_BUY, Magic_Buy, Color_Buy_Line, "TURBOGOD3_Basket_TP_Buy_Line");
    }
    else
    {
        ObjectDelete(0, "TURBOGOD3_Basket_TP_Buy_Line"); 
    }
    
    if(Enable_Sell)
    {
        int sell_count = CountPositions(POSITION_TYPE_SELL, Magic_Sell);
        if(sell_count == 0)
        {
            SetWorstFloat(Magic_Sell, 0); // เริ่มชุดใหม่ ล้างยอดติดลบเดิม
            bool opp_b = CountPositions(POSITION_TYPE_BUY, Magic_Buy) > 0;
            bool sig_s = (Opp_Only_Reverse && opp_b) ? false
                       : (Use_Opp_Touch && opp_b) ? OppTouchSignal(POSITION_TYPE_SELL)
                       : (Use_Opp_Candle && opp_b) ? OppCandleSignal(POSITION_TYPE_SELL) : EntrySignal(POSITION_TYPE_SELL);
            if(!sig_s && opp_b && OppRunSignal(POSITION_TYPE_SELL)) sig_s = true;
            bool rescue_s = !sig_s && opp_b && RescueSignal(POSITION_TYPE_SELL);
            if(trading_allowed && (sig_s || rescue_s))
            {
                if(rescue_s && Rescue_Cover) g_lot_override = SideLots(POSITION_TYPE_BUY, Magic_Buy) + Initial_Lot;
                if(rescue_s) g_first_cmt = "Rescue Sell";
                OpenFirstOrder(POSITION_TYPE_SELL, Magic_Sell);
                if(rescue_s) Print("🛟 Buy ติดหลายไม้ + เทรนด์ลง + แท่งแดง -> เปิด Sell ตามเทรนด์");
            }
        }
        else
        {
            if(!Use_Combined_Basket) CheckBasketProfit(POSITION_TYPE_SELL, Magic_Sell);
            if(!RescueManage(POSITION_TYPE_SELL, Magic_Sell)) CheckAndOpenGrid(POSITION_TYPE_SELL, Magic_Sell);
        }
        UpdateBasketLine(POSITION_TYPE_SELL, Magic_Sell, Color_Sell_Line, "TURBOGOD3_Basket_TP_Sell_Line");
    }
    else
    {
         ObjectDelete(0, "TURBOGOD3_Basket_TP_Sell_Line"); 
    }
}

//+------------------------------------------------------------------+
void UpdateBasketLine(ENUM_POSITION_TYPE pos_type, ulong magic_num, color line_color, string line_name)
{
    if(Use_Combined_Basket) { ObjectDelete(0, line_name); return; } // ปิดรวม 2 ฝั่ง: เส้นแยกฝั่งไม่มีความหมาย
    double total_lot = 0;
    double total_cost = 0;
    double total_swap_comm = 0;

    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(m_position.SelectByIndex(i))
        {
            if(m_position.Symbol() == _Symbol && PMagic() == magic_num && m_position.PositionType() == pos_type)
            {
                total_lot += m_position.Volume();
                total_cost += m_position.Volume() * m_position.PriceOpen();
                total_swap_comm += m_position.Swap() + m_position.Commission();
            }
        }
    }

    if(total_lot > 0)
    {
        double avg_price = total_cost / total_lot;
        double target_profit = (total_lot / 0.01) * USC_Target_Per_01_Lot; 
        
        if(Use_Emergency_Cut && total_lot >= g_EmLot)
        {
            target_profit = g_EmProfit;
        }

        // ถ้าเปิดเป้ากำไรคงที่ และต่ำกว่าเป้าอื่น ให้เส้นแสดงตามเป้านี้
        if(Use_Fixed_Basket_Target && g_FixedTarget < target_profit)
        {
            target_profit = g_FixedTarget;
        }

        if(RecoveryMode(magic_num)) target_profit = GetRecoveryTarget(magic_num);
        if(Use_Ladder_Target) target_profit = LadderTarget(total_lot);

        double needed_profit_from_price = target_profit - total_swap_comm;
        
        double tick_value = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
        double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
        double point_value_per_lot = tick_value / (tick_size / _Point);
        double total_point_value = total_lot * point_value_per_lot;
        
        double target_price = 0;
        
        if(total_point_value > 0)
        {
            double points_needed = needed_profit_from_price / total_point_value;
            
            if(pos_type == POSITION_TYPE_BUY)
                target_price = avg_price + (points_needed * _Point);
            else if(pos_type == POSITION_TYPE_SELL)
                target_price = avg_price - (points_needed * _Point);
                
            if(ObjectFind(0, line_name) < 0)
            {
                ObjectCreate(0, line_name, OBJ_HLINE, 0, 0, target_price);
                ObjectSetInteger(0, line_name, OBJPROP_COLOR, line_color);
                ObjectSetInteger(0, line_name, OBJPROP_STYLE, STYLE_DASH); 
                ObjectSetInteger(0, line_name, OBJPROP_WIDTH, 2);
                ObjectSetString(0, line_name, OBJPROP_TEXT, "Basket TP");
                ObjectSetInteger(0, line_name, OBJPROP_HIDDEN, true); 
            }
            else
            {
                ObjectSetDouble(0, line_name, OBJPROP_PRICE, target_price);
                ObjectSetInteger(0, line_name, OBJPROP_COLOR, line_color); 
            }
        }
    }
    else
    {
        ObjectDelete(0, line_name);
    }
}
//+------------------------------------------------------------------+
