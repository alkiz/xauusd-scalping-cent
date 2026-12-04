//+------------------------------------------------------------------+
//|                                   XAU_Trend_Scalper_M1.mq5      |
//|  TEKNIK BARU untuk modal $100 — TREND-FOLLOWING (bukan mean-reversion)|
//|                                                                    |
//|  Berbeda dari v1 (XAU_Cent_Scalper_M5.mq5):                         |
//|  v1 = mean-reversion Z-Score, beli saat harga jatuh terlalu jauh.   |
//|  v2 = trend-following, SAMA dengan strategi manual di repo ini:     |
//|       M15 tentukan arah, M5 pullback ke EMA 20, RSI konfirmasi.     |
//|                                                                    |
//|  Modal: $100 AKUN STANDARD (dikonfirmasi ALKiZ 2 Des 15:04 WIB)     |
//|  Lot tetap 0,01 Standard: $1 per $1 gerakan emas.                    |
//|    SL $3  -> rugi $3,00  = 3% dari $100 (lot terkecil yang ada)      |
//|    TP $2  -> untung $2,00 = 2% dari $100 (RR 1:0,4) — TF1, permintaan ALKiZ 3 Des 09:28 WIB                 |
//|  Batas rugi harian 6% = $6 (2x loss), max 15 trade/hari.              |
//|  (Versi Cent $100 pakai lot 0,33 — lihat git history sebelum commit  |
//|   penyesuaian Standard ini.)                                         |
//|                                                                    |
//|  v2.4: TP $5, SL $3, max hold 24 jam, breakeven mati.             |
//|  JANGAN PASANG DI AKUN REAL. Compile dulu (harus 0 errors),         |
//|  backtest dulu, demo dulu 1-2 minggu.                               |
//+------------------------------------------------------------------+
#property strict
#property copyright "Adaptation (c) 2026 alkiz (MIT). Based on manual M5-M15 strategy in this repo."
#property version   "1.10"
#property description "Trend scalper M1-M5, modal $100 - M5 EMA trend, M1 pullback EMA20 + RSI14. DEMO DULU."

//--- Inputs: Modal & risiko ($100)
input string InpTradeSymbol      = "";      // Simbol: KOSONG = pakai simbol chart/tester otomatis
                                             // (isi manual kalau nama emas di Valetax kamu bukan XAUUSD,
                                             //  misal XAUUSD.vxc / GOLD / XAUUSDm)
input double InpFixedLot        = 0.01;    // Lot TETAP Standard $100 = 0,01. (Cent $100 = 0,33.)
input double InpRiskPct         = 3.0;     // Risiko per trade 3% (0,01 lot Standard x SL $3)
input double InpSLPoints        = 200;     // PERBAIKAN 4 Des: SL $2,00 TF1 — SL $5/TP $2 (RR 1:0,4) butuh win rate >71%, tidak sehat
input double InpTPPoints        = 400;    // PERBAIKAN 4 Des: TP $4,00 TF1 (RR 1:2, break-even win rate 33%)
input int    InpMinSLPoints     = 30;     // v2.5a: SL minimum 30 poin (dari oriokie)
input double InpMinRR           = 2.0;    // PERBAIKAN 4 Des: R:R minimum 2,0 (TP $4 = 2x SL $2)
input double InpMaxDailyLossPct = 6.0;
input double InpMaxTotalLossPct = 12.0;  // PERBAIKAN 4 Des: batas rugi TOTAL 12% dari saldo awal ($100 -> berhenti di $88) — tanpa ini, rugi 6%/hari bisa berulang sampai -$97,83 seperti backtest TF30     // Batas rugi harian 6% = $6,00 di modal $100 (2x loss)
input int    InpMaxTradesPerDay = 5;       // PERBAIKAN 4 Des: max 5 trade/hari
input int    InpCooldownMins    = 30;      // Jeda setelah trade rugi 30 menit — permintaan ALKiZ 2 Des 18:56 WIB

