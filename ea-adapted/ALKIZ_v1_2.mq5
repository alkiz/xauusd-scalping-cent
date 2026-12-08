//+------------------------------------------------------------------+
//|                                   ALKIZ v1.2 (ALKIZ_v1_2.mq5)      |
//|  TEKNIK BARU untuk modal $100 — TREND-FOLLOWING (bukan mean-reversion)|
//|                                                                    |
//|  Berbeda dari v1 (XAU_Cent_Scalper_M5.mq5):                         |
//|  v1 = mean-reversion Z-Score, beli saat harga jatuh terlalu jauh.   |
//|  ALKIZ = trend-following, SAMA dengan strategi manual di repo ini:  |
//|       M15 tentukan arah, M5 pullback ke EMA 20, RSI konfirmasi.     |
//|                                                                    |
//|  Modal: $100 AKUN STANDARD (dikonfirmasi ALKiZ 2 Des 15:04 WIB)     |
//|  Lot tetap 0,01 Standard: $1 per $1 gerakan emas.                    |
//|    SL $10 -> rugi $10,00 = 10% dari $100 (lot 0,01 Standard)         |
//|    TP $5  -> untung $5,00 = 5% dari $100 (risiko:imbalan 2:1)        |
//|  v1.2: max 15 trade/hari, cooldown 30 menit setelah trade rugi.       |
//|  (Versi Cent $100 pakai lot 0,33 — lihat git history sebelum commit  |
//|   penyesuaian Standard ini.)                                         |
//|                                                                    |
//|  ALKIZ v1.2: TP $5, SL $10, max 15/hari, cooldown 30 mnt, kill 50%.   |
//|  JANGAN PASANG DI AKUN REAL. Compile dulu (harus 0 errors),         |
//|  backtest dulu, demo dulu 1-2 minggu.                               |
//+------------------------------------------------------------------+
#property strict
#property copyright "Adaptation (c) 2026 alkiz (MIT). Based on manual M5-M15 strategy in this repo."
#property version   "1.2"
#property description "Trend scalper M5-M15, modal $100 - M15 EMA trend, M5 pullback EMA20 + RSI14. DEMO DULU."

//--- Inputs: Modal & risiko ($100)
input string InpTradeSymbol      = "";      // Simbol: KOSONG = pakai simbol chart/tester otomatis
                                             // (isi manual kalau nama emas di Valetax kamu bukan XAUUSD,
                                             //  misal XAUUSD.vxc / GOLD / XAUUSDm)
input double InpFixedLot        = 0.01;    // Lot TETAP Standard $100 = 0,01. (Cent $100 = 0,33.)
input double InpRiskPct         = 10.0;    // Info risiko per trade 10% (0,01 lot Standard x SL $10); lot tetap, tidak dipakai hitung lot
input double InpSLPoints        = 1000;    // SL $10,00 (point 0,01 -> 1000 poin). UBAH kalau digit beda!
input double InpTPPoints        = 500;    // TP $5,00 (500 poin) — v1.2, permintaan ALKiZ 8 Des (SL $10, risiko:imbalan 2:1)
input double InpMaxDailyLossPct = 0.0;      // Tetap 0 = TANPA BATAS rugi harian — kill switch total 50% tetap jadi pengaman terakhir
input double InpMaxTotalLossPct = 50.0;  // Batas rugi TOTAL 50% dari saldo saat EA dipasang ($100 -> berhenti di $50); batas rugi harian tetap dimatikan
input int    InpMaxTradesPerDay = 15;      // v1.2: maksimal 15 trade/hari (permintaan ALKiZ 8 Des)
input int    InpCooldownMins    = 30;      // v1.2: jeda 30 menit setelah trade rugi (permintaan ALKiZ 8 Des)

