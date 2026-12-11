# EA POSEIDON (MT5)

EA สำหรับ MetaTrader 5 เทรดทองคำ XAUUSDc / XAUUSDk (บัญชี Cent)
แต่ละโฟลเดอร์มีทั้งซอร์ส `.mq5` และไฟล์คอมไพล์แล้ว `.ex5` ใช้งานได้ทันที

## วิธีติดตั้ง
1. ก๊อปไฟล์ `.ex5` (หรือ `.mq5`) ไปไว้ที่ `MQL5\Experts` ของ MT5 (File → Open Data Folder)
2. คลิกขวา Navigator → Refresh แล้วลาก EA ใส่กราฟ

## ประเภท EA

| โฟลเดอร์ | ประเภท | EA | หลักการ |
|---|---|---|---|
| `01_Grid_Averaging` | ถัวไม้ (Grid) | FLIP, FLIP V0.1 / V0.2 / V0.3 / V1, S2C, S2C V2, SB, TRIPLE, WAVE, HYBRID | ไม้แรกตามสัญญาณ ผิดทางถัวเป็นระยะ ปิดทั้งชุดเมื่อกำไรรวมถึงเป้า |
| `02_Grid_Basket` | ถัวไม้ตะกร้า (Grid Basket) | TURBO, TURBO GOD, TURBO GOD V1, SHALL, SHALL GOD, SHALL MEH, SHIELD, SHIELD GRID, SHIELD SPEED, V1 BUY, V2 ACTIVE, V3 SMART | กริดแยกตะกร้า Buy / Sell ปิดเป็นตะกร้า (มี Telegram ใส่ Token เอง) |
| `03_Hedge_Lock` | ล็อกไม้ (Hedge) | LOCK, LOCK V1 / V2 / V3 | ราคาสวน ถัวฝั่งเดิม + เปิดไม้ล็อกฝั่งตรงข้าม มีไม้เก็บกำไรระหว่างทาง |
| `04_Ladder_BuySell` | บันได Buy + Sell | LADDER, LADDER V0.1 / V1 / V2, V2 BUY | เปิดคู่ Buy + Sell ทุกขั้นราคา ไม่สนเทรนด์ เก็บกำไรไม้ตามทาง |
| `05_Pending_Grid` | กริดออเดอร์รอ | WOLF GRID, WOLF GRID V1 | วาง Buy Limit / Sell Limit รอบราคา TP รวม |
| `06_Scalp` | สกัลป์ | M1 SCALP, M1 SCALP V2 / V3 / V4 | ตามเทรนด์ M1 (EMA + ADX) ไม้เล็กหลายไม้ |
| `07_Single_SL_TP` | ไม้เดียว ตั้ง SL/TP | SL TP, SL TP 0.1 | ถือทีละ 1 ไม้ มี SL / TP / Trailing ไม่ถัว |
| `08_Manager` | ดูแลไม้มือ | MANUAL | ไม่เปิดไม้เอง ตั้ง SL / TP / ล็อกกำไรให้ไม้ที่เปิดมือ |

## คำเตือน
EA ประเภทถัวไม้ (01, 02, 03, 04) เสี่ยงโดน Stop Out ตอนราคาวิ่งทางเดียวยาว ควรทดสอบใน Strategy Tester / บัญชีทดลองก่อนใช้เงินจริง