//--- Inputs: Tren & entry (strategi manual)
input int    InpEMA_Fast        = 20;      // EMA cepat
input int    InpEMA_Slow        = 50;      // EMA lambat
input int    InpRSIPeriod       = 14;      // RSI 14 (M1)
input double InpRSIBuyLevel     = 45.0;    // Buy: RSI >= 45 (dan <= 70) dan naik
input double InpRSISellLevel    = 55.0;    // Sell: RSI <= 55 (dan >= 30) dan turun
input int    InpATRPeriod       = 14;      // ATR 14 (M1)
input double InpATRMin          = 0.0;     // ATR dimatikan sengaja (0 = tidak ada batas bawah)
input double InpATRMax          = 100.0;   // ATR dimatikan sengaja (100 = tidak ada batas atas)
input double InpPullbackMax     = 100.0;   // Pullback dimatikan sengaja (100 = tidak ada batas)
input int    InpMaxHoldBars     = 1440;    // TF1: max tahan 1440 bar M1 = 24 JAM
input double InpBreakevenPts    = 0;       // v2.3: breakeven DIMATIKAN (0) — supaya posisi tidak ketutup di entry padahal menuju TP $5

//--- Inputs: Sesi, spread, filter
input int    InpStartHour       = 8;       // PERBAIKAN 4 Des: sesi 08:00-20:00 jam server (London+New York) — hindari Asia 00-08 yang sideways/chop
input int    InpEndHour         = 20;      // PERBAIKAN 4 Des: selesai 20:00 jam server
input int    InpFridayCloseHour = 18;      // Jumat: tutup posisi & berhenti di jam ini
input double InpMaxSpreadPts    = 100.0;   // Spread max $1,00 (100 poin) — naik dari $0,35, ikut saran Momo 2 Des 19:48 WIB (spread demo Valetax ~$0,50-$1,00)
input int    InpSlippage        = 30;      // Slippage maks (poin)
input int    InpMagic           = 777501;  // Magic TF1 (beda dari v2 777510 & TF30 777530) — JANGAN jalan bareng EA lain dengan magic sama
input bool   InpUseNewsFilter   = false;   // Filter berita dimatikan sengaja
input int    InpNewsMinsBefore  = 60;
input int    InpNewsMinsAfter   = 120;
input bool   InpCloseBeforeNews = true;

//--- Global handles & state
int      handleEMA20_M5, handleEMA50_M5, handleEMA20_M1, handleEMA50_M1;
int      handleRSI_M1, handleATR_M1;
string   TradeSymbol;
ulong    glTicket            = 0;
double   glEntryPrice        = 0;
datetime glOpenTime          = 0;
datetime glLossCooldownUntil = 0;
datetime lastBarTime         = 0;

#define MAX_NEWS 40
datetime newsRed[MAX_NEWS];
int      newsRedCount = 0;
datetime lastNewsLoad = 0;