//--- Inputs: Tren & entry (strategi manual)
input int    InpEMA_Fast        = 20;      // EMA cepat
input int    InpEMA_Slow        = 50;      // EMA lambat
input int    InpRSIPeriod       = 14;      // RSI 14 (M5)
input double InpRSIBuyLevel     = 45.0;    // Buy: RSI >= 45 (dan <= 70) dan naik
input double InpRSISellLevel    = 55.0;    // Sell: RSI <= 55 (dan >= 30) dan turun
input int    InpATRPeriod       = 14;      // ATR 14 (M5)
input double InpATRMin          = 0.8;     // ATR tetap aktif — pasar mati di bawah $0,80 di-skip
input double InpATRMax          = 2.5;     // ATR tetap aktif — pasar terlalu liar di atas $2,50 di-skip
input double InpPullbackMax     = 1.5;     // Pullback tetap aktif — harga harus dalam $1,50 dari EMA20 M5
input int    InpMaxHoldBars     = 288;     // Max tahan 288 bar M5 = 24 JAM, supaya tidak ditutup paksa sebelum TP/SL
input double InpBreakevenPts    = 0;       // Breakeven DIMATIKAN (0) — posisi hanya ditutup SL/TP/time exit/pengaman

//--- Inputs: Sesi, spread, filter
input int    InpStartHour       = 0;       // Sesi mulai 00:00 jam server (24 jam)
input int    InpEndHour         = 24;      // Sesi selesai 24:00 jam server
input int    InpFridayCloseHour = 18;      // Jumat: tutup posisi & berhenti di jam ini
input double InpMaxSpreadPts    = 100.0;   // Spread max $1,00 (100 poin)
input int    InpSlippage        = 30;      // Slippage maks (poin)
input int    InpMagic           = 777510;  // Magic number (sama seperti v1 — JANGAN jalan bareng v1)
input bool   InpUseNewsFilter   = false;   // Filter berita dimatikan sengaja
input int    InpNewsMinsBefore  = 60;
input int    InpNewsMinsAfter   = 120;
input bool   InpCloseBeforeNews = true;

//--- Global handles & state
int      handleEMA20_M15, handleEMA50_M15, handleEMA20_M5, handleEMA50_M5;
int      handleRSI_M5, handleATR_M5;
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
//| Hitung trade EA yang sudah dibuka hari server ini.               |
//| Dipakai saat EA restart/reattach agar batas 15/hari tidak reset. |
//+------------------------------------------------------------------+
int CountTradesOpenedToday()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   datetime dayStart = (datetime)(TimeCurrent() - (dt.hour * 3600 + dt.min * 60 + dt.sec));
   if(!HistorySelect(dayStart, (datetime)(TimeCurrent() + 1))) return 0;

   int count = 0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != TradeSymbol) continue;
      if(HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)InpMagic) continue;
      long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| Pulihkan cooldown bila trade rugi terakhir baru saja ditutup     |