double   dailyStartBalance = 0;
int      dailyStartDay = -1;
bool     dailyLossHit = false;
int      dailyTradeCount = 0;
double   totalStartBalance = 0;
bool     totalLossHit = false;

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
{
   // Pakai simbol chart/tester kalau input kosong — ini perbaikan utama:
   // nama emas di Valetax bisa XAUUSD, XAUUSD.vxc, GOLD, dsb.
   // Versi lama hardcode "XAUUSD", jadi tester gagal kalau namanya beda.
   TradeSymbol = (InpTradeSymbol == "") ? _Symbol : InpTradeSymbol;
   if(!SymbolInfoInteger(TradeSymbol, SYMBOL_EXIST))
   {
      Print("Simbol ", TradeSymbol, " tidak ditemukan. Cek nama emas di Market Watch (Ctrl+M).");
      return(INIT_FAILED);
   }
   if(!SymbolSelect(TradeSymbol, true))
   {
      Print("Gagal menambahkan XAUUSD ke Market Watch");
      return(INIT_FAILED);
   }

   Print("XAU_Trend_Scalper_M5 v2 (BELUM DITES) - lot tetap=", DoubleToString(InpFixedLot, 2),
         " SL=", DoubleToString(InpSLPoints, 0), " poin TP=", DoubleToString(InpTPPoints, 0), " poin");

   handleEMA20_M5 = iMA(TradeSymbol, PERIOD_M5, InpEMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
   handleEMA50_M5 = iMA(TradeSymbol, PERIOD_M5, InpEMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
   handleEMA20_M1  = iMA(TradeSymbol, PERIOD_M1,  InpEMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
   handleEMA50_M1  = iMA(TradeSymbol, PERIOD_M1,  InpEMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
   handleRSI_M1    = iRSI(TradeSymbol, PERIOD_M1, InpRSIPeriod, PRICE_CLOSE);
   handleATR_M1    = iATR(TradeSymbol, PERIOD_M1, InpATRPeriod);

   if(handleEMA20_M5 == INVALID_HANDLE || handleEMA50_M5 == INVALID_HANDLE ||
      handleEMA20_M1 == INVALID_HANDLE || handleEMA50_M1 == INVALID_HANDLE ||
      handleRSI_M1 == INVALID_HANDLE || handleATR_M1 == INVALID_HANDLE)
   {
      Print("Gagal membuat indicator handle");
      return(INIT_FAILED);
   }
   if(InpUseNewsFilter) LoadNewsEvents();

   dailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   dailyStartDay = dt.day_of_year;
   dailyLossHit = false;
   dailyTradeCount = 0;
   lastBarTime = iTime(TradeSymbol, PERIOD_M1, 0);

   glTicket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != TradeSymbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic) continue;
      glTicket = ticket;
      glEntryPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      glOpenTime = (datetime)PositionGetInteger(POSITION_TIME);
      Print("Posisi terbuka dipulihkan setelah restart: ticket=", ticket);
      break;
   }
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| OnDeinit                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(handleEMA20_M5 != INVALID_HANDLE) IndicatorRelease(handleEMA20_M5);
   if(handleEMA50_M5 != INVALID_HANDLE) IndicatorRelease(handleEMA50_M5);
   if(handleEMA20_M1  != INVALID_HANDLE) IndicatorRelease(handleEMA20_M1);
   if(handleEMA50_M1  != INVALID_HANDLE) IndicatorRelease(handleEMA50_M1);
   if(handleRSI_M1    != INVALID_HANDLE) IndicatorRelease(handleRSI_M1);
   if(handleATR_M1    != INVALID_HANDLE) IndicatorRelease(handleATR_M1);
}

//+------------------------------------------------------------------+
//| Batas harian: rugi 6% ($6) dan max 15 trade/hari                  |
//+------------------------------------------------------------------+
void CheckDailyReset()
{
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(dt.day_of_year != dailyStartDay)
   {
      dailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      dailyStartDay = dt.day_of_year;
      dailyLossHit = false;
      dailyTradeCount = 0;
      if(totalStartBalance <= 0) totalStartBalance = dailyStartBalance;
      Print("Reset tracker harian. Saldo awal: ", DoubleToString(dailyStartBalance, 2));
   }
}

bool IsDailyLossLimitHit()
{
   if(dailyLossHit) return true;
   if(dailyStartBalance <= 0) return false;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double lossPercent = ((dailyStartBalance - equity) / dailyStartBalance) * 100.0;
   if(lossPercent >= InpMaxDailyLossPct)
   {
      dailyLossHit = true;
      Print("BATAS RUGI HARIAN KENA: ", DoubleToString(lossPercent, 2), "%. Berhenti trading hari ini.");
      return true;
   }
   return false;
}


//+------------------------------------------------------------------+
//| PERBAIKAN 4 Des: batas rugi TOTAL (kill switch)                  |
//+------------------------------------------------------------------+
bool IsTotalLossLimitHit()
{
   if(totalLossHit) return true;
   if(totalStartBalance <= 0) return false;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double lossPercent = ((totalStartBalance - equity) / totalStartBalance) * 100.0;
   if(lossPercent >= InpMaxTotalLossPct)
   {
      totalLossHit = true;
      Print("BATAS RUGI TOTAL KENA: ", DoubleToString(lossPercent, 2), "%. Berhenti trading sampai EA dilepas-pasang ulang.");
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Filter berita USD berdampak tinggi                               |
//+------------------------------------------------------------------+
void LoadNewsEvents()
{
   newsRedCount = 0;
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   datetime dayStart = (datetime)(TimeCurrent() - (dt.hour * 3600 + dt.min * 60 + dt.sec));
   datetime dayEnd   = (datetime)(dayStart + 86400 + InpNewsMinsBefore * 60);
   MqlCalendarValue values[];
   if(!CalendarValueHistory(values, dayStart, dayEnd)) return;
   int total = ArraySize(values);
   for(int i = 0; i < total; i++)
   {
      MqlCalendarEvent event;
      if(!CalendarEventById(values[i].event_id, event)) continue;
      if(event.importance != CALENDAR_IMPORTANCE_HIGH) continue;
      MqlCalendarCountry country;
      if(!CalendarCountryById(event.country_id, country)) continue;
      if(country.currency != "USD") continue;
      if(newsRedCount < MAX_NEWS)
         newsRed[newsRedCount++] = values[i].time;
   }
   lastNewsLoad = TimeCurrent();
   Print("Berita dimuat: ", newsRedCount, " event USD berdampak tinggi hari ini");
}

bool IsNearNews()
{
   if(!InpUseNewsFilter) return false;
   MqlDateTime dtNow, dtLast;
   TimeToStruct(TimeCurrent(), dtNow);
   TimeToStruct(lastNewsLoad, dtLast);
   if(dtNow.day_of_year != dtLast.day_of_year) LoadNewsEvents();
   datetime now = TimeCurrent();
   for(int i = 0; i < newsRedCount; i++)
   {
      long diff = (long)(newsRed[i] - now);
      if(diff > -(InpNewsMinsAfter * 60) && diff < (InpNewsMinsBefore * 60))
         return true;
   }
   return false;
}

bool IsRedNewsImminent()
{
   if(!InpUseNewsFilter || !InpCloseBeforeNews) return false;
   datetime now = TimeCurrent();
   for(int i = 0; i < newsRedCount; i++)
   {
      long diff = (long)(newsRed[i] - now);
      if(diff > 0 && diff < (InpNewsMinsBefore * 60))
         return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Utilitas                                                         |
//+------------------------------------------------------------------+
int CountOwnPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == TradeSymbol &&
         PositionGetInteger(POSITION_MAGIC) == (long)InpMagic)
         count++;
   }
   return count;
}

double NormalizeLot(double lot)
{
   double minLot  = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_STEP);
   lot = MathMax(minLot, lot);
   lot = MathMin(maxLot, lot);
   lot = MathFloor(lot / stepLot) * stepLot;
   int digits = (int)MathRound(-MathLog10(stepLot + 1e-10));
   if(digits < 0) digits = 0;
   return NormalizeDouble(lot, digits);
}

void SetFillMode(MqlTradeRequest &req)
{
   uint fill = (uint)SymbolInfoInteger(TradeSymbol, SYMBOL_FILLING_MODE);
   if((fill & SYMBOL_FILLING_FOK) != 0)      req.type_filling = ORDER_FILLING_FOK;
   else if((fill & SYMBOL_FILLING_IOC) != 0) req.type_filling = ORDER_FILLING_IOC;
   else                                       req.type_filling = ORDER_FILLING_RETURN;
}

void CloseAllOwnPositions(string reason)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != TradeSymbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic) continue;
      MqlTradeRequest req = {}; MqlTradeResult res = {};
      req.action   = TRADE_ACTION_DEAL;
      req.position = ticket;
      req.symbol   = TradeSymbol;
      req.volume   = PositionGetDouble(POSITION_VOLUME);
      long posType = PositionGetInteger(POSITION_TYPE);
      req.type     = (posType == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      double price = (req.type == ORDER_TYPE_SELL) ? SymbolInfoDouble(TradeSymbol, SYMBOL_BID)
                                                   : SymbolInfoDouble(TradeSymbol, SYMBOL_ASK);
      req.price     = NormalizeDouble(price, _Digits);
      req.deviation = InpSlippage;
      req.comment   = "V2 " + reason;
      SetFillMode(req);
      if(!OrderSend(req, res) || res.retcode != TRADE_RETCODE_DONE)
         Print("Gagal tutup posisi (", reason, "): ticket=", ticket, " retcode=", res.retcode);
      else
         Print("Posisi ditutup (", reason, "): ticket=", ticket);
   }
}

bool IsWeekendRisk()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   if((dt.day_of_week == 5 && dt.hour >= InpFridayCloseHour) || dt.day_of_week == 6 || dt.day_of_week == 0)
      return true;
   return false;
}

void DetectPositionClosed()
{
   if(glTicket == 0 || PositionSelectByTicket(glTicket)) return;
   double netPnL = 0;
   bool   found  = false;
   datetime from = (datetime)((glOpenTime > 0) ? glOpenTime - 60 : TimeCurrent() - 86400);
   if(HistorySelect(from, (datetime)(TimeCurrent() + 1)))
   {
      int total = HistoryDealsTotal();
      for(int i = total - 1; i >= 0; i--)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0) continue;
         if(HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
         if((ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID) != glTicket) continue;
         netPnL = HistoryDealGetDouble(deal, DEAL_PROFIT)
                + HistoryDealGetDouble(deal, DEAL_SWAP)
                + HistoryDealGetDouble(deal, DEAL_COMMISSION);
         found = true;
         break;
      }
   }
   if(found && netPnL < 0 && InpCooldownMins > 0)
   {
      glLossCooldownUntil = (datetime)(TimeCurrent() + (long)InpCooldownMins * 60);
      Print("Trade rugi (", DoubleToString(netPnL, 2), ") - jeda entry sampai ",
            TimeToString(glLossCooldownUntil, TIME_DATE|TIME_MINUTES));
   }
   if(found)
      Print("Trade ditutup: ticket=", glTicket, " NetPnL=", DoubleToString(netPnL, 2));
   glTicket     = 0;
   glEntryPrice = 0;
   glOpenTime   = 0;
}

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
   CheckDailyReset();
   DetectPositionClosed();

   if(IsDailyLossLimitHit())
   {
      if(glTicket != 0) CloseAllOwnPositions("batas rugi harian");
      return;
   }
   if(IsTotalLossLimitHit())
   {
      if(glTicket != 0) CloseAllOwnPositions("batas rugi total");
      return;
   }
   if(dailyTradeCount >= InpMaxTradesPerDay && glTicket == 0) return;
   if(IsWeekendRisk())
   {
      if(glTicket != 0) CloseAllOwnPositions("tutup Jumat");
      return;
   }
   if(IsRedNewsImminent() && glTicket != 0)
      CloseAllOwnPositions("berita USD dekat");

   datetime curBar = iTime(TradeSymbol, PERIOD_M1, 0);
   if(curBar == lastBarTime) return;
   lastBarTime = curBar;

   if(glTicket != 0 && PositionSelectByTicket(glTicket))
      ManageOnBar(curBar);
   else
      TryEnterOnBar();
}