//| sebelum EA restart/reattach.                                     |
//+------------------------------------------------------------------+
void RestoreLossCooldown()
{
   glLossCooldownUntil = 0;
   if(InpCooldownMins <= 0) return;

   datetime from = (datetime)(TimeCurrent() - (long)(InpCooldownMins + 1) * 60);
   if(!HistorySelect(from, (datetime)(TimeCurrent() + 1))) return;

   datetime latestClose = 0;
   double latestPnL = 0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != TradeSymbol) continue;
      if(HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)InpMagic) continue;
      if(HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;

      datetime closeTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
      if(closeTime < latestClose) continue;
      latestClose = closeTime;
      latestPnL = HistoryDealGetDouble(deal, DEAL_PROFIT)
                + HistoryDealGetDouble(deal, DEAL_SWAP)
                + HistoryDealGetDouble(deal, DEAL_COMMISSION);
   }

   if(latestClose > 0 && latestPnL < 0)
   {
      datetime until = (datetime)(latestClose + (long)InpCooldownMins * 60);
      if(until > TimeCurrent())
      {
         glLossCooldownUntil = until;
         Print("Cooldown dipulihkan setelah restart: jeda entry sampai ",
               TimeToString(glLossCooldownUntil, TIME_DATE|TIME_MINUTES));
      }
   }
}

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

   Print("ALKIZ v1.2 - lot tetap=", DoubleToString(InpFixedLot, 2),
         " SL=", DoubleToString(InpSLPoints, 0), " poin TP=", DoubleToString(InpTPPoints, 0), " poin");

   handleEMA20_M15 = iMA(TradeSymbol, PERIOD_M15, InpEMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
   handleEMA50_M15 = iMA(TradeSymbol, PERIOD_M15, InpEMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
   handleEMA20_M5  = iMA(TradeSymbol, PERIOD_M5,  InpEMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
   handleEMA50_M5  = iMA(TradeSymbol, PERIOD_M5,  InpEMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
   handleRSI_M5    = iRSI(TradeSymbol, PERIOD_M5, InpRSIPeriod, PRICE_CLOSE);
   handleATR_M5    = iATR(TradeSymbol, PERIOD_M5, InpATRPeriod);

   if(handleEMA20_M15 == INVALID_HANDLE || handleEMA50_M15 == INVALID_HANDLE ||
      handleEMA20_M5 == INVALID_HANDLE || handleEMA50_M5 == INVALID_HANDLE ||
      handleRSI_M5 == INVALID_HANDLE || handleATR_M5 == INVALID_HANDLE)
   {
      Print("Gagal membuat indicator handle");
      return(INIT_FAILED);
   }
   if(InpUseNewsFilter) LoadNewsEvents();

   dailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   totalStartBalance = dailyStartBalance;
   totalLossHit = false;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   dailyStartDay = dt.day_of_year;
   dailyLossHit = false;
   dailyTradeCount = CountTradesOpenedToday();
   RestoreLossCooldown();
   lastBarTime = iTime(TradeSymbol, PERIOD_M5, 0);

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
   if(handleEMA20_M15 != INVALID_HANDLE) IndicatorRelease(handleEMA20_M15);
   if(handleEMA50_M15 != INVALID_HANDLE) IndicatorRelease(handleEMA50_M15);
   if(handleEMA20_M5  != INVALID_HANDLE) IndicatorRelease(handleEMA20_M5);
   if(handleEMA50_M5  != INVALID_HANDLE) IndicatorRelease(handleEMA50_M5);
   if(handleRSI_M5    != INVALID_HANDLE) IndicatorRelease(handleRSI_M5);
   if(handleATR_M5    != INVALID_HANDLE) IndicatorRelease(handleATR_M5);
}

//+------------------------------------------------------------------+
//| Tracker harian: reset hitungan trade saat hari server berganti       |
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
   if(InpMaxDailyLossPct <= 0) return false; // Batas rugi harian dimatikan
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
      req.comment   = "ALKIZ " + reason;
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
   if(InpMaxTradesPerDay > 0 && dailyTradeCount >= InpMaxTradesPerDay && glTicket == 0) return;
   if(IsWeekendRisk())
   {
      if(glTicket != 0) CloseAllOwnPositions("tutup Jumat");
      return;
   }
   if(IsRedNewsImminent() && glTicket != 0)
      CloseAllOwnPositions("berita USD dekat");

   datetime curBar = iTime(TradeSymbol, PERIOD_M5, 0);
   if(curBar == lastBarTime) return;
   lastBarTime = curBar;

   if(glTicket != 0 && PositionSelectByTicket(glTicket))
      ManageOnBar(curBar);
   else
      TryEnterOnBar();
}

//+------------------------------------------------------------------+
//| ManageOnBar: breakeven (mati) + time exit 288 bar M5 / 24 jam      |
//+------------------------------------------------------------------+
void ManageOnBar(datetime curBar)
{
   long   posType = PositionGetInteger(POSITION_TYPE);
   double point   = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   double bid     = SymbolInfoDouble(TradeSymbol, SYMBOL_BID);
   double ask     = SymbolInfoDouble(TradeSymbol, SYMBOL_ASK);
   int    barsHeld = (glOpenTime > 0) ? (int)((curBar - glOpenTime) / PeriodSeconds(PERIOD_M5)) : 0;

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
//| 3) RSI14: Buy di zona 45-70 dan naik | Sell di zona 30-55 dan turun |
//| 4) ATR14 M5 di antara $0,80-$2,50, spread <= 100 poin ($1,00).    |
//+------------------------------------------------------------------+
void TryEnterOnBar()
{
   if(CountOwnPositions() > 0) return;
   if(TimeCurrent() < glLossCooldownUntil) return;
   if(IsNearNews()) return;

   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(dt.hour < InpStartHour || dt.hour >= InpEndHour) return;

   // --- Tren M15 (bar tertutup) ---
   double ema20_15[1], ema50_15[1];
   if(CopyBuffer(handleEMA20_M15, 0, 1, 1, ema20_15) < 1 ||
      CopyBuffer(handleEMA50_M15, 0, 1, 1, ema50_15) < 1) return;
   double close15 = iClose(TradeSymbol, PERIOD_M15, 1);

   int trend = 0; // +1 Buy only, -1 Sell only
   if(ema20_15[0] > ema50_15[0] && close15 > ema20_15[0] && close15 > ema50_15[0]) trend = 1;
   else if(ema20_15[0] < ema50_15[0] && close15 < ema20_15[0] && close15 < ema50_15[0]) trend = -1;
   if(trend == 0) return;

   // --- M5: EMA, RSI, ATR (bar tertutup) ---
   double ema20_5[1], ema50_5[1], rsi1[1], rsi2[1], atr1[1];
   if(CopyBuffer(handleEMA20_M5, 0, 1, 1, ema20_5) < 1 ||
      CopyBuffer(handleEMA50_M5, 0, 1, 1, ema50_5) < 1 ||
      CopyBuffer(handleRSI_M5, 0, 1, 1, rsi1) < 1 ||
      CopyBuffer(handleRSI_M5, 0, 2, 1, rsi2) < 1 ||
      CopyBuffer(handleATR_M5, 0, 1, 1, atr1) < 1) return;

   double close1 = iClose(TradeSymbol, PERIOD_M5, 1);
   double close2 = iClose(TradeSymbol, PERIOD_M5, 2);

   // ATR filter: pasar mati / terlalu liar -> skip
   if(atr1[0] < InpATRMin || atr1[0] > InpATRMax) return;

   // Pullback ke EMA20 M5: jarak harga-EMA <= $1,50
   double distToEMA = MathAbs(close1 - ema20_5[0]);
   if(distToEMA > InpPullbackMax) return;

   // Konfirmasi arah: candle tutup kembali searah tren + RSI di zona searah & naik/turun
   // (dulu wajib RSI menembus persis 45/55 di bar itu — terlalu ketat, 0 trade di backtest 2 Des)
   int dir = 0;
   if(trend == 1 && close1 > close2 && close1 > ema20_5[0] &&
      rsi1[0] >= InpRSIBuyLevel && rsi1[0] <= 70.0 && rsi1[0] > rsi2[0]) dir = 1;
   if(trend == -1 && close1 < close2 && close1 < ema20_5[0] &&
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
//| ExecuteTrade: SL $10 / TP $5, lot tetap                          |
//+------------------------------------------------------------------+
void ExecuteTrade(ENUM_ORDER_TYPE type, double price)
{
   double point     = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   int    stopLevel = (int)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_STOPS_LEVEL);

   double slDist = InpSLPoints * point;
   if(slDist < (stopLevel + 5) * point) slDist = (stopLevel + 5) * point;
   double sl = (type == ORDER_TYPE_BUY) ? price - slDist : price + slDist;
   double tp = (type == ORDER_TYPE_BUY) ? price + InpTPPoints * point : price - InpTPPoints * point;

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
   string comment = "ALKIZ " + dir;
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

   Print("Trade ALKIZ v1.2 dibuka: ticket=", glTicket, " ", EnumToString(type), " ", DoubleToString(lot, 2),
         " lot @ ", DoubleToString(glEntryPrice, _Digits),
         " SL=", DoubleToString(req.sl, _Digits),
         " TP=", DoubleToString(req.tp, _Digits));
}
//+------------------------------------------------------------------+
//| Akhir file ALKIZ v1.2. Ingat: BELUM dikompilasi / di-backtest / demo. |
//| Jangan jalankan EA emas lama (v1/v2) dan ALKIZ v1.2 bersamaan (magic sama). |
//+------------------------------------------------------------------+