//+------------------------------------------------------------------+
//| ManageOnBar: breakeven + time exit 60 menit                     |
//+------------------------------------------------------------------+
void ManageOnBar(datetime curBar)
{
   long   posType = PositionGetInteger(POSITION_TYPE);
   double point   = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   double bid     = SymbolInfoDouble(TradeSymbol, SYMBOL_BID);
   double ask     = SymbolInfoDouble(TradeSymbol, SYMBOL_ASK);
   int    barsHeld = (glOpenTime > 0) ? (int)((curBar - glOpenTime) / PeriodSeconds(PERIOD_M1)) : 0;

   if(barsHeld >= InpMaxHoldBars)
   {
      CloseAllOwnPositions("Time Exit (" + IntegerToString(barsHeld) + " bar)");
      return;
   }

   if(InpBreakevenPts <= 0) return;
   double currentSL = PositionGetDouble(POSITION_SL);
   int    stopLevel = (int)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_STOPS_LEVEL);
   double spreadPts = (ask - bid) / point;
   double newSL = currentSL;

   if(posType == POSITION_TYPE_BUY && bid - glEntryPrice >= InpBreakevenPts * point)
   {
      double bePrice = glEntryPrice + (spreadPts + 2) * point;
      if(bid - bePrice < stopLevel * point) bePrice = 0;
      if(bePrice > 0 && bePrice > newSL + 10 * point) newSL = bePrice;
   }
   if(posType == POSITION_TYPE_SELL && glEntryPrice - ask >= InpBreakevenPts * point)
   {
      double bePrice = glEntryPrice - (spreadPts + 2) * point;
      if(bePrice - ask < stopLevel * point) bePrice = 0;
      if(bePrice > 0 && (newSL == 0 || bePrice < newSL - 10 * point)) newSL = bePrice;
   }

   if(newSL != currentSL)
   {
      MqlTradeRequest r = {}; MqlTradeResult rs = {};
      r.action   = TRADE_ACTION_SLTP;
      r.position = glTicket;
      r.symbol   = TradeSymbol;
      r.sl       = NormalizeDouble(newSL, _Digits);
      r.tp       = PositionGetDouble(POSITION_TP);
      if(!OrderSend(r, rs) || rs.retcode != TRADE_RETCODE_DONE)
         Print("Gagal ubah SL ke breakeven: retcode=", rs.retcode);
   }
}

//+------------------------------------------------------------------+
//| TryEnterOnBar: TREND-FOLLOWING                                   |
//| 1) M15: EMA20>EMA50 & harga di atas keduanya = Buy only           |
//|    sebaliknya = Sell only. Kalau tidak jelas, NO TRADE.           |
//| 2) M5: harga pullback dekat EMA20 (<= $1,50), lalu candle          |
//|    tutup kembali searah tren.                                     |
//| 3) RSI14: Buy RSI naik menembus 45 | Sell RSI turun menembus 55    |
//| 4) ATR14 M5 di antara $0,80-$2,50, spread <= 35 poin.             |
//+------------------------------------------------------------------+
void TryEnterOnBar()
{
   if(CountOwnPositions() > 0) return;
   if(TimeCurrent() < glLossCooldownUntil) return;
   if(IsNearNews()) return;

   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(dt.hour < InpStartHour || dt.hour >= InpEndHour) return;

   // --- Tren M15 (bar tertutup) ---
   double ema20_M5[1], ema50_M5[1];
   if(CopyBuffer(handleEMA20_M5, 0, 1, 1, ema20_M5) < 1 ||
      CopyBuffer(handleEMA50_M5, 0, 1, 1, ema50_M5) < 1) return;
   double closeM5 = iClose(TradeSymbol, PERIOD_M5, 1);

   int trend = 0; // +1 Buy only, -1 Sell only
   if(ema20_M5[0] > ema50_M5[0] && closeM5 > ema20_M5[0] && closeM5 > ema50_M5[0]) trend = 1;
   else if(ema20_M5[0] < ema50_M5[0] && closeM5 < ema20_M5[0] && closeM5 < ema50_M5[0]) trend = -1;
   if(trend == 0) return;

   // --- M5: EMA, RSI, ATR (bar tertutup) ---
   double ema20_1[1], ema50_5[1], rsi1[1], rsi2[1], atr1[1];
   if(CopyBuffer(handleEMA20_M1, 0, 1, 1, ema20_1) < 1 ||
      CopyBuffer(handleEMA50_M1, 0, 1, 1, ema50_5) < 1 ||
      CopyBuffer(handleRSI_M1, 0, 1, 1, rsi1) < 1 ||
      CopyBuffer(handleRSI_M1, 0, 2, 1, rsi2) < 1 ||
      CopyBuffer(handleATR_M1, 0, 1, 1, atr1) < 1) return;

   double close1 = iClose(TradeSymbol, PERIOD_M1, 1);
   double close2 = iClose(TradeSymbol, PERIOD_M1, 2);

   // ATR filter: pasar mati / terlalu liar -> skip
   if(atr1[0] < InpATRMin || atr1[0] > InpATRMax) return;

   // Pullback ke EMA20 M5: jarak harga-EMA <= $1,50
   double distToEMA = MathAbs(close1 - ema20_1[0]);
   if(distToEMA > InpPullbackMax) return;

   // Konfirmasi arah: candle tutup kembali searah tren + RSI di zona searah & naik/turun
   // (dulu wajib RSI menembus persis 45/55 di bar itu — terlalu ketat, 0 trade di backtest 2 Des)
   int dir = 0;
   if(trend == 1 && close1 > close2 && close1 > ema20_1[0] &&
      rsi1[0] >= InpRSIBuyLevel && rsi1[0] <= 70.0 && rsi1[0] > rsi2[0]) dir = 1;
   if(trend == -1 && close1 < close2 && close1 < ema20_1[0] &&
      rsi1[0] <= InpRSISellLevel && rsi1[0] >= 30.0 && rsi1[0] < rsi2[0]) dir = -1;
   if(dir == 0) return;

   // Spread check
   double bid   = SymbolInfoDouble(TradeSymbol, SYMBOL_BID);
   double ask   = SymbolInfoDouble(TradeSymbol, SYMBOL_ASK);
   double point = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   double spreadPts = (ask - bid) / point;
   if(spreadPts > InpMaxSpreadPts) return;

   ExecuteTrade((dir == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,
                (dir == 1) ? ask : bid);
}

//+------------------------------------------------------------------+
//| ExecuteTrade: SL $3 / TP $5, lot tetap                           |
//+------------------------------------------------------------------+
void ExecuteTrade(ENUM_ORDER_TYPE type, double price)
{
   double point     = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   int    stopLevel = (int)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_STOPS_LEVEL);

   // v2.5a (dari oriokie): SL minimum sadar spread — SL tidak pernah lebih ketat
   // dari (SL minimum + 2x spread saat entry). Dengan SL $3 (300 poin) saat ini,
   // lantai ini (30 + 2x spread, biasanya ~130 poin) TIDAK mengubah trade sekarang;
   // ia hanya mencegah SL mengecil tanpa sadar di perubahan berikutnya.
   double bid       = SymbolInfoDouble(TradeSymbol, SYMBOL_BID);
   double ask       = SymbolInfoDouble(TradeSymbol, SYMBOL_ASK);
   double spreadPts = (ask - bid) / point;
   double slDist = InpSLPoints * point;
   double slMinDist = (InpMinSLPoints + 2.0 * spreadPts) * point;
   if(slDist < slMinDist) slDist = slMinDist;
   if(slDist < (stopLevel + 5) * point) slDist = (stopLevel + 5) * point;
   // v2.5a: penegakan R:R minimum — TP dipaksa >= 1,5x SL efektif.
   // Dengan SL $3, TP minimal $4,50; TP kita $5 sudah lolos, jadi tidak berubah sekarang.
   double tpDist = InpTPPoints * point;
   double tpMinDist = InpMinRR * slDist;
   if(tpDist < tpMinDist) tpDist = tpMinDist;
   double sl = (type == ORDER_TYPE_BUY) ? price - slDist : price + slDist;
   double tp = (type == ORDER_TYPE_BUY) ? price + tpDist : price - tpDist;

   double lot = NormalizeLot(InpFixedLot);
   double minLot = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_MIN);
   if(lot < minLot)
   {
      Print("Lot tetap di bawah lot minimum broker - periksa InpFixedLot.");
      return;
   }

   double marginRequired;
   if(!OrderCalcMargin(type, TradeSymbol, lot, price, marginRequired))
   {
      Print("Gagal hitung margin, trade dibatalkan");
      return;
   }
   if(marginRequired > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      Print("Margin tidak cukup: butuh=", DoubleToString(marginRequired, 2),
            " bebas=", DoubleToString(AccountInfoDouble(ACCOUNT_MARGIN_FREE), 2));
      return;
   }

   string dir = (type == ORDER_TYPE_BUY) ? "B" : "S";
   string comment = "V2 " + dir;
   if(StringLen(comment) > 31) comment = StringSubstr(comment, 0, 31);

   MqlTradeRequest req = {}; MqlTradeResult res = {};
   req.action    = TRADE_ACTION_DEAL;
   req.symbol    = TradeSymbol;
   req.volume    = lot;
   req.type      = type;
   req.price     = NormalizeDouble(price, _Digits);
   req.magic     = InpMagic;
   req.sl        = NormalizeDouble(sl, _Digits);
   req.tp        = NormalizeDouble(tp, _Digits);
   req.deviation = InpSlippage;
   req.comment   = comment;
   SetFillMode(req);

   if(!OrderSend(req, res) || res.retcode != TRADE_RETCODE_DONE)
   {
      Print("Entry gagal: retcode=", res.retcode, " comment=", res.comment);
      return;
   }

   glTicket = 0;
   if(res.deal > 0 && HistoryDealSelect(res.deal))
      glTicket = (ulong)HistoryDealGetInteger(res.deal, DEAL_POSITION_ID);
   if(glTicket == 0 || !PositionSelectByTicket(glTicket)) glTicket = res.order;
   if(!PositionSelectByTicket(glTicket)) glTicket = res.deal;

   glEntryPrice = (res.price > 0) ? res.price : price;
   glOpenTime   = TimeCurrent();
   dailyTradeCount++;

   Print("Trade V2 dibuka: ticket=", glTicket, " ", EnumToString(type), " ", DoubleToString(lot, 2),
         " lot @ ", DoubleToString(glEntryPrice, _Digits),
         " SL=", DoubleToString(req.sl, _Digits),
         " TP=", DoubleToString(req.tp, _Digits));
}
//+------------------------------------------------------------------+
//| Akhir file v2. Ingat: BELUM dikompilasi / di-backtest / demo.     |
//| Jangan jalankan v1 dan v2 di akun/chart yang sama (magic sama).    |
//+------------------------------------------------------------------+
