//+------------------------------------------------------------------+
//|  PropFirmGuard_Live.mq5  v1.40 -  شبیه ساز قوانین پراپ فرم با پنل فارسی   |
//|  پنل شناور، تم‌های TradingView، مدیریت سرمایه و پلن معامله روی چارت |
//+------------------------------------------------------------------+
#property copyright "PropFirmGuard"
#property link      "https://chartmasters.top"
#property version   "1.40"
#property description "PropFirmGuard Live Edition - live prop account protection"

#include <Trade\Trade.mqh>
CTrade trade;

//--- تنظیمات چالش Live
// برای شروع چالش تازه، مقادیر شروع و مرجع روزانه را صفر بگذارید.
// برای اتصال به چالش در حال اجرا، بالانس اولیه، تاریخ شروع و مرجع روز جاری را وارد کنید.
// اگر Trailing فعال است، بالاترین Equity ثبت‌شده را نیز وارد کنید.
// پس از Import، تاریخ و سرمایه شروع را بدون تغییر نگه دارید تا مبنا ناخواسته عوض نشود.
input double   InpLiveStartBalance = 0.0; // 0 = بالانس فعلی برای چالش تازه
input datetime InpLiveStartDate    = 0;   // زمان سرور بروکر؛ 0 = همین لحظه برای چالش تازه
input double   InpLivePeakEquity   = 0.0; // سقف Equity قبلی؛ برای چالش موجود با Trailing الزامی
input double   InpLiveDailyReferenceEquity = 0.0; // مقدار بزرگ‌ترِ Balance و Equity در ریست روزانه
input double   InpLiveDailyReferenceBalance = 0.0; // مبنای Balance روز جاری؛ اگر قانون روزانه از Balance محاسبه می‌شود
input datetime InpLiveDailyReferenceDate   = 0;    // زمان سرور در بازه روز معاملاتی جاری، پس از ساعت ریست

//--- مقادیر پیش‌فرض قوانین (بعد از اجرا از پنل قابل تغییرند)
input double InpAccountSize      = 100000;  // فقط برای سازگاری با نسخه قبلی
input double InpDailyLossPct     = 5.0;     // حداکثر زیان روزانه %  (0 = خاموش)
input double InpMaxLossPct       = 10.0;    // حداکثر افت کل %  (0 = خاموش)
input double InpProfitTargetPct  = 10.0;    // تارگت سود %  (0 = خاموش)
input int    InpMinTradingDays   = 4;       // حداقل روز معاملاتی
input int    InpMaxDays          = 30;      // مهلت چالش به روز (0 = نامحدود)
input bool   InpTrailing         = false;   // افت کل شناور (Trailing)
input int    InpResetHour        = 0;       // ساعت ریست روز (وقت سرور)
input bool   InpDailyFromHigher  = true;    // مبنای روز = بیشتر از بالانس و اکوییتی
input double InpMaxFloatRiskPct  = 0;       // حداکثر ریسک شناور %  (0 = خاموش)
input double InpMaxTradeRiskPct  = 0;       // حداکثر ریسک هر معامله %  (0 = خاموش)
input bool   InpAutoClose        = true;    // بستن خودکار پس از نقض قانون
input bool   InpUnblockNextDay   = true;    // رفع مسدودی زیان روزانه در روز بعد
input bool   InpStopOnPass       = true;    // توقف معامله پس از موفقیت
input double InpWarnPct          = 70.0;    // شروع نمایش وضعیت زرد در این درصد از حد مجاز
input long   InpMagic            = 5150150; // مجیک نامبر معاملات پنل

//--- تنظیمات زنده (قابل ویرایش از پنل)
double s_account, s_daily, s_max, s_target, s_mindays, s_maxdays, s_reset, s_warn, s_mfloat, s_mtrade;
double s_riskpct = 1.0, s_lot = 0.10, s_rr = 2.0, s_atrm = 1.0, s_part = 10;
bool   s_trailing, s_higher, s_auto, s_unblock, s_stop, s_alerts, s_grid, s_tv;
bool   s_rmode = true, s_rbase = false, s_floatEnabled = false;

string NKEY[16] = {"account","daily","max","target","mindays","maxdays","reset","warn","mfloat","mtrade",
                   "riskpct","lot","rr","atrm","part","back"};
string NLBL[16] = {"سرمایه اولیه (بالانس شروع چالش)","حداکثر زیان روزانه %","حداکثر افت کل %","تارگت سود %",
                   "حداقل روز معاملاتی","مهلت چالش به روز (0=نامحدود)","ساعت ریست روز (وقت سرور)",
                   "هشدار در % از حد مجاز","حداکثر ریسک شناور % (0=خاموش)","حداکثر ریسک هر معامله % (0=خاموش)",
                   "ریسک هر معامله %","حجم ثابت (Lot)","نسبت R/R پیش‌فرض","فاصله SL پیش‌فرض (× ATR)","درصد بستن بخشی (دکمه %)","روز سپری‌شده از شروع چالش"};
double NMIN[16] = {1,0,0,0,0,0,0,1,0,0, 0.01,0.01,0.5,0.2,1,0};
double NMAX[16] = {1e9,100,100,1000,365,3650,23,99,100,100, 100,1000,20,10,100,3650};
bool   NINT[16] = {false,false,false,false,true,true,true,false,false,false, false,false,false,false,true,true};

string BKEY[10] = {"trail","higher","auto","unblock","stop","alerts","grid","tv","rmode","rbase"};
string BLBL[10] = {"افت کل شناور (Trailing)","مبنای روز: بیشتر از بالانس و اکوییتی","بستن خودکار پس از نقض (کل حساب و همه نمادها)",
                   "رفع مسدودی روزانه در روز بعد","توقف معامله پس از موفقیت","هشدار صوتی (Alert)",
                   "نمایش گرید چارت","سبک TradingView (بدون خط Ask)",
                   "حجم بر اساس ریسک درصدی (خاموش = لات ثابت)","مبنای ریسک: سرمایه چالش (خاموش = بالانس)"};

string TABLBL[5] = {"قوانین","ریسک","رفتار","تم","سرمایه"};

//--- تم‌های چارت (0 = حالت اولیه متاتریدر)
string THN[6]   = {"پیش‌فرض متاتریدر","TradingView Dark","TradingView Light","TradingView Classic","Midnight Blue","OLED Black"};
color  TH_BG[6]   = {C'11,16,26',  C'19,23,34',  C'255,255,255', C'19,23,34',  C'11,18,32',  C'0,0,0'};
color  TH_FG[6]   = {C'150,165,190', C'178,181,190', C'19,23,34', C'178,181,190', C'143,163,192', C'154,160,166'};
color  TH_GRID[6] = {C'30,40,58',  C'42,46,57',  C'240,243,250', C'30,34,45',  C'23,32,54',  C'20,22,26'};
color  TH_UP[6]   = {C'50,205,50', C'8,153,129', C'8,153,129',   C'38,166,154', C'46,189,133', C'0,192,135'};
color  TH_DN[6]   = {C'255,99,71', C'242,54,69', C'242,54,69',   C'239,83,80',  C'246,70,93',  C'255,77,79'};
int    g_theme = 0;
bool   g_light = false;

//--- اعلان زودهنگام توابع ذخیره (چون در بخش‌های بعدی تعریف می‌شوند)
double GVGet(string n, double def);
void   GVSet(string n, double v);
double SGVGet(string n, double def);
void   SGVSet(string n, double v);
string AccountScope();
double LiveBaselineSignature();
bool   BalAtDayStart(datetime ds, double &bal);
void   InitializeLiveChallenge();
void   SetFillingFor(string sym);

ENUM_CHART_PROPERTY_INTEGER CP[13] = {CHART_COLOR_BACKGROUND, CHART_COLOR_FOREGROUND, CHART_COLOR_GRID,
   CHART_COLOR_CHART_UP, CHART_COLOR_CHART_DOWN, CHART_COLOR_CHART_LINE, CHART_COLOR_CANDLE_BULL,
   CHART_COLOR_CANDLE_BEAR, CHART_COLOR_VOLUME, CHART_COLOR_BID, CHART_COLOR_ASK, CHART_COLOR_LAST,
   CHART_COLOR_STOP_LEVEL};
ENUM_CHART_PROPERTY_INTEGER OP[4] = {CHART_SHOW_GRID, CHART_SHOW_ASK_LINE, CHART_SHOW_PERIOD_SEP, CHART_MODE};

//--- وضعیت چالش
string   P, PS;
double   g_dayRef, g_peak, g_startBalance;
datetime g_start, g_dayKey, g_lastStatsRefresh = 0;
datetime g_lastProtectionAttempt = 0, g_lastRiskEnforce = 0;
datetime g_lastPersistenceTouch = 0, g_lastPeakFlush = 0;
bool     g_peakDirty = false;
int      g_blocked = 0;   // 0 آزاد، 1 زیان روزانه، 2 افت کل، 3 موفق، 4 اتمام مهلت
bool     g_liveReady = true, g_realAccount = false, g_manualFreshStart = false;
   bool     g_dayRefVerified = false, g_dailyReferenceMustChange = false;
   bool     g_peakVerified = false;
string   g_liveReason = "", g_accountMode = "DEMO";
string   g_protectionIssue = "";
bool     g_protectionFailurePending = false;
bool     g_fullClosePending = false;
int      g_page = 0;      // 0 پنل اصلی، 1 تنظیمات
int      g_tab  = 0;      // تب تنظیمات

//--- وضعیت ظاهر پنل
int      g_px = 20, g_py = 24;       // گوشه بالا چپ پنل (پیکسل)
bool     g_min = false;              // مینیمایز
double   g_scale = 1.0;              // اندازه پنل
bool     g_drag = false, g_prevDown = false;
int      g_dx = 0, g_dy = 0;

//--- مدیریت سرمایه و پلن معامله
string   PL;                          // پیشوند آبجکت‌های پلن (جدا از P)
const int MT = 30;                    // ارتفاع تب‌های اصلی بالای پنل
int      g_yoff = 0, g_panelH = 0;
long     g_sig = -1;
bool     g_pl_on = false, g_pl_pend = false;
int      g_pl_dir = 1, g_pl_drag = 0;
double   g_pl_entry = 0, g_pl_sl = 0, g_pl_tp = 0;
double   g_pl_lots = 0, g_pl_risk = 0, g_pl_profit = 0, g_pl_rr = 0, g_pl_loss1 = 0, g_pl_prof1 = 0, g_pl_base = 0;
double   g_pl_ptsSL = 0, g_pl_ptsTP = 0;
datetime g_pl_t0 = 0, g_pl_t1 = 0, g_pl_t2 = 0;
string   g_pl_bad = "", g_pl_rule = "", g_msg = "";
datetime g_msgT = 0;
bool     g_fresh = false;
int      g_atr = INVALID_HANDLE;
ulong    g_sel = 0;

//--- مقادیر محاسبه‌شده
double c_bal, c_eq, c_dailyLimit, c_dailyLoss, c_dailyLeft, c_floor, c_ddUsed, c_ddLimit, c_ddRatio;
double c_target, c_profit, c_pRatio, c_totalRisk, c_slPnl;
int    c_noSL, c_tdays, c_elapsed;
string c_cur;

const int    PWM    = 380;     // عرض پنل وضعیت و تنظیمات
const int    PWT    = 250;     // عرض پنل معامله (جمع‌وجور)
int          PW     = 380;     // عرض فعلی پنل (قبل از اعمال مقیاس)
int          g_bfs  = 9;       // اندازه فونت دکمه‌ها
const int    HDR_H  = 42;      // ارتفاع هدر
const string FONT   = "Tahoma";
const string FONT_B = "Tahoma Bold";

//--- رنگ‌های پنل (با تم تغییر می‌کنند)
//--- Pro Panel v2 design tokens (dark defaults; SetPanelPalette refines per theme)
color COL_BG     = C'10,15,26';    // #0A0F1A ink navy
color COL_BORDER = C'38,52,80';    // #263450
color COL_HDR    = C'13,20,36';    // #0D1424
color COL_CARD   = C'17,26,44';    // #111A2C
color COL_CARD2  = C'14,22,38';    // #0E1626
color COL_CBORD  = C'30,42,66';    // #1E2A42
color COL_HAIR   = C'27,41,66';    // #1B2942 hairline
color COL_TRACK  = C'7,11,19';     // #070B13
color COL_TXT    = C'237,242,250'; // #EDF2FA
color COL_MUTED  = C'139,155,180'; // #8B9BB4
color COL_BTN    = C'11,127,255';  // #0B7FFF azure primary
color COL_BTN2   = C'27,39,64';    // #1B2740
color COL_ACCENT = C'56,189,248';  // #38BDF8 cyan accent
color COL_TICK   = C'199,210,228'; // #C7D2E4
color COL_FIELD  = C'10,17,31';    // #0A111F
color COL_WARN   = C'245,181,68';  // #F5B544 amber
color cUp = C'52,211,153', cDown = C'244,63,94', cWarn = C'245,181,68', cInfo = C'56,189,248';
color cOn = C'14,107,79', cOff = C'122,36,56', cTgt = C'56,189,248';

//+------------------------------------------------------------------+
//| رنگ، تم پنل و تم چارت                                            |
//+------------------------------------------------------------------+
color Mix(color a, color b, double t)
{
   int ca = (int)a, cb = (int)b;
   int r  = (int)MathRound((ca & 0xFF) * (1.0 - t) + (cb & 0xFF) * t);
   int g  = (int)MathRound(((ca >> 8) & 0xFF) * (1.0 - t) + ((cb >> 8) & 0xFF) * t);
   int bl = (int)MathRound(((ca >> 16) & 0xFF) * (1.0 - t) + ((cb >> 16) & 0xFF) * t);
   return (color)((bl << 16) | (g << 8) | r);
}
double Lum(color c)
{
   int ci = (int)c;
   return 0.299 * (ci & 0xFF) + 0.587 * ((ci >> 8) & 0xFF) + 0.114 * ((ci >> 16) & 0xFF);
}

//--- رنگ‌های پنل از روی تم انتخابی ساخته می‌شود تا با چارت هماهنگ باشد
void SetPanelPalette()
{
   int t = g_theme;
   g_light = Lum(TH_BG[t]) > 140;
   //--- Pro Panel v2: premium dark trading-terminal palette; coherent light twin.
   //    Panel tokens are fixed by design (chart colors still follow the theme).
   if(g_light)
   {
      COL_BG = C'238,242,248'; COL_BORDER = C'195,208,226'; COL_HDR   = C'255,255,255';
      COL_CARD = C'255,255,255'; COL_CARD2 = C'244,247,252'; COL_CBORD = C'216,225,238';
      COL_HAIR = C'216,225,238'; COL_TRACK = C'223,231,242'; COL_FIELD = C'255,255,255';
      COL_TXT = C'20,33,58';   COL_MUTED = C'91,107,132';  COL_TICK  = C'51,70,95';
      COL_BTN = C'11,111,224'; COL_BTN2  = C'227,235,246'; COL_ACCENT = C'2,132,199';
      cUp = C'5,150,105'; cDown = C'225,29,72'; cWarn = C'217,119,6'; cInfo = COL_ACCENT;
      cOn = C'4,120,87';  cOff  = C'190,18,60'; cTgt  = COL_ACCENT;
   }
   else
   {
      COL_BG = C'10,15,26';    COL_BORDER = C'38,52,80';   COL_HDR   = C'13,20,36';
      COL_CARD = C'17,26,44';  COL_CARD2  = C'14,22,38';   COL_CBORD = C'30,42,66';
      COL_HAIR = C'27,41,66';  COL_TRACK  = C'7,11,19';    COL_FIELD = C'10,17,31';
      COL_TXT = C'237,242,250'; COL_MUTED = C'139,155,180'; COL_TICK = C'199,210,228';
      COL_BTN = C'11,127,255'; COL_BTN2   = C'27,39,64';   COL_ACCENT = C'56,189,248';
      cUp = C'52,211,153'; cDown = C'244,63,94'; cWarn = C'245,181,68'; cInfo = COL_ACCENT;
      cOn = C'14,107,79';  cOff   = C'122,36,56'; cTgt  = COL_ACCENT;
   }
   COL_WARN = cWarn;
}

//--- ذخیره رنگ‌های اولیه چارت (فقط یک بار، قبل از اولین تغییر)
void SaveOriginals()
{
   if(GlobalVariableCheck(P + "oc_saved")) return;
   for(int i = 0; i < 13; i++) GVSet("oc_" + IntegerToString(i), (double)ChartGetInteger(0, CP[i]));
   for(int i = 0; i < 4; i++)  GVSet("oo_" + IntegerToString(i), (double)ChartGetInteger(0, OP[i]));
   GVSet("oc_saved", 1);
}
void RestoreOptions()
{
   if(!GlobalVariableCheck(P + "oc_saved")) return;
   for(int i = 0; i < 4; i++) ChartSetInteger(0, OP[i], (long)GVGet("oo_" + IntegerToString(i), 0));
}
void RestoreOriginals()
{
   if(!GlobalVariableCheck(P + "oc_saved")) return;
   for(int i = 0; i < 13; i++) ChartSetInteger(0, CP[i], (long)GVGet("oc_" + IntegerToString(i), 0));
   RestoreOptions();
}

//--- اعمال تم روی چارت متاتریدر
void ApplyChart()
{
   if(g_theme <= 0){ RestoreOriginals(); ChartRedraw(); return; }
   SaveOriginals();
   int t = g_theme;
   color bg = TH_BG[t], fg = TH_FG[t], up = TH_UP[t], dn = TH_DN[t];
   ChartSetInteger(0, CHART_COLOR_BACKGROUND,  bg);
   ChartSetInteger(0, CHART_COLOR_FOREGROUND,  fg);
   ChartSetInteger(0, CHART_COLOR_GRID,        TH_GRID[t]);
   ChartSetInteger(0, CHART_COLOR_CHART_UP,    up);
   ChartSetInteger(0, CHART_COLOR_CHART_DOWN,  dn);
   ChartSetInteger(0, CHART_COLOR_CHART_LINE,  fg);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BULL, up);
   ChartSetInteger(0, CHART_COLOR_CANDLE_BEAR, dn);
   ChartSetInteger(0, CHART_COLOR_VOLUME,      Mix(bg, fg, 0.50));
   ChartSetInteger(0, CHART_COLOR_BID,         Mix(bg, fg, 0.55));
   ChartSetInteger(0, CHART_COLOR_ASK,         Mix(bg, dn, 0.60));
   ChartSetInteger(0, CHART_COLOR_LAST,        Mix(bg, fg, 0.40));
   ChartSetInteger(0, CHART_COLOR_STOP_LEVEL,  dn);
   ChartSetInteger(0, CHART_SHOW_GRID, s_grid);
   if(s_tv)
   {
      ChartSetInteger(0, CHART_SHOW_ASK_LINE, false);
      ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, false);
      ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
   }
   else
   {
      ChartSetInteger(0, CHART_SHOW_ASK_LINE,   (long)GVGet("oo_1", 0));
      ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, (long)GVGet("oo_2", 0));
      ChartSetInteger(0, CHART_MODE,            (long)GVGet("oo_3", CHART_CANDLES));
   }
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| مقیاس                                                            |
//+------------------------------------------------------------------+
int S(int v){ return (int)MathRound(v * g_scale); }
int SF(int sz){ return (int)MathMax(7.0, MathRound(sz * g_scale)); }

//+------------------------------------------------------------------+
//| ذخیره و بازیابی                                                  |
//+------------------------------------------------------------------+
double GVGet(string n, double def)
{
   string key = P + n;
   if(StringLen(key) > 63) return def;
   return GlobalVariableCheck(key) ? GlobalVariableGet(key) : def;
}
void GVSet(string n, double v)
{
   string key = P + n;
   if(StringLen(key) > 63)
   {
      Print("PropFirmGuard Live: global variable key too long: ", StringLen(key));
      return;
   }
   if(GlobalVariableSet(key, v) == 0)
      Print("PropFirmGuard Live: failed to save global variable ", key, " error ", GetLastError());
}

// State is isolated by both broker company and server, not just account login.
double SGVGet(string n, double def)
{
   string key = PS + n;
   if(StringLen(key) > 63) return def;
   return GlobalVariableCheck(key) ? GlobalVariableGet(key) : def;
}
void SGVSet(string n, double v)
{
   string key = PS + n;
   if(StringLen(key) > 63)
   {
      Print("PropFirmGuard Live: challenge-state key too long: ", StringLen(key));
      return;
   }
   if(GlobalVariableSet(key, v) == 0)
      Print("PropFirmGuard Live: failed to save challenge state ", key, " error ", GetLastError());
}
double SGVGetCompat(string currentKey, string legacyKey, double def)
{
   string current = PS + currentKey;
   if(StringLen(current) <= 63 && GlobalVariableCheck(current))
      return GlobalVariableGet(current);

   string legacy = PS + legacyKey;
   if(StringLen(legacy) <= 63 && GlobalVariableCheck(legacy))
      return GlobalVariableGet(legacy);
   return def;
}

string AccountScope()
{
   string server = AccountInfoString(ACCOUNT_SERVER);
   string identity = AccountInfoString(ACCOUNT_COMPANY) + "|" + server;
   ulong hash = 0;
   for(int i = 0; i < StringLen(identity); i++)
      hash = (hash * 131 + (ulong)StringGetCharacter(identity, i)) % 2147483647;

   // Keep the readable part short; the hash distinguishes servers with similar names.
   string readable = "";
   for(int i = 0; i < StringLen(server) && StringLen(readable) < 12; i++)
   {
      ushort ch = StringGetCharacter(server, i);
      if((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9'))
         readable += StringSubstr(server, i, 1);
      else if(StringLen(readable) > 0 && StringSubstr(readable, StringLen(readable)-1, 1) != "_")
         readable += "_";
   }
   while(StringLen(readable) > 0 && StringSubstr(readable, StringLen(readable)-1, 1) == "_")
      readable = StringSubstr(readable, 0, StringLen(readable)-1);
   if(readable == "") readable = "server";
   return readable + "_" + IntegerToString((long)hash);
}

bool CanSendLiveRequests()
{
   return (TerminalInfoInteger(TERMINAL_CONNECTED) &&
           TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
           MQLInfoInteger(MQL_TRADE_ALLOWED) &&
           AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) &&
           AccountInfoInteger(ACCOUNT_TRADE_EXPERT));
}

double NumGet(int i)
{
   switch(i){ case 0: return s_account; case 1: return s_daily; case 2: return s_max; case 3: return s_target;
              case 4: return s_mindays; case 5: return s_maxdays; case 6: return s_reset; case 7: return s_warn;
              case 8: return s_mfloat;  case 9: return s_mtrade;
              case 10: return s_riskpct; case 11: return s_lot; case 12: return s_rr;
              case 13: return s_atrm; case 14: return s_part; case 15: return c_elapsed; }
   return 0;
}
void NumSet(int i, double v)
{
   switch(i){ case 0: s_account=v; break; case 1: s_daily=v; break; case 2: s_max=v; break; case 3: s_target=v; break;
              case 4: s_mindays=v; break; case 5: s_maxdays=v; break; case 6: s_reset=v; break; case 7: s_warn=v; break;
              case 8: s_mfloat=v; break;  case 9: s_mtrade=v; break;
              case 10: s_riskpct=v; break; case 11: s_lot=v; break; case 12: s_rr=v; break;
              case 13: s_atrm=v; break; case 14: s_part=v; break; }
}
bool BoolGet(int i)
{
   switch(i){ case 0: return s_trailing; case 1: return s_higher; case 2: return s_auto;
              case 3: return s_unblock;  case 4: return s_stop;   case 5: return s_alerts;
              case 6: return s_grid;     case 7: return s_tv;
              case 8: return s_rmode;    case 9: return s_rbase; }
   return false;
}
void BoolSet(int i, bool v)
{
   switch(i){ case 0: s_trailing=v; break; case 1: s_higher=v; break; case 2: s_auto=v; break;
              case 3: s_unblock=v; break;  case 4: s_stop=v; break;   case 5: s_alerts=v; break;
              case 6: s_grid=v; break;     case 7: s_tv=v; break;
              case 8: s_rmode=v; break;    case 9: s_rbase=v; break; }
}

void LoadDefaults()
{
   s_account=InpAccountSize; s_daily=InpDailyLossPct; s_max=InpMaxLossPct; s_target=InpProfitTargetPct;
   s_mindays=InpMinTradingDays; s_maxdays=InpMaxDays; s_reset=InpResetHour; s_warn=InpWarnPct;
   s_mfloat=InpMaxFloatRiskPct; s_mtrade=InpMaxTradeRiskPct;
   s_trailing=InpTrailing; s_higher=InpDailyFromHigher; s_auto=InpAutoClose;
   s_unblock=InpUnblockNextDay; s_stop=InpStopOnPass; s_alerts=false;
   s_grid=true; s_tv=true; s_floatEnabled=(InpMaxFloatRiskPct > 0);
   s_riskpct=1.0; s_lot=0.10; s_rr=2.0; s_atrm=1.0; s_part=10; s_rmode=true; s_rbase=false;
}
void SaveSettings()
{
   for(int i=0;i<15;i++) GVSet("s_"+NKEY[i], NumGet(i));
   for(int i=0;i<10;i++) GVSet("s_"+BKEY[i], BoolGet(i) ? 1 : 0);
   GVSet("s_floatEnabled", s_floatEnabled ? 1 : 0);
   GVSet("s_inited", 1);
}
void LoadSettings()
{
   LoadDefaults();
   if(!GlobalVariableCheck(P+"s_inited"))
   {
      s_alerts = false;
      SaveSettings();
      return;
   }
   for(int i=0;i<15;i++) NumSet(i, GVGet("s_"+NKEY[i], NumGet(i)));
   for(int i=0;i<10;i++) BoolSet(i, GVGet("s_"+BKEY[i], BoolGet(i) ? 1 : 0) > 0.5);
   s_floatEnabled = GVGet("s_floatEnabled", s_mfloat > 0 ? 1 : 0) > 0.5;

   // These define the prop firm's rule interpretation and cannot be changed
   // through the dashboard or overridden by stale saved settings.
   s_trailing = InpTrailing;
   s_higher = InpDailyFromHigher;
   s_reset = (int)MathMax(0, MathMin(23, InpResetHour));

   // Live Edition is intentionally silent even if old settings had alerts enabled.
   s_alerts = false;
   GVSet("s_alerts", 0);
}

void SaveState()
{
   SGVSet("start", (double)g_start); SGVSet("startBalance", g_startBalance);
   SGVSet("dayKey", (double)g_dayKey);
   SGVSet("dayRef", g_dayRef); SGVSet("peak", g_peak); SGVSet("peakOk", g_peakVerified ? 1 : 0);
   SGVSet("blocked", g_blocked);
   SGVSet("liveReady", g_liveReady ? 1 : 0);
   SGVSet("freshStart", g_manualFreshStart ? 1 : 0);
   SGVSet("dayRefOk", g_dayRefVerified ? 1 : 0);
   SGVSet("dayRefNeed", g_dailyReferenceMustChange ? 1 : 0);
   SGVSet("closePending", g_fullClosePending ? 1 : 0);
   SGVSet("protFail", g_protectionFailurePending ? 1 : 0);
}
void LoadState()
{
   g_start   = (datetime)SGVGet("start", (double)TimeCurrent());
   // Never silently replace a missing challenge baseline with today's balance.
   bool hasStartBalance = GlobalVariableCheck(PS+"startBalance");
   if(hasStartBalance)
   {
      g_startBalance = SGVGet("startBalance", 0);
      hasStartBalance = (g_startBalance > 0);
   }
   if(!hasStartBalance && InpLiveStartBalance > 0 && InpLiveStartDate > 0 &&
      InpLiveStartDate <= TimeCurrent())
   {
      // Recover only from explicit user-supplied historical challenge inputs.
      g_startBalance = InpLiveStartBalance;
      g_start = InpLiveStartDate;
      SGVSet("startBalance", g_startBalance);
      SGVSet("start", (double)g_start);
      hasStartBalance = true;
   }
   else if(!hasStartBalance)
      g_startBalance = 0;
   s_account = g_startBalance;
   g_dayKey  = (datetime)SGVGet("dayKey", 0);
   g_dayRef  = SGVGet("dayRef", AccountInfoDouble(ACCOUNT_BALANCE));
   bool hasSavedPeak = GlobalVariableCheck(PS+"peak");
   g_peak = SGVGet("peak", AccountInfoDouble(ACCOUNT_EQUITY));
   if(GlobalVariableCheck(PS+"peakOk") ||
      (StringLen(PS+"peakVerified") <= 63 && GlobalVariableCheck(PS+"peakVerified")))
      g_peakVerified = SGVGetCompat("peakOk", "peakVerified", 0) > 0.5;
   else
   {
      // Older versions saved the peak but did not store an explicit confidence flag.
      g_peakVerified = (hasSavedPeak && g_peak > 0);
      SGVSet("peakOk", g_peakVerified ? 1 : 0);
   }
   g_blocked = (int)SGVGet("blocked", 0);
   g_liveReady = (SGVGet("liveReady", 1) > 0.5 && hasStartBalance);
   g_manualFreshStart = SGVGetCompat("freshStart", "manualFreshStart", 0) > 0.5;
   g_dayRefVerified = SGVGetCompat("dayRefOk", "dayRefVerified", 0) > 0.5;
   g_dailyReferenceMustChange = SGVGetCompat("dayRefNeed", "dailyReferenceMustChange", 0) > 0.5;
   g_fullClosePending = SGVGetCompat("closePending", "fullClosePending", 0) > 0.5;
   g_protectionFailurePending = SGVGet("protFail", 0) > 0.5;
   if(g_protectionFailurePending && g_protectionIssue == "")
      g_protectionIssue = "خطای حفاظتی از اجرای قبلی ثبت شده؛ وضعیت پوزیشن‌ها و سفارش‌ها را بررسی کن.";
   if(!hasStartBalance)
      g_liveReason = "سرمایه شروع ذخیره نشده؛ Start Balance و Start Date معتبر را وارد کن.";
   else
      g_liveReason = g_liveReady ? "" : "اطلاعات شروع چالش کامل نیست؛ ورودی‌های Live را بررسی کن.";
}

// Hash the three import values. Changing them intentionally re-imports the challenge,
// while normal restarts keep the persisted peak, block status and daily state.
double LiveBaselineSignature()
{
   // Historical peak and current-day reference are excluded: correcting either
   // must not reset the challenge start date or clear an existing violation.
   string raw = DoubleToString(InpLiveStartBalance, 8) + "|" +
                IntegerToString((long)InpLiveStartDate);
   ulong hash = 0;
   for(int i = 0; i < StringLen(raw); i++)
      hash = (hash * 131 + (ulong)StringGetCharacter(raw, i)) % 2147483647;
   return (double)hash;
}

double LiveRuleModeSignature()
{
   // Reset hour and daily-loss basis affect the daily reference.
   string raw = IntegerToString((long)s_reset) + "|" +
                (s_higher ? "1" : "0");
   ulong hash = 0;
   for(int i = 0; i < StringLen(raw); i++)
      hash = (hash * 131 + (ulong)StringGetCharacter(raw, i)) % 2147483647;
   return (double)hash;
}

double LiveTrailingModeSignature()
{
   return s_trailing ? 1.0 : 0.0;
}

double LiveDailyReferenceSignature()
{
   // Only the active rule basis counts. Editing the unused input must not
   // make an old, still-unchanged daily reference look freshly confirmed.
   string activeReference = s_higher
      ? DoubleToString(InpLiveDailyReferenceEquity, 8)
      : DoubleToString(InpLiveDailyReferenceBalance, 8);
   string raw = activeReference + "|" +
                IntegerToString((long)InpLiveDailyReferenceDate);
   ulong hash = 0;
   for(int i = 0; i < StringLen(raw); i++)
      hash = (hash * 131 + (ulong)StringGetCharacter(raw, i)) % 2147483647;
   return (double)hash;
}

bool HasPriorTradingHistory(bool &historyAvailable)
{
   historyAvailable = false;
   datetime now = TimeCurrent();
   if(!HistorySelect(0, now)) return false;
   historyAvailable = true;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      long type = HistoryDealGetInteger(deal, DEAL_TYPE);
      if(type == DEAL_TYPE_BUY || type == DEAL_TYPE_SELL) return true;
   }
   return false;
}

void InitializeLiveChallenge()
{
   datetime now = TimeCurrent();
   bool importing = (InpLiveStartBalance > 0 || InpLiveStartDate > 0 ||
                     InpLivePeakEquity > 0 || InpLiveDailyReferenceEquity > 0 ||
                     InpLiveDailyReferenceBalance > 0);
   bool balanceValid = (InpLiveStartBalance > 0);
   bool dateValid = (InpLiveStartDate > 0 && InpLiveStartDate <= now);
   bool historyAvailable = false;
   bool hasHistory = false;
   bool noOpenExposure = (PositionsTotal() == 0 && OrdersTotal() == 0);
   double dailyReference = 0;
   bool dailyRefValid = false;

   if(!importing)
   {
      // A fresh start is inferred only when account history is readable,
      // contains no trades, and the account has no active exposure.
      hasHistory = HasPriorTradingHistory(historyAvailable);
      g_start = now;
      g_startBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      // A fresh challenge is never created silently on first attachment.
      // This avoids treating an old challenge with expired terminal state as new.
      g_liveReady = false;

      if(!historyAvailable)
         g_liveReason = "تاریخچه حساب در دسترس نیست؛ برای چالش قبلی، Start Balance و Start Date را وارد کن.";
      else if(hasHistory)
         g_liveReason = "سابقه معامله پیدا شد؛ اطلاعات شروع چالش را وارد کن.";
      else if(!noOpenExposure)
         g_liveReason = "برای شروع چالش تازه، ابتدا تمام پوزیشن‌ها و سفارش‌های معلق را ببند.";
      else
         g_liveReason = "برای شروع چالش تازه از بالانس فعلی، دکمه شروع تازه را بزن؛ برای چالش فعال، Start Balance و Start Date را وارد کن.";
   }
   else
   {
      g_start = dateValid ? InpLiveStartDate : now;
      g_startBalance = balanceValid ? InpLiveStartBalance : AccountInfoDouble(ACCOUNT_BALANCE);

      dailyReference = s_higher ? InpLiveDailyReferenceEquity : InpLiveDailyReferenceBalance;
      dailyRefValid = (dailyReference > 0 && InpLiveDailyReferenceDate > 0 &&
                       InpLiveDailyReferenceDate <= now &&
                       DayStart(InpLiveDailyReferenceDate) == DayStart(now));

      // Balance-at-reset is recoverable from deal history. Equity-at-reset is
      // not, so the latter must be supplied explicitly for an active challenge.
      if(!s_higher && !dailyRefValid)
         dailyRefValid = BalAtDayStart(DayStart(now), dailyReference);

      bool peakValid = (!s_trailing || InpLivePeakEquity > 0);
      g_liveReady = (balanceValid && dateValid && peakValid && dailyRefValid);

      if(!balanceValid || !dateValid)
         g_liveReason = "Start Balance یا Start Date نامعتبر است.";
      else if(s_trailing && InpLivePeakEquity <= 0)
         g_liveReason = "برای Trailing، Peak Equity قبلی لازم است.";
      else if(!dailyRefValid)
         g_liveReason = s_higher
            ? "Daily Max Balance/Equity روز جاری لازم است."
            : "Daily Reference Balance قابل بازیابی نیست؛ مقدار و تاریخ را وارد کن.";
   }

   s_account = g_startBalance;
   g_dayKey = 0;
   g_dayRef = 0;
   g_dayRefVerified = !importing;
   g_dailyReferenceMustChange = false;

   if(importing)
   {
      // Never reuse a day watermark captured before this challenge was imported.
      SGVSet("dayEq", dailyRefValid ? dailyReference : 0);
      SGVSet("dayEqKey", dailyRefValid ? (double)DayStart(now) : 0);
      if(dailyRefValid)
      {
         g_dayKey = DayStart(now);
         g_dayRef = dailyReference;
         g_dayRefVerified = true;
      }
   }

   g_fresh = !importing;
   g_manualFreshStart = false;
   g_peak = (InpLivePeakEquity > 0)
            ? MathMax(InpLivePeakEquity, AccountInfoDouble(ACCOUNT_EQUITY))
            : AccountInfoDouble(ACCOUNT_EQUITY);
   bool importedPeakValid = (importing ? (!s_trailing || InpLivePeakEquity > 0) : false);
   g_peakVerified = (g_peak > 0 && importedPeakValid);
   g_blocked = 0;
   g_protectionIssue = "";

   if(g_liveReady) g_liveReason = "";

   SGVSet("baselineSigV2", LiveBaselineSignature());
   SGVSet("modeSig", LiveRuleModeSignature());
   SGVSet("trailModeSig", LiveTrailingModeSignature());
   // Save current daily-reference inputs so stale values from an older
   // challenge are not reapplied after a confirmed fresh start.
   SGVSet("dailyRefSig", LiveDailyReferenceSignature());
   SaveState();
   GlobalVariablesFlush();
}

void RefreshLiveReadiness()
{
   bool oldReady = g_liveReady;
   string oldReason = g_liveReason;

   bool startValid = (g_startBalance > 0 &&
                     (g_manualFreshStart ||
                      (InpLiveStartBalance > 0 && InpLiveStartDate > 0 &&
                       InpLiveStartDate <= TimeCurrent())));
   bool peakValid = (!s_trailing ||
                     (g_peakVerified && (g_manualFreshStart || InpLivePeakEquity > 0)));
   bool dailyRefValid = (!g_dailyReferenceMustChange &&
                         g_dayRefVerified && g_dayKey == DayStart(TimeCurrent()));

   g_liveReady = startValid && peakValid && dailyRefValid;
   if(g_liveReady) g_liveReason = "";
   else if(!startValid)
      g_liveReason = "برای چالش فعال، Start Balance و Start Date را وارد کن؛ برای چالش تازه، حساب را خالی کن و دکمه شروع تازه را بزن.";
   else if(!peakValid)
      g_liveReason = g_manualFreshStart
         ? "Peak ذخیره‌شدهٔ چالش تازه پیدا نشد؛ در حساب خالی، چالش را دوباره از همین لحظه شروع کن."
         : "Peak Equity قبلی چالش را در ورودی Live وارد کن.";
   else
      g_liveReason = s_higher
         ? "Daily Max Balance/Equity روز جاری لازم است."
         : "Daily Reference Balance قابل بازیابی نیست؛ مقدار و تاریخ را وارد کن.";

   if(oldReady != g_liveReady || oldReason != g_liveReason)
      SaveState();
}

void ResetChallenge()
{
   g_start = TimeCurrent();
   // Explicit reset starts a genuinely new challenge from the current account balance.
   g_startBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   s_account = g_startBalance;
   g_dayKey = 0; g_fresh = true;
   g_manualFreshStart = true;
   g_dayRef = 0;
   g_dayRefVerified = true;
   g_dailyReferenceMustChange = false;
   SGVSet("dayEq", 0);
   SGVSet("dayEqKey", 0);
   g_protectionIssue = "";
   g_protectionFailurePending = false;
   g_fullClosePending = false;
   g_peak = AccountInfoDouble(ACCOUNT_EQUITY);
   g_peakVerified = (g_peak > 0);
   g_blocked = 0;
   g_liveReady = (g_startBalance > 0);
   g_liveReason = g_liveReady ? "" : "بالانس حساب برای شروع چالش معتبر نیست.";

   SGVSet("baselineSigV2", LiveBaselineSignature());
   SGVSet("modeSig", LiveRuleModeSignature());
   SGVSet("trailModeSig", LiveTrailingModeSignature());
   SGVSet("dailyRefSig", LiveDailyReferenceSignature());
   SaveState();
   GlobalVariablesFlush();
}

//--- موقعیت، مینیمایز و اندازه پنل
void ClampPanel()
{
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(cw > 0) g_px = MathMax(0, MathMin(g_px, MathMax(0, cw - S(PW))));
   if(ch > 0) g_py = MathMax(0, MathMin(g_py, MathMax(0, ch - S(HDR_H))));
}
void SaveLayout(){ GVSet("px", g_px); GVSet("py", g_py); GVSet("min", g_min ? 1 : 0); GVSet("scale", g_scale); }
void LoadLayout()
{
   g_scale = GVGet("scale", 1.0);
   if(g_scale != 0.9 && g_scale != 1.0 && g_scale != 1.15) g_scale = 1.0;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   if(cw <= 0) cw = 900;
   g_px  = (int)GVGet("px", cw - S(PW) - 16);
   g_py  = (int)GVGet("py", 24);
   g_min = GVGet("min", 0) > 0.5;
   ClampPanel();
}

//+------------------------------------------------------------------+
//| ابزارها                                                          |
//+------------------------------------------------------------------+
string Fmt(double v){ return (v == MathFloor(v)) ? IntegerToString((long)v) : DoubleToString(v, 2); }

// عدد با جداکننده هزارگان
string Money(double v, int digits = 2)
{
   string s = DoubleToString(MathAbs(v), digits);
   int dot = StringFind(s, ".");
   string ip = (dot >= 0) ? StringSubstr(s, 0, dot) : s;
   string fp = (dot >= 0) ? StringSubstr(s, dot) : "";
   string out = "";
   int n = StringLen(ip);
   for(int i = 0; i < n; i++)
   {
      out += StringSubstr(ip, i, 1);
      int rem = n - i - 1;
      if(rem > 0 && rem % 3 == 0) out += ",";
   }
   return (v < 0 ? "-" : "") + out + fp;
}

// تبدیل ارقام فارسی/عربی و جداکننده‌ها به انگلیسی
string NormNum(string s)
{
   string r = "";
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
   {
      ushort c = StringGetCharacter(s, i);
      if(c >= 0x06F0 && c <= 0x06F9)      c = (ushort)('0' + (c - 0x06F0));
      else if(c >= 0x0660 && c <= 0x0669) c = (ushort)('0' + (c - 0x0660));
      else if(c == 0x066B || c == ',' || c == 0x060C || c == 0x066C) c = '.';
      if(c == ' ') continue;
      r += ShortToString(c);
   }
   return r;
}

//--- بالانس ابتدای روز از روی تاریخچه (برای وقتی که اکسپرت وسط روز یا روی حساب فعال وصل می‌شود)
bool BalAtDayStart(datetime ds, double &bal)
{
   bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(!HistorySelect(ds, TimeCurrent() + 1)) return false;
   double sum = 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      sum += HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
           + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
   }
   bal -= sum;
   return true;
}

datetime DayStart(datetime now)
{
   MqlDateTime s; TimeToStruct(now, s);
   s.hour = (int)s_reset; s.min = 0; s.sec = 0;
   datetime ds = StructToTime(s);
   if(ds > now) ds -= 86400;
   return ds;
}

int CountTradingDays()
{
   if(!HistorySelect(g_start, TimeCurrent() + 86400)) return 0;
   datetime days[]; int n = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      long type = HistoryDealGetInteger(t, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;
      datetime d = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
      d = DayStart(d);
      bool found = false;
      for(int k = 0; k < n; k++) if(days[k] == d){ found = true; break; }
      if(!found){ ArrayResize(days, n + 1); days[n++] = d; }
   }
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      datetime d = (datetime)PositionGetInteger(POSITION_TIME);
      if(d < g_start) continue;
      d = DayStart(d);
      bool found = false;
      for(int k = 0; k < n; k++) if(days[k] == d){ found = true; break; }
      if(!found){ ArrayResize(days, n + 1); days[n++] = d; }
   }
   return n;
}

bool TradeRequestSucceeded(bool sent)
{
   uint rc = trade.ResultRetcode();
   return (sent && (rc == TRADE_RETCODE_DONE ||
                    rc == TRADE_RETCODE_DONE_PARTIAL ||
                    rc == TRADE_RETCODE_NO_CHANGES));
}

void SetProtectionFailure(string action)
{
   g_protectionIssue = action + ": " + trade.ResultRetcodeDescription();
   if(!g_protectionFailurePending)
   {
      g_protectionFailurePending = true;
      SaveState();
      GlobalVariablesFlush();
   }
}

bool CloseEverything()
{
   bool previousPending = g_fullClosePending;
   bool previousFailure = g_protectionFailurePending;
   bool allOk = true;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t > 0 && PositionSelectByTicket(t))
      {
         SetFillingFor(PositionGetString(POSITION_SYMBOL));
         bool sent = trade.PositionClose(t);
         if(!TradeRequestSucceeded(sent))
         {
            SetProtectionFailure("بستن پوزیشن ناموفق بود");
            allOk = false;
         }
      }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t > 0)
      {
         bool sent = trade.OrderDelete(t);
         if(!TradeRequestSucceeded(sent))
         {
            SetProtectionFailure("حذف سفارش معلق ناموفق بود");
            allOk = false;
         }
      }
   }
   // A partial close or an order that activates during the loop can leave
   // exposure behind even when individual requests returned success.
   if(PositionsTotal() > 0 || OrdersTotal() > 0)
   {
      g_protectionIssue = "بستن کامل حساب کامل نشد؛ هنوز پوزیشن یا سفارش معلق باز است.";
      allOk = false;
   }
   g_fullClosePending = !allOk;
   if(allOk)
   {
      g_protectionIssue = "";
      g_protectionFailurePending = false;
   }
   SaveState();
   if(previousPending != g_fullClosePending || previousFailure != g_protectionFailurePending)
      GlobalVariablesFlush();
   return allOk;
}

//+------------------------------------------------------------------+
//| ریسک شناور: زیان در صورت خوردن حد ضرر (از قیمت ورود تا SL)       |
//+------------------------------------------------------------------+
// پوزیشن باید قبلاً انتخاب شده باشد. خروجی: ریسک (مثبت) یا 0 اگر SL ندارد
double PosRisk(double &pnlAtSL)
{
   pnlAtSL = 0;
   double sl = PositionGetDouble(POSITION_SL);
   if(sl <= 0) return 0;
   ENUM_ORDER_TYPE ot = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double p = 0;
   if(!OrderCalcProfit(ot, PositionGetString(POSITION_SYMBOL), PositionGetDouble(POSITION_VOLUME),
                       PositionGetDouble(POSITION_PRICE_OPEN), sl, p)) return -1.0;
   // Include accrued swap in the estimated result at the stop-loss level.
   p += PositionGetDouble(POSITION_SWAP);
   pnlAtSL = p;
   return (p < 0) ? -p : 0;
}

void CalcRisk()
{
   c_totalRisk = 0; c_slPnl = 0; c_noSL = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetDouble(POSITION_SL) <= 0)
      {
         c_noSL++;
         c_slPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         continue;
      }
      double pnl; double r = PosRisk(pnl);
      if(r < 0)
      {
         // SL exists but broker profit conversion failed: risk is unknown, not zero.
         c_noSL++;
         c_slPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         continue;
      }
      c_totalRisk += r;
      c_slPnl += pnl;
   }
}

// Pending orders are included in pre-trade risk checks so several pending
// entries cannot collectively exceed the configured limits.
void CalcPendingRisk(double &totalRisk, double &pnlAtSL, int &noSL)
{
   totalRisk = 0;
   pnlAtSL = 0;
   noSL = 0;

   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;

      ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool buy = (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP ||
                  type == ORDER_TYPE_BUY_STOP_LIMIT);
      bool sell = (type == ORDER_TYPE_SELL_LIMIT || type == ORDER_TYPE_SELL_STOP ||
                   type == ORDER_TYPE_SELL_STOP_LIMIT);
      if(!buy && !sell) continue;

      double sl = OrderGetDouble(ORDER_SL);
      double volume = OrderGetDouble(ORDER_VOLUME_CURRENT);
      double entry = OrderGetDouble(ORDER_PRICE_OPEN);
      if(type == ORDER_TYPE_BUY_STOP_LIMIT || type == ORDER_TYPE_SELL_STOP_LIMIT)
      {
         double stopLimitPrice = OrderGetDouble(ORDER_PRICE_STOPLIMIT);
         if(stopLimitPrice > 0) entry = stopLimitPrice;
      }
      if(sl <= 0 || volume <= 0 || entry <= 0)
      {
         noSL++;
         continue;
      }

      double pnl = 0;
      ENUM_ORDER_TYPE calcType = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(!OrderCalcProfit(calcType, OrderGetString(ORDER_SYMBOL), volume, entry, sl, pnl))
      {
         noSL++;
         continue;
      }

      pnlAtSL += pnl;
      if(pnl < 0) totalRisk += -pnl;
   }
}

// Remove pending orders that violate per-trade or total open-risk limits.
bool EnforcePendingRisk()
{
   bool allOk = true;
   double perTradeLimit = s_account * s_mtrade / 100.0;

   // First remove orders with missing/unreadable SL or excessive individual risk.
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;

      ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      bool buy = (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP ||
                  type == ORDER_TYPE_BUY_STOP_LIMIT);
      bool sell = (type == ORDER_TYPE_SELL_LIMIT || type == ORDER_TYPE_SELL_STOP ||
                   type == ORDER_TYPE_SELL_STOP_LIMIT);
      if(!buy && !sell) continue;

      double sl = OrderGetDouble(ORDER_SL);
      double volume = OrderGetDouble(ORDER_VOLUME_CURRENT);
      double entry = OrderGetDouble(ORDER_PRICE_OPEN);
      if(type == ORDER_TYPE_BUY_STOP_LIMIT || type == ORDER_TYPE_SELL_STOP_LIMIT)
      {
         double stopLimitPrice = OrderGetDouble(ORDER_PRICE_STOPLIMIT);
         if(stopLimitPrice > 0) entry = stopLimitPrice;
      }

      bool invalidRisk = (sl <= 0 || volume <= 0 || entry <= 0);
      double pnl = 0;
      if(!invalidRisk)
      {
         ENUM_ORDER_TYPE calcType = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
         if(!OrderCalcProfit(calcType, OrderGetString(ORDER_SYMBOL), volume, entry, sl, pnl))
            invalidRisk = true;
      }

      double risk = (pnl < 0) ? -pnl : 0;
      bool overSingle = (s_mtrade > 0 && (invalidRisk || risk > perTradeLimit + 0.01));
      bool unprotected = (s_floatEnabled && s_mfloat > 0 && invalidRisk);
      if(overSingle || unprotected)
      {
         bool sent = trade.OrderDelete(ticket);
         if(!TradeRequestSucceeded(sent))
         {
            SetProtectionFailure("حذف سفارش معلق پرریسک ناموفق بود");
            allOk = false;
         }
      }
   }

   // If total exposure is still over the floating-risk limit, cancel newest
   // pending orders first; open positions are handled by EnforceRisk below.
   if(!s_floatEnabled || s_mfloat <= 0) return allOk;
   double totalLimit = s_account * s_mfloat / 100.0;
   double openRisk = 0, pendingRisk = 0, pendingPnlAtSL = 0;
   int pendingNoSL = 0;
   CalcRisk();
   CalcPendingRisk(pendingRisk, pendingPnlAtSL, pendingNoSL);
   openRisk = c_totalRisk;

   int guard = 0;
   while((openRisk + pendingRisk > totalLimit + 0.01 || c_noSL + pendingNoSL > 0) &&
         OrdersTotal() > 0 && guard++ < 50)
   {
      ulong newestTicket = 0;
      datetime newestTime = 0;
      for(int i = 0; i < OrdersTotal(); i++)
      {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0) continue;
         ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         bool pending = (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_SELL_LIMIT ||
                         type == ORDER_TYPE_BUY_STOP || type == ORDER_TYPE_SELL_STOP ||
                         type == ORDER_TYPE_BUY_STOP_LIMIT || type == ORDER_TYPE_SELL_STOP_LIMIT);
         if(!pending) continue;
         datetime setup = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         if(newestTicket == 0 || setup >= newestTime)
         {
            newestTicket = ticket;
            newestTime = setup;
         }
      }
      if(newestTicket == 0) break;
      bool deleted = trade.OrderDelete(newestTicket);
      if(!TradeRequestSucceeded(deleted))
      {
         SetProtectionFailure("حذف سفارش معلق برای کاهش ریسک کل ناموفق بود");
         allOk = false;
         break;
      }

      CalcRisk();
      CalcPendingRisk(pendingRisk, pendingPnlAtSL, pendingNoSL);
      openRisk = c_totalRisk;
   }

   if(openRisk + pendingRisk > totalLimit + 0.01 || c_noSL + pendingNoSL > 0)
   {
      SetProtectionFailure("پس از تلاش برای حذف سفارش‌های معلق، ریسک کل هنوز از سقف مجاز بیشتر است");
      allOk = false;
   }
   return allOk;
}

bool EnforceRisk()
{
   if(!s_auto) return true;
   bool allOk = EnforcePendingRisk();
   //--- حداکثر ریسک هر معامله
   if(s_mtrade > 0)
   {
      double lim = s_account * s_mtrade / 100.0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t)) continue;
         if(PositionGetDouble(POSITION_SL) <= 0)
         {
            SetFillingFor(PositionGetString(POSITION_SYMBOL));
            bool sent = trade.PositionClose(t);
            if(!TradeRequestSucceeded(sent))
            {
               SetProtectionFailure("بستن پوزیشن بدون SL ناموفق بود");
               allOk = false;
            }
            else if(PositionSelectByTicket(t))
            {
               SetProtectionFailure("بستن کامل پوزیشن بدون SL هنوز انجام نشده است");
               allOk = false;
            }
            continue;
         }
         double pnl; double r = PosRisk(pnl);
         if(r < 0 || r > lim + 0.01)
         {
            SetFillingFor(PositionGetString(POSITION_SYMBOL));
            bool sent = trade.PositionClose(t);
            if(!TradeRequestSucceeded(sent))
            {
               SetProtectionFailure("بستن پوزیشن با ریسک بیش از حد ناموفق بود");
               allOk = false;
            }
            else if(PositionSelectByTicket(t))
            {
               double remainingPnl = 0;
               double remainingRisk = PosRisk(remainingPnl);
               if(remainingRisk < 0 || remainingRisk > lim + 0.01)
               {
                  SetProtectionFailure("پس از بستن جزئی، ریسک پوزیشن هنوز از سقف هر معامله بیشتر است");
                  allOk = false;
               }
            }
         }
      }
   }
   //--- حداکثر ریسک شناور کل (جدیدترین معامله‌ها اول بسته می‌شوند)
   if(s_floatEnabled && s_mfloat > 0)
   {
      CalcRisk();
      double lim = s_account * s_mfloat / 100.0;
      int guard = 0;
      while((c_totalRisk > lim + 0.01 || c_noSL > 0) && guard++ < 20)
      {
         ulong best = 0; datetime bt = 0;
         for(int i = 0; i < PositionsTotal(); i++)
         {
            ulong t = PositionGetTicket(i);
            if(t == 0 || !PositionSelectByTicket(t)) continue;
            double pnl; double r = PosRisk(pnl);
            datetime tm = (datetime)PositionGetInteger(POSITION_TIME);
            if((PositionGetDouble(POSITION_SL) <= 0 || r < 0 || r > 0) && tm >= bt)
            { best = t; bt = tm; }
         }
         if(best == 0)
         {
            SetProtectionFailure("ریسک شناور هنوز بالاست اما پوزیشن قابل‌بستن پیدا نشد");
            allOk = false;
            break;
         }
         if(PositionSelectByTicket(best)) SetFillingFor(PositionGetString(POSITION_SYMBOL));
         bool sent = trade.PositionClose(best);
         if(!TradeRequestSucceeded(sent))
         {
            SetProtectionFailure("بستن پوزیشن برای کاهش ریسک شناور ناموفق بود");
            allOk = false;
            break;
         }
         CalcRisk();
      }

      if(c_totalRisk > lim + 0.01 || c_noSL > 0)
      {
         SetProtectionFailure("پس از تلاش برای بستن معاملات، ریسک شناور هنوز از حد مجاز بیشتر است");
         allOk = false;
      }
   }
   if(allOk)
   {
      g_protectionIssue = "";
      if(g_protectionFailurePending)
      {
         g_protectionFailurePending = false;
         SaveState();
         GlobalVariablesFlush();
      }
   }
   return allOk;
}

//+------------------------------------------------------------------+
//| ابزارهای رسم (مختصات نسبت به گوشه بالا چپ پنل، قبل از مقیاس)      |
//+------------------------------------------------------------------+
void ClearUI(){ ObjectsDeleteAll(0, P); }

void BaseProps(string n, int rx, int ry)
{
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, g_px + S(rx));
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, g_py + S(ry + g_yoff));
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
}
void Rect(string id, int rx, int ry, int w, int h, color bg, color border)
{
   string n = P + id;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   BaseProps(n, rx, ry);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, border);
}
void Lbl(string id, string txt, int rx, int ry, color c, int sz, ENUM_ANCHOR_POINT a, bool bold = false)
{
   string n = P + id;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   BaseProps(n, rx, ry);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, a);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, SF(sz));
   ObjectSetString(0, n, OBJPROP_FONT, bold ? FONT_B : FONT);
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
}
void Btn(string id, string txt, int rx, int ry, int w, int h, color bg, string tip = "", color tc = clrWhite)
{
   string n = P + id;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   BaseProps(n, rx, ry);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetString(0, n, OBJPROP_FONT, FONT_B);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, SF(g_bfs));
   ObjectSetInteger(0, n, OBJPROP_COLOR, tc);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, Mix(bg, COL_BG, g_light ? 0.10 : 0.38));
   if(tip != "") ObjectSetString(0, n, OBJPROP_TOOLTIP, tip);
}
void EditBox(string id, string txt, int rx, int ry, int w, int h)
{
   string n = P + id;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
   BaseProps(n, rx, ry);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetString(0, n, OBJPROP_FONT, FONT);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, SF(9));
   ObjectSetInteger(0, n, OBJPROP_ALIGN, ALIGN_CENTER);
   ObjectSetInteger(0, n, OBJPROP_READONLY, false);
   ObjectSetInteger(0, n, OBJPROP_COLOR, COL_TXT);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, COL_FIELD);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, COL_CBORD);
}

color RatioColor(double r){ return r >= 0.9 ? cDown : (r >= s_warn / 100.0 ? cWarn : cUp); }

color Tint(color c){ return Mix(COL_BG, c, g_light ? 0.16 : 0.22); }

string HMS(long sec)
{
   if(sec < 0) sec = 0;
   return StringFormat("%02d:%02d:%02d", (int)(sec / 3600), (int)((sec % 3600) / 60), (int)(sec % 60));
}

//--- کارت متریک: نوار رنگی کنار، عنوان، مقدار، درصد، نوار پیشرفت با نشانگر هشدار
//    ratio < 0 یعنی قانون خاموش است
void Card(string id, int ry, string label, string value, string pct, double ratio, color c, bool tick)
{
   bool off = (ratio < 0);
   color cc = off ? COL_MUTED : c;
   Rect(id + "c", 12, ry, PW - 24, 48, COL_CARD, COL_CBORD);
   Rect(id + "h", 13, ry + 1, PW - 26, 1, Mix(cc, COL_CARD, 0.62), Mix(cc, COL_CARD, 0.62));
   Rect(id + "s", PW - 15, ry + 7, 3, 34, cc, cc);
   Lbl(id + "l", label, PW - 26, ry + 7, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   Lbl(id + "v", value, PW - 26, ry + 19, COL_TXT, 10, ANCHOR_RIGHT_UPPER, true);
   if(pct != "") Lbl(id + "p", pct, 24, ry + 7, cc, 12, ANCHOR_LEFT_UPPER, true);
   double r = off ? 0 : ratio;
   if(r < 0) r = 0;
   if(r > 1) r = 1;
   int bw = PW - 24 - 12 - 12 - 6;   // عرض ثابت نوار
   Rect(id + "bb", 24, ry + 38, bw, 4, COL_TRACK, COL_TRACK);
   Rect(id + "bf", 24, ry + 38, (int)MathMax(1, bw * r), 4, cc, cc);
   if(tick && !off)
      Rect(id + "tk", 24 + (int)(bw * s_warn / 100.0), ry + 34, 2, 11, COL_TICK, COL_TICK);
}
//--- کاشی کوچک: عنوان بالا، مقدار وسط
void Tile(string id, int rx, int ry, int w, int h, string label, string value, color c)
{
   Rect(id + "c", rx, ry, w, h, COL_CARD, COL_CBORD);
   Rect(id + "a", rx + w / 2 - 9, ry + 5, 18, 2, Mix(c, COL_CARD, 0.35), Mix(c, COL_CARD, 0.35));
   Lbl(id + "l", label, rx + w / 2, ry + 14, COL_MUTED, 8, ANCHOR_CENTER);
   Lbl(id + "v", value, rx + w / 2, ry + h - 13, c, 10, ANCHOR_CENTER, true);
}

//--- وضعیت کلی چالش
void GetStatus(string &st, color &sc, string &sh)
{
   bool dEn = s_daily > 0, tEn = s_max > 0;

   if(g_protectionIssue != "")
   {
      st = "اقدام حفاظتی ناموفق: " + g_protectionIssue;
      sh = "Protection Failed";
      sc = cDown;
      return;
   }
   if(g_fullClosePending)
   {
      st = "بستن کامل حساب هنوز تأیید نشده؛ پوزیشن‌ها و سفارش‌های باز را بررسی کن.";
      sh = "Protection Failed";
      sc = cDown;
      return;
   }
   switch(g_blocked)
   {
      case 1:  st = "نقض زیان روزانه - معامله مسدود"; sh = "نقض روزانه";    sc = cDown; return;
      case 2:  st = "نقض افت کل - چالش شکست خورد";    sh = "شکست";         sc = cDown; return;
      case 3:  st = "تبریک! چالش موفق شد";            sh = "موفق";         sc = cInfo; return;
      case 4:  st = "مهلت چالش تمام شد";              sh = "پایان مهلت";   sc = cDown; return;
   }
   if(!g_liveReady)
   {
      st = g_liveReason;
      sh = "Setup Required";
      sc = cWarn;
      return;
   }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      st = "اتصال به سرور معاملاتی برقرار نیست";
      sh = "Offline";
      sc = cWarn;
      return;
   }
   if(!CanSendLiveRequests())
   {
      st = "مجوز معامله برای ترمینال، اکسپرت یا حساب فعال نیست؛ فقط پایش انجام می‌شود";
      sh = "Monitor Only";
      sc = cWarn;
      return;
   }
   if(dEn && c_dailyLimit > 0 && c_dailyLoss / c_dailyLimit >= s_warn / 100.0)
   { st = "خطر - نزدیک حد زیان روزانه"; sh = "خطر"; sc = cWarn; return; }
   if(tEn && c_ddRatio >= s_warn / 100.0)
   { st = "خطر - نزدیک حد افت کل"; sh = "خطر"; sc = cWarn; return; }
   st = "فعال - مجاز به معامله"; sh = "فعال"; sc = cUp;
}

//--- قاب پنل: پس‌زمینه، هدر دوخطی، خط وضعیت، دکمه‌های مینیمایز و اندازه
void DrawFrame(int H, string title)
{
   string st, sh; color sc;
   g_yoff = 0; g_panelH = H;
   GetStatus(st, sc, sh);
   Rect("bg", 0, 0, PW, H, COL_BG, COL_BORDER);
   Rect("in", 1, 1, PW - 2, H - 2, COL_BG, COL_HAIR);
   Rect("hd", 1, 1, PW - 2, HDR_H - 4, COL_HDR, COL_HDR);
   Rect("acc", 1, HDR_H - 3, PW - 2, 1, Mix(sc, COL_BG, 0.45), Mix(sc, COL_BG, 0.45));
   Rect("acc2", 1, HDR_H - 3, 76, 2, sc, sc);
   //--- نام اکسپرت + نقطه وضعیت (سبز = فعال، نارنجی = خطر، قرمز = نقض)
   Lbl("title", "PropFirmGuard", 14, 7, COL_TXT, 11, ANCHOR_LEFT_UPPER, true);
   Lbl("sub", "R I S K   T E R M I N A L", 15, 24, COL_MUTED, 7, ANCHOR_LEFT_UPPER);
   Lbl("mode", g_accountMode, PW >= 300 ? 214 : 157, 12, g_realAccount ? cWarn : cInfo, 8, ANCHOR_LEFT_UPPER, true);
   int dx = 14 + 118;
   int pillW = (PW >= 300 ? 76 : 22);
   Rect("dotbg", dx, 9, pillW, 19, Tint(sc), Mix(sc, COL_BG, 0.45));
   ObjectSetString(0, P + "dotbg", OBJPROP_TOOLTIP, st);
   Lbl("dot", "l", dx + 11, 18, sc, 10, ANCHOR_CENTER);
   if(PW >= 300)
   {
      string pillTxt = sh;
      if(sh == "Protection Failed") pillTxt = "Protection";
      else if(sh == "Setup Required") pillTxt = "Setup";
      else if(sh == "Monitor Only") pillTxt = "Monitor";
      Lbl("pill", pillTxt, dx + 20, 12, sc, 8, ANCHOR_LEFT_UPPER, true);
   }
   ObjectSetString(0, P + "dot", OBJPROP_FONT, "Wingdings");   // حرف l در Wingdings یک دایره است
   //--- دکمه‌های سمت راست: اندازه، مینیمایز، بستن
   Btn("btn_scale", "Aa", PW - 94, 8, 26, 22, COL_CARD2, "Panel size", COL_MUTED);
   Btn("btn_min",   g_min ? "+" : "—", PW - 64, 8, 26, 22, COL_CARD2, g_min ? "Expand" : "Minimize", COL_MUTED);
   Btn("btn_close", "×", PW - 34, 8, 26, 22, COL_CARD2, "Close (remove EA)", COL_MUTED);
}

//--- تب‌های اصلی: معامله / وضعیت پراپ / تنظیمات
void MainTabs()
{
   int tw = (PW - 24 - 8) / 3;
   string lb[3];
   lb[0] = "Trade"; lb[1] = "Prop"; lb[2] = "Settings";
   int sfs = g_bfs;
   if(PW < 300) g_bfs = 8;
   int pg[3]    = {2, 0, 1};
   Rect("mtbg", 12, HDR_H + 4, PW - 24, 24, COL_CARD2, COL_CBORD);
   for(int t = 0; t < 3; t++)
   {
      int rx = 12 + t * (tw + 4);
      bool on = (g_page == pg[t]);
      color tabBg = on ? Mix(COL_ACCENT, COL_BG, g_light ? 0.86 : 0.78) : COL_CARD2;
      Btn("mt" + IntegerToString(t), lb[t], rx, HDR_H + 4, tw, 24, tabBg, "", on ? COL_TXT : COL_MUTED);
      if(on) Rect("ul" + IntegerToString(t), rx + 12, HDR_H + 4 + 21, tw - 24, 2, COL_ACCENT, COL_ACCENT);
   }
   g_bfs = sfs;
}

int TabItems(int tab, int &it[])
{
   // 0..9 = ردیف عددی، 100+b = کلید روشن/خاموش
   int n = 0;
   if(tab == 0){ int a[] = {0,1,2,3,4,5}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   else if(tab == 1){ int a[] = {8,9,7}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   else if(tab == 2){ int a[] = {102,103,104}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   else if(tab == 3){ int a[] = {106,107}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   else { int a[] = {108,10,11,12,13,14,109}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   return n;
}

//--- کارت‌های انتخاب تم (پیش‌نمایش رنگ چارت و کندل‌ها)
void DrawThemeCards(int y0)
{
   int tw = (PW - 24 - 8) / 2;
   int  WT[6] = {8,12,6,14,8,4};
   int  WH[6] = {26,24,26,22,26,24};
   int  BT[6] = {14,18,10,20,12,8};
   int  BH[6] = {14,12,14,10,16,12};
   bool UPF[6] = {true,false,true,false,true,true};
   for(int t = 0; t < 6; t++)
   {
      int col = t % 2, row = t / 2;
      int rx = 12 + (1 - col) * (tw + 8);
      int ry = y0 + row * 64;
      string id = "th" + IntegerToString(t);
      bool on = (t == g_theme);
      color bg = TH_BG[t], fg = TH_FG[t];
      if(on) Rect(id + "_a", rx - 2, ry - 2, tw + 4, 60, COL_ACCENT, COL_ACCENT);
      Rect(id, rx, ry, tw, 56, bg, on ? COL_ACCENT : Mix(bg, fg, 0.28));
      for(int i = 0; i < 6; i++)
      {
         color cc = UPF[i] ? TH_UP[t] : TH_DN[t];
         int cx = rx + 12 + i * 13;
         Rect(id + "_w" + IntegerToString(i), cx + 2, ry + WT[i], 1, WH[i], cc, cc);
         Rect(id + "_c" + IntegerToString(i), cx, ry + BT[i], 5, BH[i], cc, cc);
      }
      Lbl(id + "_n", THN[t], rx + tw - 8, ry + 38, fg, 9, ANCHOR_RIGHT_UPPER, true);
      if(on) Lbl(id + "_b", "فعال", rx + 8, ry + 41, TH_UP[t], 8, ANCHOR_LEFT_UPPER, true);
   }
}

void DrawSettings()
{
   ClearUI();
   PW = PWM; g_bfs = 9;
   int rowH = 32;
   int H = g_min ? HDR_H : HDR_H + MT + 8 + 30 + 8 + 10 * rowH + 8 + 34 + 12;
   DrawFrame(H, "تنظیمات قوانین چالش");
   if(g_min){ ChartRedraw(); return; }
   MainTabs();
   g_yoff = MT;

   //--- تب‌ها
   int y = HDR_H + 8;
   int tw = (PW - 24 - 16) / 5;
   for(int t = 0; t < 5; t++)
   {
      int rx = 12 + (4 - t) * (tw + 4);
      Btn("btn_tab" + IntegerToString(t), TABLBL[t], rx, y, tw, 30, t == g_tab ? Mix(COL_ACCENT, COL_BG, g_light ? 0.86 : 0.78) : COL_BTN2, "", t == g_tab ? COL_TXT : COL_MUTED);
   }
   y += 38;
   if(g_tab == 3){ DrawThemeCards(y); y += 3 * 64; }

   //--- ردیف‌های تب فعال
   int it[10];
   int n = TabItems(g_tab, it);
   for(int r = 0; r < n; r++)
   {
      color rc = (r % 2 == 0) ? COL_CARD : COL_CARD2;
      Rect("row" + IntegerToString(r), 12, y, PW - 24, rowH - 2, rc, COL_CBORD);
      int code = it[r];
      if(code < 100)
      {
         Lbl("sl" + IntegerToString(r), NLBL[code], PW - 22, y + 8, COL_MUTED, 9, ANCHOR_RIGHT_UPPER);
         EditBox("e_" + NKEY[code], Fmt(NumGet(code)), 22, y + 3, 100, rowH - 8);
      }
      else
      {
         int b = code - 100;
         Lbl("sl" + IntegerToString(r), BLBL[b], PW - 22, y + 8, COL_MUTED, 9, ANCHOR_RIGHT_UPPER);
         bool on = BoolGet(b);
         Btn("t_" + BKEY[b], on ? "فعال" : "غیرفعال", 22, y + 3, 100, rowH - 8, on ? cOn : cOff);
      }
      y += rowH;
   }
   if(g_tab == 0)
   {
      Lbl("n1", "Max Drawdown: " + (s_trailing ? "Trailing" : "Fixed") +
           "  |  Daily Loss Basis: " + (s_higher ? "Higher Equity/Balance" : "Balance"),
           PW - 22, y + 6, COL_TXT, 8, ANCHOR_RIGHT_UPPER, true);
      Lbl("n2", "Daily reset: " + StringFormat("%02d:00", s_reset) + " server time (از ورودی اکسپرت)", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n3", "Start Date و Daily reset فقط از ورودی‌های اکسپرت تعیین می‌شوند.", PW - 22, y + 42, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }
   if(g_tab == 1)
   {
      Lbl("n1", "ریسک هر معامله = زیان تا حد ضرر، از قیمت ورود", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "ریسک شناور = جمع ریسک همه معاملات باز دارای SL", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n3", "مقدار 0 یعنی آن قانون خاموش است", PW - 22, y + 42, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }
   if(g_tab == 2)
      Lbl("n1", "بستن خودکار: پس از نقض، تمام پوزیشن‌ها و سفارش‌های معلق حساب در همه نمادها بسته/حذف می‌شوند", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   if(g_tab == 3)
      Lbl("n1", "تم روی خود چارت اعمال می‌شود. پیش‌فرض متاتریدر رنگ‌های اولیه را برمی‌گرداند.", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   if(g_tab == 4)
   {
      Lbl("n1", "حجم از روی فاصله ورود تا SL و ارزش واقعی پوینت محاسبه می‌شود", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "برای چالش قبلی، بالانس و تاریخ شروع را در ورودی‌های اکسپرت وارد کن.", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n3", "در حالت Trailing، بالاترین Equity قبلی نیز باید وارد شود؛ بدون آن Live فعال نمی‌شود.", PW - 22, y + 42, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }

   int by = HDR_H + 8 + 38 + 10 * rowH + 8;
   Btn("btn_back", "بازگشت به پنل", 194, by, 174, 34, COL_BTN);
   Btn("btn_def",  "بازنشانی تنظیمات", 12, by, 174, 34, COL_BTN2, "", COL_TXT);
   g_yoff = 0;
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| پنل اصلی                                                         |
//+------------------------------------------------------------------+
//--- کارت فشرده داشبورد وضعیت پراپ
void CompactStatusCard(string id, int x, int y, int w, int h,
                       string label, string value, string pct,
                       double ratio, color accent, bool enabled)
{
   color cc = enabled ? accent : COL_MUTED;
   Rect(id+"c", x, y, w, h, COL_CARD, COL_CBORD);
   Rect(id+"h", x+1, y+1, w-2, 1, Mix(cc, COL_CARD, 0.62), Mix(cc, COL_CARD, 0.62));
   Rect(id+"a", x, y+9, 3, h-18, cc, cc);
   Lbl(id+"l", label, x+w-10, y+8, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   Lbl(id+"v", value, x+w-10, y+24, COL_TXT, 10, ANCHOR_RIGHT_UPPER, true);
   if(pct != "") Lbl(id+"p", pct, x+10, y+8, cc, 11, ANCHOR_LEFT_UPPER, true);
   int bw=w-20;
   Rect(id+"bb",x+10,y+h-11,bw,4,COL_TRACK,COL_TRACK);
   double rr=enabled ? MathMax(0.0,MathMin(1.0,ratio)) : 0.0;
   if(enabled && rr>0) Rect(id+"bf",x+10,y+h-11,(int)MathMax(1,bw*rr),4,cc,cc);
}

void DrawStatus()
{
   PW = PWM; g_bfs = 9;
   bool dEn = s_daily > 0, tEn = s_max > 0;
   double riskLimit = (s_floatEnabled && s_mfloat > 0) ? s_account * s_mfloat / 100.0 : 0;
   double pendingRisk = 0, pendingPnlAtSL = 0;
   int pendingNoSL = 0;
   CalcPendingRisk(pendingRisk, pendingPnlAtSL, pendingNoSL);
   double managedRisk = c_totalRisk + pendingRisk;
   int managedNoSL = c_noSL + pendingNoSL;
   int H = g_min ? HDR_H : 356;
   DrawFrame(H, "شبیه‌ساز قوانین پراپ فرم");
   if(g_min){ ChartRedraw(); return; }
   MainTabs(); g_yoff = 0;

   string st, sh; color sc; GetStatus(st, sc, sh);
   double pl = c_eq - s_account, plPct = s_account > 0 ? pl / s_account * 100.0 : 0;
   color plc = pl >= 0 ? cUp : cDown;
   string plText = g_liveReady ? ((pl>=0?"+":"")+Money(pl,2)+" "+c_cur) : "—";
   string pctText = g_liveReady ? ((pl>=0?"+":"")+DoubleToString(plPct,2)+"%") : "—";

   // خلاصه چالش: وضعیت و سود/زیان در یک نوار کوتاه
   Rect("hero",12,80,PW-24,42,Mix(COL_CARD, sc, g_light ? 0.10 : 0.14),Mix(sc, COL_CBORD, 0.55));
   Rect("heroh",13,81,PW-26,1,Mix(sc, COL_CARD, 0.45),Mix(sc, COL_CARD, 0.45));
   Rect("heros",PW-15,87,3,28,sc,sc);
   Lbl("h_l1","وضعیت",PW-27,86,COL_MUTED,8,ANCHOR_RIGHT_UPPER);
   Lbl("h_v1",sh,PW-27,101,sc,9,ANCHOR_RIGHT_UPPER,true);
   Lbl("h_l2","سود/زیان",24,86,COL_MUTED,8,ANCHOR_LEFT_UPPER);
   Lbl("h_v2",plText,24,99,plc,11,ANCHOR_LEFT_UPPER,true);
   Lbl("h_p2",pctText,125,99,COL_MUTED,8,ANCHOR_LEFT_UPPER);

   // Do not display provisional challenge metrics as if the imported baseline were verified.
   if(!g_liveReady)
   {
      Rect("setup_box",12,130,PW-24,180,COL_CARD,COL_CBORD);
      Lbl("setup_title","تنظیم اولیه حساب Live",PW-28,145,COL_TXT,10,ANCHOR_RIGHT_UPPER,true);
      Lbl("setup_reason",g_liveReason,PW-28,170,COL_WARN,8,ANCHOR_RIGHT_UPPER);
      int sy=195;
      bool startSetupValid = (g_startBalance > 0 &&
         (g_manualFreshStart ||
          (InpLiveStartBalance > 0 && InpLiveStartDate > 0 && InpLiveStartDate <= TimeCurrent())));
      bool peakSetupValid = (!s_trailing ||
         (g_peakVerified && (g_manualFreshStart || InpLivePeakEquity > 0)));
      bool dailySetupValid = (!g_dailyReferenceMustChange && g_dayRefVerified &&
         g_dayKey == DayStart(TimeCurrent()));
      if(!startSetupValid)
      {
         Lbl("setup_start","برای چالش قبلی: Start Balance و Start Date را در ورودی‌های اکسپرت وارد کن.",PW-28,sy,COL_MUTED,8,ANCHOR_RIGHT_UPPER);
         sy+=22;
      }
      if(!peakSetupValid)
      {
         string peakHelp = g_manualFreshStart
            ? "Peak ذخیره‌شده پیدا نشد؛ حساب را خالی کن و چالش را دوباره شروع کن."
            : "برای Trailing، Peak Equity تاریخی را در ورودی‌های اکسپرت وارد کن.";
         Lbl("setup_peak",peakHelp,PW-28,sy,COL_MUTED,8,ANCHOR_RIGHT_UPPER);
         sy+=22;
      }
      if(!dailySetupValid)
      {
         string refLabel = s_higher ? "Daily Max Balance/Equity" : "Daily Reference Balance";
         Lbl("setup_daily",refLabel+" روز جاری و تاریخ آن را در ورودی‌های اکسپرت وارد کن.",PW-28,sy,COL_MUTED,8,ANCHOR_RIGHT_UPPER);
      }
      Btn("btn_reset","شروع چالش تازه از بالانس فعلی",12,320,PW-24,28,COL_BTN2,"این دکمه چالش جدیدی از همین لحظه ایجاد می‌کند.",COL_TXT);
      g_yoff=0; ChartRedraw(); return;
   }

   int gap=8, cw=(PW-24-gap)/2, xR=12+cw+gap;
   double dRatio=dEn && c_dailyLimit>0 ? c_dailyLoss/c_dailyLimit : 0;
   double tRatio=tEn ? c_ddRatio : 0;
   CompactStatusCard("cd",12,130,cw,62,"Daily Drawdown",
      dEn ? Money(c_dailyLoss,2)+" / "+Money(c_dailyLimit,2)+" "+c_cur : "بدون محدودیت",
      dEn ? DoubleToString(dRatio*100,0)+"%" : "OFF",
      dRatio,dEn?RatioColor(dRatio):COL_MUTED,dEn);
   CompactStatusCard("ct",xR,130,cw,62,"Max Drawdown"+string(s_trailing?" (Trailing)":" (Fixed)"),
      tEn ? Money(c_ddUsed,2)+" / "+Money(c_ddLimit,2)+" "+c_cur : "بدون محدودیت",
      tEn ? DoubleToString(c_ddRatio*100,0)+"%" : "OFF",
      tRatio,tEn?RatioColor(tRatio):COL_MUTED,tEn);

   double pr=c_target>0?MathMax(0.0,c_pRatio):0;
   CompactStatusCard("cp",12,200,cw,62,"Target",
      c_target>0?Money(MathMax(0.0,c_profit),2)+" / "+Money(c_target,2)+" "+c_cur:Money(c_profit,2)+" "+c_cur,
      c_target>0?DoubleToString(pr*100,0)+"%":"بدون تارگت",
      pr,cTgt,c_target>0);

   double rRatio=0;
   if(riskLimit>0) rRatio=managedRisk/riskLimit;
   else if(s_floatEnabled && dEn && c_dailyLeft>0) rRatio=managedRisk/c_dailyLeft;
   else if(s_floatEnabled && dEn) rRatio=1;
   string rtxt=!s_floatEnabled?"غیرفعال":
      (Money(managedRisk,2)+" "+c_cur+(riskLimit>0?" / "+Money(riskLimit,2)+" "+c_cur:
      " ("+DoubleToString(managedRisk/MathMax(s_account,1.0)*100.0,2)+"%)"));
   if(s_floatEnabled && managedNoSL>0) rtxt+=" | بدون SL: "+IntegerToString(managedNoSL);
   CompactStatusCard("cr",xR,200,cw,62,"ریسک باز + معلق",rtxt,
      s_floatEnabled?"فعال":"خاموش",rRatio,
      s_floatEnabled?(managedNoSL>0?cWarn:RatioColor(rRatio)):COL_MUTED,s_floatEnabled);
   Btn("float_toggle",s_floatEnabled?"روشن":"خاموش",xR+cw-67,237,56,18,
       s_floatEnabled?cOn:cOff,"فعال/غیرفعال کردن قانون ریسک شناور",COL_TXT);

   // آمار کلیدی در دو ردیف کوتاه
   int tw=(PW-24-12)/4;
   Tile("d1",12+3*(tw+4),272,tw,40,"روز معاملاتی",IntegerToString(c_tdays)+"/"+IntegerToString((int)s_mindays),c_tdays>=(int)s_mindays?cUp:COL_TXT);
   Tile("d2",12+2*(tw+4),272,tw,40,"روز سپری‌شده",IntegerToString(c_elapsed),(s_maxdays>0&&c_elapsed>=(int)s_maxdays-3)?cWarn:COL_TXT);
   Tile("d3",12+(tw+4),272,tw,40,"ریست روز",HMS((long)(g_dayKey+86400-TimeCurrent())),COL_MUTED);
   Tile("d4",12,272,tw,40,"مانده امروز",dEn?c_cur+" "+Money(MathMax(0.0,c_dailyLeft),0):"بدون حد",(dEn&&c_dailyLeft<=0)?cDown:COL_TXT);
   Btn("btn_reset","شروع چالش جدید",12,320,PW-24,28,COL_BTN2,"",COL_TXT);
   g_yoff=0; ChartRedraw();
}
//+------------------------------------------------------------------+
//| محاسبه، بررسی قوانین، رسم                                        |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| مدیریت سرمایه: پلن معامله روی چارت، سایز بر اساس ریسک، مدیریت پوزیشن
//+------------------------------------------------------------------+
void Msg(string t){ g_msg = t; g_msgT = TimeLocal(); }

int LotDigits()
{
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) return 2;
   for(int digits = 0; digits <= 8; digits++)
      if(MathAbs(st - NormalizeDouble(st, digits)) <= 1e-10) return digits;
   return 8;
}

double NormLots(double lots)
{
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(st <= 0) st = 0.01;
   lots = MathFloor(lots / st + 1e-9) * st;
   if(lots < mn - 1e-12) return 0;
   if(lots > mx) lots = mx;
   return NormalizeDouble(lots, LotDigits());
}

double GetATRForSymbol(string sym)
{
   bool temporary = (sym != _Symbol);
   int handle = temporary ? iATR(sym, _Period, 14) : g_atr;
   double value = 0;
   if(handle != INVALID_HANDLE)
   {
      double buffer[1];
      if(CopyBuffer(handle, 0, 1, 1, buffer) == 1) value = buffer[0];
      if(temporary) IndicatorRelease(handle);
   }
   if(value <= 0) value = SymbolInfoDouble(sym, SYMBOL_BID) * 0.003;
   return value;
}
double GetATR(){ return GetATRForSymbol(_Symbol); }

double MinStopDist(string sym)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double lv = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   return (MathMax(lv, 2.0) + 1.0) * pt;
}

ENUM_ORDER_TYPE_FILLING GetFillingFor(string sym)
{
   long fm = SymbolInfoInteger(sym, SYMBOL_FILLING_MODE);
   if((fm & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   if((fm & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
}

void SetFillingFor(string sym)
{
   trade.SetTypeFilling(GetFillingFor(sym));
}

//--- بررسی قوانین پراپ برای یک ریسک جدید (رشته خالی = مشکلی نیست)
string RuleCheck(double risk)
{
   if(!g_liveReady) return "ابتدا اطلاعات شروع چالش Live را تکمیل و اکسپرت را دوباره راه‌اندازی کن.";
   if(!CanSendLiveRequests()) return "اتصال یا مجوز ارسال سفارش برقرار نیست.";
   if(g_blocked != 0 && !(g_blocked == 3 && !s_stop)) return "معامله مسدود است";
   if(s_mtrade > 0 && risk > s_account * s_mtrade / 100.0 + 0.01) return "ریسک بیشتر از حد هر معامله";

   double pendingRisk = 0, pendingPnlAtSL = 0;
   int pendingNoSL = 0;
   CalcPendingRisk(pendingRisk, pendingPnlAtSL, pendingNoSL);

   if(((s_floatEnabled && s_mfloat > 0) || s_mtrade > 0) && (c_noSL + pendingNoSL) > 0)
      return "برای تمام معاملات و سفارش‌های معلق حد ضرر تعیین کن؛ ریسک بدون SL قابل محاسبه نیست";
   if(s_floatEnabled && s_mfloat > 0 &&
      c_totalRisk + pendingRisk + risk > s_account * s_mfloat / 100.0 + 0.01)
      return "مجموع ریسک معاملات و سفارش‌های معلق از حد مجاز می‌گذرد";
   if(s_daily > 0)
   {
      double worst = g_dayRef - (c_bal + c_slPnl + pendingPnlAtSL - risk);
      if(worst >= c_dailyLimit) return "با خوردن SL حد روزانه نقض می‌شود";
   }
   if(s_max > 0)
   {
      double worstEq = c_bal + c_slPnl + pendingPnlAtSL - risk;
      if(worstEq <= c_floor) return "با خوردن SL حد افت کل نقض می‌شود";
   }
   return "";
}

//--- محاسبه حجم، ریسک و سود پلن
void PlanCalc()
{
   g_pl_bad = ""; g_pl_rule = "";
   ENUM_ORDER_TYPE ot = g_pl_dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double p1 = 0, p2 = 0;
   bool ok1 = OrderCalcProfit(ot, _Symbol, 1.0, g_pl_entry, g_pl_sl, p1);
   bool ok2 = OrderCalcProfit(ot, _Symbol, 1.0, g_pl_entry, g_pl_tp, p2);
   g_pl_loss1 = ok1 ? -p1 : 0;
   g_pl_prof1 = ok2 ? p2 : 0;
   g_pl_base  = s_rbase ? s_account : AccountInfoDouble(ACCOUNT_BALANCE);
   double dist = MathAbs(g_pl_entry - g_pl_sl), tdist = MathAbs(g_pl_tp - g_pl_entry);
   g_pl_rr    = dist > 0 ? tdist / dist : 0;
   g_pl_ptsSL = dist / _Point;
   g_pl_ptsTP = tdist / _Point;
   g_pl_lots = 0; g_pl_risk = 0; g_pl_profit = 0;
   if(g_pl_loss1 <= 0){ g_pl_bad = "SL نامعتبر است"; return; }
   if(!ok2 || g_pl_prof1 <= 0){ g_pl_bad = "TP نامعتبر است"; return; }
   if(s_rmode) g_pl_lots = NormLots(g_pl_base * s_riskpct / 100.0 / g_pl_loss1);
   else        g_pl_lots = NormLots(s_lot);
   if(g_pl_lots <= 0){ g_pl_bad = "ریسک برای حداقل حجم کافی نیست"; return; }
   g_pl_risk   = g_pl_lots * g_pl_loss1;
   g_pl_profit = g_pl_lots * g_pl_prof1;
   g_pl_rule   = RuleCheck(g_pl_risk);
}

//--- ساخت آبجکت‌های پلن روی چارت
void PObjBase(string n)
{
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
}
void PlanCreateObjects()
{
   string n;
   n = PL + "zt"; ObjectCreate(0, n, OBJ_RECTANGLE, 0, g_pl_t1, g_pl_entry, g_pl_t2, g_pl_tp);
   PObjBase(n); ObjectSetInteger(0, n, OBJPROP_FILL, true); ObjectSetInteger(0, n, OBJPROP_BACK, true);
   n = PL + "zs"; ObjectCreate(0, n, OBJ_RECTANGLE, 0, g_pl_t1, g_pl_entry, g_pl_t2, g_pl_sl);
   PObjBase(n); ObjectSetInteger(0, n, OBJPROP_FILL, true); ObjectSetInteger(0, n, OBJPROP_BACK, true);
   string hl[3] = {"ht", "hs", "he"};
   double hp[3];
   hp[0] = g_pl_tp; hp[1] = g_pl_sl; hp[2] = g_pl_entry;
   for(int i = 0; i < 3; i++)
   {
      n = PL + hl[i];
      ObjectCreate(0, n, OBJ_HLINE, 0, 0, hp[i]);
      PObjBase(n);
      ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, n, OBJPROP_STYLE, i == 2 ? STYLE_DASH : STYLE_SOLID);
   }
   string ed[3] = {"bt", "bs", "be"};
   for(int i = 0; i < 3; i++)
   {
      n = PL + ed[i];
      ObjectCreate(0, n, OBJ_EDIT, 0, 0, 0);
      PObjBase(n);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_READONLY, true);
      ObjectSetString(0, n, OBJPROP_FONT, FONT);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
      ObjectSetInteger(0, n, OBJPROP_ALIGN, ALIGN_LEFT);
   }
   string bt[2] = {"bset", "bcan"};
   for(int i = 0; i < 2; i++)
   {
      n = PL + bt[i];
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
      PObjBase(n);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetString(0, n, OBJPROP_FONT, FONT_B);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   }
   for(int i = 0; i < 2; i++)
   {
      n = PL + "rr" + IntegerToString(i + 1);
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
      PObjBase(n);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_ANCHOR, ANCHOR_RIGHT_UPPER);
      ObjectSetString(0, n, OBJPROP_FONT, FONT_B);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 10);
   }
   string vr[2] = {"vt", "vs"};
   for(int i = 0; i < 2; i++)
   {
      n = PL + vr[i];
      ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      PObjBase(n);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   }
}

void PxRect(string id, int x, int y, int w, int h)
{
   string n = PL + id;
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
}
void PxBar(string id, string txt, color tc, color bgc, color brd)
{
   string n = PL + id;
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_COLOR, tc);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bgc);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, brd);
}
int TextW(string s){ return (int)(StringLen(s) * 6.6) + 18; }

//--- چیدمان پلن: خطوط و باکس‌ها با زمان/قیمت، نوارها و دکمه‌ها با پیکسل
void PlanLayout()
{
   if(!g_pl_on) return;
   color bg = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   color up = (color)ChartGetInteger(0, CHART_COLOR_CANDLE_BULL);
   color dn = (color)ChartGetInteger(0, CHART_COLOR_CANDLE_BEAR);
   bool lb = Lum(bg) > 140;
   color fg = lb ? clrBlack : clrWhite;

   //--- باکس‌ها و خطوط
   string z[2] = {"zt", "zs"};
   double zp[2];
   zp[0] = g_pl_tp; zp[1] = g_pl_sl;
   for(int i = 0; i < 2; i++)
   {
      string n = PL + z[i];
      ObjectSetInteger(0, n, OBJPROP_TIME, 0, g_pl_t1);
      ObjectSetInteger(0, n, OBJPROP_TIME, 1, g_pl_t2);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 0, g_pl_entry);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 1, zp[i]);
      color zc = Mix(bg, i == 0 ? up : dn, lb ? 0.22 : 0.30);
      ObjectSetInteger(0, n, OBJPROP_COLOR, zc);
   }
   ObjectSetDouble(0, PL + "ht", OBJPROP_PRICE, g_pl_tp);
   ObjectSetDouble(0, PL + "hs", OBJPROP_PRICE, g_pl_sl);
   ObjectSetDouble(0, PL + "he", OBJPROP_PRICE, g_pl_entry);
   ObjectSetInteger(0, PL + "ht", OBJPROP_COLOR, up);
   ObjectSetInteger(0, PL + "hs", OBJPROP_COLOR, dn);
   ObjectSetInteger(0, PL + "he", OBJPROP_COLOR, Mix(bg, fg, 0.65));

   //--- سطوح پاداش پویا: از 1R تا آخرین سطح کامل قبل از تارگت کاربر
   double dist = MathAbs(g_pl_entry - g_pl_sl);
   int maxLevels = (int)MathFloor(g_pl_rr + 0.000001);
   if(maxLevels < 0) maxLevels = 0;
   for(int k = 1; k <= maxLevels; k++)
   {
      string lid = PL + "l" + IntegerToString(k), xid = PL + "x" + IntegerToString(k);
      if(dist > 0 && g_pl_lots > 0)
      {
         double pr = NormalizeDouble(g_pl_dir > 0 ? g_pl_entry + k * dist : g_pl_entry - k * dist, _Digits);
         if(ObjectFind(0, lid) < 0)
         {
            ObjectCreate(0, lid, OBJ_TREND, 0, g_pl_t1, pr, g_pl_t2, pr);
            PObjBase(lid);
            ObjectSetInteger(0, lid, OBJPROP_RAY_RIGHT, false);
            ObjectSetInteger(0, lid, OBJPROP_STYLE, STYLE_DASH);
            ObjectSetInteger(0, lid, OBJPROP_WIDTH, 1);
         }
         if(ObjectFind(0, xid) < 0)
         {
            ObjectCreate(0, xid, OBJ_TEXT, 0, g_pl_t1, pr);
            PObjBase(xid);
            ObjectSetString(0, xid, OBJPROP_FONT, FONT);
            ObjectSetInteger(0, xid, OBJPROP_FONTSIZE, 9);
            ObjectSetInteger(0, xid, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
         }
         ObjectSetInteger(0, lid, OBJPROP_TIME, 0, g_pl_t1);
         ObjectSetInteger(0, lid, OBJPROP_TIME, 1, g_pl_t2);
         ObjectSetDouble(0, lid, OBJPROP_PRICE, 0, pr);
         ObjectSetDouble(0, lid, OBJPROP_PRICE, 1, pr);
         color lc = Mix(bg, fg, 0.45);
         ObjectSetInteger(0, lid, OBJPROP_COLOR, lc);
         ObjectSetInteger(0, xid, OBJPROP_COLOR, lc);
         ObjectSetInteger(0, xid, OBJPROP_TIME, 0, g_pl_t1 + PeriodSeconds());
         ObjectSetDouble(0, xid, OBJPROP_PRICE, 0, pr);
         ObjectSetString(0, xid, OBJPROP_TEXT, StringFormat("TP%d  %dR  +%.2f %s", k, k, g_pl_risk * k, c_cur));
      }
   }

   // پاک‌کردن سطوح اضافه وقتی کاربر تارگت را به R پایین‌تری می‌کشد
   int objTotal = ObjectsTotal(0, 0, -1);
   for(int oi = objTotal - 1; oi >= 0; oi--)
   {
      string oname = ObjectName(0, oi, 0, -1);
      bool isLevel = (StringFind(oname, PL + "l") == 0 || StringFind(oname, PL + "x") == 0);
      if(!isLevel) continue;
      string suffix = StringSubstr(oname, StringLen(PL) + 1);
      int level = (int)StringToInteger(suffix);
      if(level > maxLevels) ObjectDelete(0, oname);
   }

   //--- موقعیت پیکسلی
   int xl, xr, yE, yT, yS, tmp;
   if(!ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_entry, xl, yE)) return;
   ChartTimePriceToXY(0, 0, g_pl_t2, g_pl_entry, xr, tmp);
   ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_tp, tmp, yT);
   ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_sl, tmp, yS);
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int bx = MathMax(xl + 4, 6);
   int BH = 20;

   //--- متن‌ها
   double bse = g_pl_base > 0 ? g_pl_base : 1.0;
   string side = g_pl_dir > 0 ? "Buy" : "Sell";
   if(g_pl_pend)
   {
      double ref = g_pl_dir > 0 ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(g_pl_dir > 0) side = (g_pl_entry < ref) ? "Buy Limit" : "Buy Stop";
      else             side = (g_pl_entry > ref) ? "Sell Limit" : "Sell Stop";
   }
   string tTP = StringFormat("TP %s | +%.2f %s | +%.2f %% | %.0f pts | %.2fR",
                             DoubleToString(g_pl_tp, _Digits), g_pl_profit, c_cur, g_pl_profit / bse * 100.0, g_pl_ptsTP, g_pl_rr);
   string tSL = StringFormat("SL %s | -%.2f %s | -%.2f %% | %.0f pts | -1R",
                             DoubleToString(g_pl_sl, _Digits), g_pl_risk, c_cur, g_pl_risk / bse * 100.0, g_pl_ptsSL);
   string tEN = StringFormat("%s %s | Risk %.2f %s (%.2f %%)", side, DoubleToString(g_pl_lots, LotDigits()), g_pl_risk, c_cur, g_pl_risk / bse * 100.0);
   string vio = g_pl_bad != "" ? g_pl_bad : g_pl_rule;
   if(vio != "") tEN += "  |  " + vio;

   //--- نوار TP و SL بیرون از باکس
   int wT = TextW(tTP), wS = TextW(tSL), wE = TextW(tEN);
   int yTb = (yT < yE) ? yT - BH : yT;
   int ySb = (yS < yE) ? yS - BH : yS;
   PxRect("bt", bx, yTb, wT, BH);
   PxRect("bs", bx, ySb, wS, BH);
   color tcU = Lum(up) > 170 ? clrBlack : clrWhite;
   color tcD = Lum(dn) > 170 ? clrBlack : clrWhite;
   PxBar("bt", tTP, tcU, up, up);
   PxBar("bs", tSL, tcD, dn, dn);

   //--- نوار ورود و دکمه‌ها
   color ebg = Mix(bg, fg, 0.14);
   color etx = vio != "" ? dn : fg;
   if(vio != "" && lb) etx = C'180,30,30';
   PxRect("be", bx, yE - BH / 2, wE, BH);
   PxBar("be", tEN, etx, ebg, Mix(bg, fg, 0.30));
   int bxx = bx + wE + 6;
   PxRect("bcan", bxx, yE - BH / 2, 60, BH);
   PxRect("bset", bxx + 66, yE - BH / 2, 58, BH);
   ObjectSetString(0, PL + "bcan", OBJPROP_TEXT, "Cancel");
   ObjectSetInteger(0, PL + "bcan", OBJPROP_COLOR, fg);
   ObjectSetInteger(0, PL + "bcan", OBJPROP_BGCOLOR, ebg);
   ObjectSetInteger(0, PL + "bcan", OBJPROP_BORDER_COLOR, Mix(bg, fg, 0.30));
   ObjectSetString(0, PL + "bset", OBJPROP_TEXT, "Set >");
   bool bad = (g_pl_bad != "") || (g_pl_rule != "" && s_auto);
   ObjectSetInteger(0, PL + "bset", OBJPROP_COLOR, bad ? clrWhite : clrBlack);
   ObjectSetInteger(0, PL + "bset", OBJPROP_BGCOLOR, bad ? dn : clrWhite);
   ObjectSetInteger(0, PL + "bset", OBJPROP_BORDER_COLOR, bad ? dn : clrWhite);

   //--- R/R در سمت چپ باکس
   int lx = MathMax(xl - 10, 84);
   ObjectSetInteger(0, PL + "rr1", OBJPROP_XDISTANCE, lx);
   ObjectSetInteger(0, PL + "rr1", OBJPROP_YDISTANCE, yE - 20);
   ObjectSetString(0, PL + "rr1", OBJPROP_TEXT, "R/R");
   ObjectSetInteger(0, PL + "rr1", OBJPROP_COLOR, Mix(bg, fg, 0.6));
   ObjectSetInteger(0, PL + "rr2", OBJPROP_XDISTANCE, lx);
   ObjectSetInteger(0, PL + "rr2", OBJPROP_YDISTANCE, yE - 2);
   ObjectSetString(0, PL + "rr2", OBJPROP_TEXT, StringFormat("1 : %.2f", g_pl_rr));
   ObjectSetInteger(0, PL + "rr2", OBJPROP_COLOR, fg);

   //--- نوار رنگی کنار باکس
   ObjectDelete(0, PL + "vt");
   ObjectDelete(0, PL + "vs");
}

void CancelPlan()
{
   ObjectsDeleteAll(0, PL);
   g_pl_on = false;
   if(g_pl_drag != 0){ g_pl_drag = 0; ChartSetInteger(0, CHART_MOUSE_SCROLL, true); }
   ChartRedraw();
}

void StartPlan(int dir, bool pend)
{
   string v = RuleCheck(0);
   if(v != ""){ Msg(v); return; }
   CancelPlan();
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0){ Msg("قیمت در دسترس نیست"); return; }
   double atr = GetATR();
   double minD = MinStopDist(_Symbol);
   double dist = MathMax(atr * s_atrm, minD * 2.0);
   g_pl_dir = dir; g_pl_pend = pend;
   if(!pend) g_pl_entry = dir > 0 ? ask : bid;
   else      g_pl_entry = dir > 0 ? bid - 0.5 * atr : ask + 0.5 * atr;
   g_pl_entry = NormalizeDouble(g_pl_entry, _Digits);
   g_pl_sl = NormalizeDouble(dir > 0 ? g_pl_entry - dist : g_pl_entry + dist, _Digits);
   g_pl_tp = NormalizeDouble(dir > 0 ? g_pl_entry + dist * s_rr : g_pl_entry - dist * s_rr, _Digits);
   int ps = PeriodSeconds();
   g_pl_t0 = iTime(_Symbol, _Period, 0);
   g_pl_t1 = g_pl_t0 - 8 * ps;
   g_pl_t2 = g_pl_t0 + 22 * ps;
   ChartSetInteger(0, CHART_SHIFT, true);
   ChartSetDouble(0, CHART_SHIFT_SIZE, 35.0);
   g_pl_on = true;
   PlanCreateObjects();
   PlanCalc();
   PlanLayout();
   ChartRedraw();
   Msg("");
}

//--- هر تیک: قیمت ورود مارکت زنده، حرکت باکس با کندل جدید
void PlanTick()
{
   if(!g_pl_on) return;
   datetime t0 = iTime(_Symbol, _Period, 0);
   if(t0 != g_pl_t0 && t0 > 0)
   {
      long d = (long)(t0 - g_pl_t0);
      g_pl_t1 += (datetime)d; g_pl_t2 += (datetime)d; g_pl_t0 = t0;
   }
   if(!g_pl_pend && g_pl_drag == 0)
   {
      double p = g_pl_dir > 0 ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(p > 0) g_pl_entry = NormalizeDouble(p, _Digits);
   }
   PlanCalc();
   PlanLayout();
   ChartRedraw();
}

//--- کشیدن خط‌ها با ماوس
bool InObj(string n, int mx, int my)
{
   if(ObjectFind(0, n) < 0) return false;
   int x = (int)ObjectGetInteger(0, n, OBJPROP_XDISTANCE), y = (int)ObjectGetInteger(0, n, OBJPROP_YDISTANCE);
   int w = (int)ObjectGetInteger(0, n, OBJPROP_XSIZE),     h = (int)ObjectGetInteger(0, n, OBJPROP_YSIZE);
   return (mx >= x && mx <= x + w && my >= y && my <= y + h);
}
bool InPanel(int mx, int my)
{
   return (mx >= g_px && mx <= g_px + S(PW) && my >= g_py && my <= g_py + S(g_panelH));
}

void PlanDragStart(int mx, int my)
{
   int xl, xr, yE, yT, yS, tmp;
   if(!ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_entry, xl, yE)) return;
   ChartTimePriceToXY(0, 0, g_pl_t2, g_pl_entry, xr, tmp);
   ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_tp, tmp, yT);
   ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_sl, tmp, yS);
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   if(mx < MathMax(0, xl - 60) || mx > MathMin(cw, xr)) return;
   if(InObj(PL + "bset", mx, my) || InObj(PL + "bcan", mx, my)) return;
   int best = 0, bd = 9;
   if(InObj(PL + "bt", mx, my)){ best = 3; bd = 0; }
   else if(InObj(PL + "bs", mx, my)){ best = 2; bd = 0; }
   else if(g_pl_pend && InObj(PL + "be", mx, my)){ best = 1; bd = 0; }
   if(best == 0)
   {
      if(MathAbs(my - yT) < bd){ best = 3; bd = MathAbs(my - yT); }
      if(MathAbs(my - yS) < bd){ best = 2; bd = MathAbs(my - yS); }
      if(g_pl_pend && MathAbs(my - yE) < bd){ best = 1; bd = MathAbs(my - yE); }
   }
   if(best > 0)
   {
      g_pl_drag = best;
      ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
   }
}
void PlanDragMove(int mx, int my)
{
   datetime tt; double pp; int sw;
   if(!ChartXYToTimePrice(0, mx, my, sw, tt, pp)) return;
   pp = NormalizeDouble(pp, _Digits);
   double minD = MinStopDist(_Symbol);
   if(g_pl_drag == 2)
   {
      if(g_pl_dir > 0) pp = MathMin(pp, g_pl_entry - minD); else pp = MathMax(pp, g_pl_entry + minD);
      g_pl_sl = pp;
   }
   else if(g_pl_drag == 3)
   {
      if(g_pl_dir > 0) pp = MathMax(pp, g_pl_entry + minD); else pp = MathMin(pp, g_pl_entry - minD);
      g_pl_tp = pp;
   }
   else if(g_pl_drag == 1)
   {
      if(g_pl_dir > 0) pp = MathMax(g_pl_sl + minD, MathMin(pp, g_pl_tp - minD));
      else             pp = MathMax(g_pl_tp + minD, MathMin(pp, g_pl_sl - minD));
      g_pl_entry = pp;
   }
   PlanCalc();
   PlanLayout();
   ChartRedraw();
}
void PlanDragEnd()
{
   g_pl_drag = 0;
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
}

//--- ثبت سفارش
void PlaceOrder()
{
   if(!g_pl_on) return;
   if(!g_liveReady){ Msg("اطلاعات شروع چالش Live کامل نیست."); return; }
   if(!CanSendLiveRequests())
   {
      Msg("اتصال یا مجوز ارسال سفارش برقرار نیست.");
      return;
   }

   trade.SetAsyncMode(false);
   CalcRisk();
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0 || bid <= 0){ Msg("قیمت لحظه‌ای نماد در دسترس نیست"); return; }

   if(!g_pl_pend)
      g_pl_entry = NormalizeDouble(g_pl_dir > 0 ? ask : bid, _Digits);

   PlanCalc();
   if(g_pl_bad != ""){ Msg(g_pl_bad); return; }
   if(g_pl_rule != ""){ Msg("رد شد: " + g_pl_rule); return; }

   double sl = g_pl_sl, tp = g_pl_tp, lots = g_pl_lots, e = g_pl_entry;
   ENUM_ORDER_TYPE orderType = (g_pl_dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   ENUM_ORDER_TYPE_TIME pendingTime = ORDER_TIME_GTC;
   double orderPrice = g_pl_dir > 0 ? ask : bid;

   if(g_pl_pend)
   {
      long expModes = SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE);
      if((expModes & SYMBOL_EXPIRATION_GTC) == 0)
      {
         if((expModes & SYMBOL_EXPIRATION_DAY) != 0) pendingTime = ORDER_TIME_DAY;
         else { Msg("این نماد از اعتبار سفارش معلق پشتیبانی نمی‌کند"); return; }
      }

      double minD = MinStopDist(_Symbol);
      if(g_pl_dir > 0)
      {
         if(MathAbs(e - ask) < minD){ Msg("قیمت ورود خیلی نزدیک قیمت بازار است"); return; }
         orderType = (e < ask) ? ORDER_TYPE_BUY_LIMIT : ORDER_TYPE_BUY_STOP;
      }
      else
      {
         if(MathAbs(e - bid) < minD){ Msg("قیمت ورود خیلی نزدیک قیمت بازار است"); return; }
         orderType = (e > bid) ? ORDER_TYPE_SELL_LIMIT : ORDER_TYPE_SELL_STOP;
      }
      orderPrice = e;
   }

   // Preflight the exact request, including current margin and broker-side constraints.
   MqlTradeRequest request = {};
   MqlTradeCheckResult check = {};
   request.action       = g_pl_pend ? TRADE_ACTION_PENDING : TRADE_ACTION_DEAL;
   request.magic        = InpMagic;
   request.symbol       = _Symbol;
   request.volume       = lots;
   request.sl           = sl;
   request.tp           = tp;
   request.deviation    = 30;
   request.type         = orderType;
   request.type_filling = g_pl_pend ? ORDER_FILLING_RETURN : GetFillingFor(_Symbol);
   ENUM_SYMBOL_TRADE_EXECUTION executionMode =
      (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   bool marketExecution = (executionMode == SYMBOL_TRADE_EXECUTION_MARKET ||
                           executionMode == SYMBOL_TRADE_EXECUTION_EXCHANGE);
   request.price = g_pl_pend ? e : (marketExecution ? 0.0 : orderPrice);
   request.type_time    = pendingTime;
   request.comment      = "PFG Live";

   ResetLastError();
   bool checked = OrderCheck(request, check);
   int checkError = GetLastError();
   // A successful OrderCheck normally returns retcode 0. Treat every other
   // code as unverified and fail closed before sending a live order.
   if(!checked || check.retcode != 0)
   {
      string detail = check.comment;
      if(detail == "")
         detail = "retcode " + IntegerToString((int)check.retcode) +
                  " / LastError " + IntegerToString(checkError);
      Msg("پیش‌بررسی سفارش رد شد: " + detail);
      return;
   }
   if(check.margin_free < 0)
   {
      Msg("مارجین آزاد پس از سفارش منفی می‌شود.");
      return;
   }

   if(!g_pl_pend) SetFillingFor(_Symbol);
   else trade.SetTypeFilling(ORDER_FILLING_RETURN);
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(30);

   bool ok = false;
   if(!g_pl_pend)
   {
      double marketRequestPrice = marketExecution ? 0.0 : orderPrice;
      if(g_pl_dir > 0) ok = trade.Buy(lots, _Symbol, marketRequestPrice, sl, tp, "PFG Live");
      else             ok = trade.Sell(lots, _Symbol, marketRequestPrice, sl, tp, "PFG Live");
   }
   else
   {
      if(orderType == ORDER_TYPE_BUY_LIMIT)
         ok = trade.BuyLimit(lots, e, _Symbol, sl, tp, pendingTime, 0, "PFG Live");
      else if(orderType == ORDER_TYPE_BUY_STOP)
         ok = trade.BuyStop(lots, e, _Symbol, sl, tp, pendingTime, 0, "PFG Live");
      else if(orderType == ORDER_TYPE_SELL_LIMIT)
         ok = trade.SellLimit(lots, e, _Symbol, sl, tp, pendingTime, 0, "PFG Live");
      else if(orderType == ORDER_TYPE_SELL_STOP)
         ok = trade.SellStop(lots, e, _Symbol, sl, tp, pendingTime, 0, "PFG Live");
   }

   uint rc = trade.ResultRetcode();
   if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL ||
             (g_pl_pend && rc == TRADE_RETCODE_PLACED)))
   {
      if(g_pl_pend)
         Msg("سفارش پندینگ ارسال شد؛ وضعیت اجرا را در تب Trade بررسی کن.");
      else if(rc == TRADE_RETCODE_DONE_PARTIAL)
         Msg("معامله به‌صورت جزئی اجرا شد؛ حجم باقی‌مانده را در Trade بررسی کن.");
      else
         Msg("معامله باز شد");
      CancelPlan();
   }
   else if(ok && !g_pl_pend && rc == TRADE_RETCODE_PLACED)
   {
      Msg("درخواست بازار پذیرفته شد و در انتظار اجرای سرور است؛ تب Trade را بررسی کن.");
      CancelPlan();
   }
   else Msg("خطا: " + trade.ResultRetcodeDescription());
}

//+------------------------------------------------------------------+
//| مدیریت پوزیشن‌های باز: بستن بخشی، تریلینگ، BE، ریسک‌فری            |
//+------------------------------------------------------------------+
bool SelPos()
{
   if(g_sel != 0 && PositionSelectByTicket(g_sel)) return true;
   g_sel = 0;
   if(PositionsTotal() > 0)
   {
      g_sel = PositionGetTicket(0);
      if(g_sel != 0 && PositionSelectByTicket(g_sel)) return true;
   }
   g_sel = 0;
   return false;
}
string TrLegacyKey(ulong t){ return "tr_" + IntegerToString((long)t); }

string TrKey(ulong t)
{
   // Use a compact stable hash so PS + ticket key remains within MT5's
   // 63-character Global Variable name limit even for long account logins.
   string raw = IntegerToString((long)t);
   ulong hash = 2166136261;
   for(int i = 0; i < StringLen(raw); i++)
      hash = ((hash ^ (ulong)StringGetCharacter(raw, i)) * 16777619) % 4294967291;
   return "tr_" + IntegerToString((long)hash);
}

double TrGet(ulong ticket, double def = 0)
{
   string key = PS + TrKey(ticket);
   if(StringLen(key) <= 63 && GlobalVariableCheck(key))
      return GlobalVariableGet(key);

   // Migrate old full-ticket keys only when their original names are valid.
   string legacy = PS + TrLegacyKey(ticket);
   if(StringLen(legacy) <= 63 && GlobalVariableCheck(legacy))
   {
      double value = GlobalVariableGet(legacy);
      SGVSet(TrKey(ticket), value);
      return value;
   }
   return def;
}

void TrSet(ulong ticket, double value)
{
   SGVSet(TrKey(ticket), value);
}

void TrDelete(ulong ticket)
{
   string key = PS + TrKey(ticket);
   if(StringLen(key) <= 63) GlobalVariableDel(key);
   string legacy = PS + TrLegacyKey(ticket);
   if(StringLen(legacy) <= 63) GlobalVariableDel(legacy);
}

bool TrOn(ulong ticket){ return TrGet(ticket, 0) > 0; }

bool ClosePct(ulong ticket, double pct)
{
   if(!CanSendLiveRequests())
   {
      Msg("اتصال یا مجوز ارسال درخواست معاملاتی فعال نیست.");
      return false;
   }
   if(!PositionSelectByTicket(ticket)) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   double vol = PositionGetDouble(POSITION_VOLUME);
   double st = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP), mn = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(st <= 0) st = 0.01;
   int digits = 0;
   for(; digits <= 8; digits++) if(MathAbs(st - NormalizeDouble(st, digits)) <= 1e-10) break;
   SetFillingFor(sym);
   if(pct >= 99.999)
   {
      bool fullSent = trade.PositionClose(ticket);
      uint fullCode = trade.ResultRetcode();
      if(fullSent && (fullCode == TRADE_RETCODE_DONE || fullCode == TRADE_RETCODE_DONE_PARTIAL))
      {
         if(!PositionSelectByTicket(ticket)) return true;
         Msg("فقط بخشی از حجم بسته شد؛ باقی‌ماندهٔ پوزیشن هنوز باز است.");
         return false;
      }
      Msg("خطا: " + trade.ResultRetcodeDescription());
      return false;
   }

   double cv = NormalizeDouble(MathFloor(vol * pct / 100.0 / st + 1e-9) * st, MathMin(digits, 8));
   if(cv < mn - 1e-12 || vol - cv < mn - 1e-12){ Msg("حجم برای بستن بخشی کافی نیست"); return false; }
   bool hedging = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   bool sent = false;
   if(hedging) sent = trade.PositionClosePartial(ticket, cv);
   else
   {
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      sent = buy ? trade.Sell(cv, sym, 0, 0, 0, "PFG partial close")
                 : trade.Buy(cv, sym, 0, 0, 0, "PFG partial close");
   }
   uint rc = trade.ResultRetcode();
   if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)) return true;
   Msg("خطا: " + trade.ResultRetcodeDescription());
   return false;
}

bool MoveToBE(ulong ticket)
{
   if(!CanSendLiveRequests())
   {
      Msg("اتصال یا مجوز اصلاح حد ضرر فعال نیست.");
      return false;
   }
   if(!PositionSelectByTicket(ticket)) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   int dg = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double minD = MinStopDist(sym);
   double nsl = NormalizeDouble(open, dg);
   if(buy)
   {
      if(bid - nsl < minD){ Msg("قیمت هنوز برای BE به اندازه کافی جلو نرفته"); return false; }
      if(sl > 0 && sl >= nsl){ Msg("SL از قبل در BE یا بالاتر است"); return false; }
   }
   else
   {
      if(nsl - ask < minD){ Msg("قیمت هنوز برای BE به اندازه کافی جلو نرفته"); return false; }
      if(sl > 0 && sl <= nsl){ Msg("SL از قبل در BE یا پایین‌تر است"); return false; }
   }
   bool sent = trade.PositionModify(ticket, nsl, tp);
   uint rc = trade.ResultRetcode();
   if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_NO_CHANGES)) return true;
   Msg("خطا: " + trade.ResultRetcodeDescription());
   return false;
}

void ActPartial()
{
   if(!SelPos()) return;
   if(ClosePct(g_sel, s_part))
      Msg(s_part >= 99.999 ? "کل معامله بسته شد" : "بخشی از معامله بسته شد");
}
void ActBE(){ if(!SelPos()) return; if(MoveToBE(g_sel)) Msg("SL به نقطه ورود رفت"); }
void ActRF()
{
   if(!SelPos()) return;
   if(!MoveToBE(g_sel)) return;
   if(ClosePct(g_sel, 50.0)) Msg("ریسک‌فری شد: نیمی از حجم بسته و SL روی ورود");
   else Msg("SL روی ورود رفت (بستن نیمی از حجم ممکن نشد)");
}
void ActTR()
{
   if(!SelPos()) return;
   if(TrOn(g_sel)){ TrDelete(g_sel); Msg("تریلینگ خاموش شد"); return; }
   double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL);
   double d = sl > 0 ? MathAbs(open - sl) : GetATRForSymbol(PositionGetString(POSITION_SYMBOL));
   if(d <= 0) d = GetATRForSymbol(PositionGetString(POSITION_SYMBOL));
   TrSet(g_sel, d);
   Msg("تریلینگ روشن شد");
}
void ActClose(ulong t)
{
   if(!CanSendLiveRequests())
   {
      Msg("اتصال یا مجوز بستن معامله فعال نیست.");
      return;
   }
   if(!PositionSelectByTicket(t)) return;
   SetFillingFor(PositionGetString(POSITION_SYMBOL));
   bool sent = trade.PositionClose(t);
   uint rc = trade.ResultRetcode();
   if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL))
   {
      if(!PositionSelectByTicket(t)) Msg("معامله بسته شد");
      else Msg("بخشی از حجم بسته شد؛ باقی‌ماندهٔ پوزیشن هنوز باز است.");
   }
   else Msg("خطا: " + trade.ResultRetcodeDescription());
}

//--- تریلینگ: فاصله ثابت از قیمت، فقط در جهت سود
void TrailTick()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !TrOn(t) || !PositionSelectByTicket(t)) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double d = TrGet(t, 0);
      if(d <= 0) continue;
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      int dg = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double minD = MinStopDist(sym), step = d * 0.1;
      if(buy)
      {
         double nsl = NormalizeDouble(bid - d, dg);
         if(nsl > sl + step && bid - nsl >= minD)
         {
            bool sent = trade.PositionModify(t, nsl, tp);
            if(!TradeRequestSucceeded(sent))
               SetProtectionFailure("به‌روزرسانی SL شناور ناموفق بود");
         }
      }
      else
      {
         double nsl = NormalizeDouble(ask + d, dg);
         if((sl <= 0 || nsl < sl - step) && nsl - ask >= minD)
         {
            bool sent = trade.PositionModify(t, nsl, tp);
            if(!TradeRequestSucceeded(sent))
               SetProtectionFailure("به‌روزرسانی SL شناور ناموفق بود");
         }
      }
   }
}

//+------------------------------------------------------------------+
//| تب‌های اصلی بالای پنل                                             |
//+------------------------------------------------------------------+
void StepValue(int dir)
{
   if(s_rmode)
   {
      s_riskpct = MathMax(0.1, MathMin(100.0, MathRound(s_riskpct * 10.0 + dir) / 10.0));
   }
   else
   {
      double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      if(st <= 0) st = 0.01;
      s_lot = NormalizeDouble(MathMax(mn, MathMin(mx, s_lot + dir * st)), LotDigits());
   }
   SaveSettings();
   ObjectDelete(0, P + "e_tv");
   if(g_pl_on){ PlanCalc(); PlanLayout(); ChartRedraw(); }
}

//--- صفحه معامله
void EditKeep(string id, string txt, int rx, int ry, int w, int h)
{
   if(ObjectFind(0, P + id) >= 0){ BaseProps(P + id, rx, ry); return; }
   EditBox(id, txt, rx, ry, w, h);
}

ulong TicketAtRow(int r)
{
   int shown = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(shown == r) return t;
      shown++;
   }
   return 0;
}

void DrawTrade()
{
   PW = PWT;
   int total = PositionsTotal();
   int rows = MathMin(3, total);
   int hsum = g_pl_on ? 30 : 0;
   int secH = 4 + 22 + rows * 24 + (total > rows ? 12 : 0) + (total > 0 ? 24 : 0) + 26 + 4;
   int yc = HDR_H + 14;                 // بالای ردیف مقدار
   int ys2 = yc + 98 + hsum;            // بالای کارت پوزیشن‌ها
   int H = g_min ? HDR_H : ys2 + secH + (g_msg != "" ? 16 : 0) + 6 + MT;
   DrawFrame(H, "Trade");
   if(g_min){ ChartRedraw(); return; }
   MainTabs();
   g_yoff = MT;
   g_bfs = 8;
   int W = PW;
   int y = yc;
   Rect("sec1", 4, y - 11, W - 8, 106, COL_CARD, COL_CBORD);

   //--- ردیف مقدار: - مقدار + حالت CL   (ابعاد مطابق Cheragh)
   Btn("tr_minus", "-", 11, y, 20, 27, COL_BTN2, "", COL_TXT);
   EditKeep("e_tv", s_rmode ? Fmt(s_riskpct) : DoubleToString(s_lot, LotDigits()), 32, y, 78, 27);
   Btn("tr_plus", "+", 110, y, 20, 27, COL_BTN2, "", COL_TXT);
   Btn("tr_mode", s_rmode ? "%" : "Lot", 135, y, 40, 27, COL_BTN2, s_rmode ? "Risk % mode" : "Fixed lot mode", COL_TXT);
   Btn("tr_cl", "CL", 189, y, 50, 27, COL_BTN2, "Clear plan", COL_TXT);

   //--- Buy / Sell / Set
   y += 36;
   color bBuy  = g_light ? Mix(COL_CARD, cUp, 0.22)   : C'13,48,40';
   color bSell = g_light ? Mix(COL_CARD, cDown, 0.22) : C'58,24,36';
   color tcB = g_light ? COL_TXT : C'110,231,183', tcS = g_light ? COL_TXT : C'253,164,175';
   Btn("tr_buy",  "Buy",  11, y, 79, 23, bBuy, "", tcB);
   Btn("tr_sell", "Sell", 94, y, 79, 23, bSell, "", tcS);
   Rect("trsep", 181, y, 1, 50, COL_CBORD, COL_CBORD);
   Btn("tr_set", "Set >", 189, y, 50, 23, g_pl_on ? clrWhite : COL_BTN2, "", g_pl_on ? clrBlack : COL_TXT);
   y += 27;
   Btn("tr_pbuy",  "Pend. Buy",  11, y, 79, 23, bBuy, "", tcB);
   Btn("tr_psell", "Pend. Sell", 94, y, 79, 23, bSell, "", tcS);
   Btn("tr_cancel", "Cancel", 189, y, 50, 23, COL_BTN2, "", COL_TXT);

   //--- خلاصه پلن (فقط وقتی پلن روی چارت هست)
   if(g_pl_on)
   {
      double b = g_pl_base > 0 ? g_pl_base : 1.0;
      string vio = g_pl_bad != "" ? g_pl_bad : g_pl_rule;
      Lbl("trsum", StringFormat("Lot %s  |  Risk %.2f %s (%.2f%%)", DoubleToString(g_pl_lots, LotDigits()), g_pl_risk, c_cur, g_pl_risk / b * 100.0),
          10, yc + 98, COL_TXT, 8, ANCHOR_LEFT_UPPER);
      if(vio != "") Lbl("trvio", vio, 10, yc + 112, cDown, 8, ANCHOR_LEFT_UPPER, true);
      else Lbl("trvio", StringFormat("R/R 1:%.2f  |  Spread %d", g_pl_rr, (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)),
               10, yc + 112, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
   }

   //--- کارت پوزیشن‌های باز
   y = ys2;
   Rect("sec2", 4, y, W - 8, secH, COL_CARD, COL_CBORD);
   y += 4;
   Lbl("tph_l", "Open Positions", 14, y + 4, COL_MUTED, 9, ANCHOR_LEFT_UPPER);
   Rect("tph_nb", 112, y + 2, 22, 17, COL_BTN2, COL_BTN2);
   Lbl("tph_n", IntegerToString(total), 123, y + 10, COL_TXT, 8, ANCHOR_CENTER, true);
   y += 22;
   if(g_sel == 0 || !PositionSelectByTicket(g_sel)) { g_sel = total > 0 ? PositionGetTicket(0) : 0; }
   double sumP = 0;
   for(int i = 0; i < total; i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      sumP += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   double bal = MathMax(AccountInfoDouble(ACCOUNT_BALANCE), 1.0);
   for(int r = 0; r < rows; r++)
   {
      ulong t = TicketAtRow(r);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      string rid = IntegerToString(r);
      bool sel = (t == g_sel);
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double pr = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      Btn("pr_" + rid, "", 8, y, W - 16, 22, sel ? Mix(COL_CARD2, COL_ACCENT, 0.28) : COL_CARD2);
      Lbl("pr_" + rid + "_a", PositionGetString(POSITION_SYMBOL), 14, y + 5, COL_TXT, 8, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_b", buy ? "B" : "S", 72, y + 5, buy ? cUp : cDown, 8, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_c", DoubleToString(PositionGetDouble(POSITION_VOLUME), LotDigits()), 84, y + 6, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
      Lbl("pr_" + rid + "_d", (pr >= 0 ? "+" : "") + DoubleToString(pr, 2), 116, y + 5, pr >= 0 ? cUp : cDown, 8, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_e", StringFormat("%s%.2f%%", pr >= 0 ? "+" : "", pr / bal * 100.0), 160, y + 6, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
      if(TrOn(t)) Lbl("pr_" + rid + "_f", "TR", 200, y + 6, cInfo, 8, ANCHOR_LEFT_UPPER, true);
      Btn("px_" + rid, "x", W - 8 - 20, y + 2, 18, 18, COL_BTN2, "Close position", COL_TXT);
      y += 24;
   }
   if(total > rows){ Lbl("pmore", "+" + IntegerToString(total - rows) + " more", W - 12, y, COL_MUTED, 8, ANCHOR_RIGHT_UPPER); y += 12; }

   //--- دکمه‌های عملیات روی پوزیشن انتخابی
   if(total > 0)
   {
      bool tron = (g_sel != 0 && TrOn(g_sel));
      int bw = (W - 16 - 9) / 4;
      Btn("ac_part", DoubleToString(s_part, 0) + "%", 8, y, bw, 20, g_light ? Mix(COL_CARD, COL_BTN, 0.30) : C'18,42,74', "Partial close", COL_TXT);
      Btn("ac_tr", tron ? "TR ✓" : "TR", 8 + bw + 3, y, bw, 20, COL_BTN2, "Trailing stop", tron ? cUp : COL_TXT);
      Btn("ac_be", "BE", 8 + 2 * (bw + 3), y, bw, 20, COL_BTN2, "Move SL to entry", COL_TXT);
      Btn("ac_rf", "RF", 8 + 3 * (bw + 3), y, bw, 20, COL_BTN2, "Risk free: close half and SL to entry", COL_TXT);
      y += 24;
   }

   //--- Total Profit
   color pc = sumP >= 0 ? cUp : cDown;
   Lbl("tpr_l", "Total Profit", 14, y + 6, COL_TXT, 9, ANCHOR_LEFT_UPPER, true);
   Rect("tpr_b", 96, y + 3, W - 108, 20, g_light ? Tint(pc) : COL_CARD2, g_light ? pc : COL_CBORD);
   Lbl("tpr_v", StringFormat("%s%.2f %s  (%s%.2f %%)", sumP >= 0 ? "+" : "", sumP, c_cur, sumP >= 0 ? "+" : "", sumP / bal * 100.0),
       96 + (W - 108) / 2, y + 13, pc, 8, ANCHOR_CENTER, true);
   y = ys2 + secH + 4;
   if(g_msg != "") Lbl("trmsg", g_msg, W - 10, y, cWarn, 8, ANCHOR_RIGHT_UPPER, true);
   g_yoff = 0; g_bfs = 9;
   ChartRedraw();
}

void Redraw()
{
   ClearUI();
   if(g_page == 1) DrawSettings();
   else if(g_page == 2) DrawTrade();
   else DrawStatus();
}

void Update(bool refreshStats = true, bool drawPanel = true)
{
   datetime now = TimeCurrent();

   // Terminal Global Variables expire after four weeks without access.
   // Refresh persisted settings and challenge state daily while the EA is running.
   datetime localNow = TimeLocal();
   if(g_lastPersistenceTouch == 0) g_lastPersistenceTouch = localNow;
   else if(localNow - g_lastPersistenceTouch >= 86400)
   {
      SaveState();
      SaveSettings();
      SaveLayout();
      GVSet("theme", g_theme);
      GlobalVariablesFlush();
      g_lastPersistenceTouch = localNow;
   }
   c_bal = AccountInfoDouble(ACCOUNT_BALANCE);
   c_eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   c_cur = AccountInfoString(ACCOUNT_CURRENCY);

   //--- Daily reference reconstruction
   datetime ds = DayStart(now);
   if(ds != g_dayKey)
   {
      bool running = (g_dayKey != 0 && ds > g_dayKey);
      bool manualRefValid = (!g_dailyReferenceMustChange && InpLiveDailyReferenceDate > 0 &&
                             InpLiveDailyReferenceDate <= now &&
                             DayStart(InpLiveDailyReferenceDate) == ds);
      double base = c_bal;
      bool referenceKnown = false;

      if(g_fresh && !running)
      {
         // At a confirmed new-challenge start, the current balance/equity is the baseline.
         base = s_higher ? MathMax(c_bal, c_eq) : c_bal;
         referenceKnown = true;
      }
      else if(s_higher)
      {
         // Equity cannot be reconstructed from deal history. Use the exact saved
         // reset watermark, a user-supplied current-day value, or capture it
         // within five seconds of the reset. Never substitute a later equity value.
         double savedReference = 0;
         if((datetime)SGVGet("dayEqKey", 0) == ds)
            savedReference = SGVGet("dayEq", 0);

         if(savedReference > 0)
         {
            double balanceAtReset = 0;
            base = savedReference;
            if(BalAtDayStart(ds, balanceAtReset))
               base = MathMax(base, balanceAtReset);
            referenceKnown = true;
         }
         else if(manualRefValid && InpLiveDailyReferenceEquity > 0)
         {
            base = InpLiveDailyReferenceEquity;
            referenceKnown = true;
         }
         else if(now - ds <= 5)
         {
            base = MathMax(c_bal, c_eq);
            referenceKnown = true;
         }
      }
      else
      {
         // Balance-at-reset is recoverable from account deal history.
         if(manualRefValid && InpLiveDailyReferenceBalance > 0)
         {
            base = InpLiveDailyReferenceBalance;
            referenceKnown = true;
         }
         else
            referenceKnown = BalAtDayStart(ds, base);
      }

      g_dayRefVerified = referenceKnown;
      if(referenceKnown && (!s_higher || now - ds <= 5))
         g_dailyReferenceMustChange = false;
      g_dayKey = ds;
      g_dayRef = base;
      if(referenceKnown)
      {
         SGVSet("dayEq", base);
         SGVSet("dayEqKey", (double)ds);
      }
      else
      {
         SGVSet("dayEq", 0);
         SGVSet("dayEqKey", 0);
      }

      g_fresh = false;
      if(running && g_blocked == 1 && s_unblock) g_blocked = 0;
      SaveState();
   }
   if(g_peakVerified && c_eq > g_peak)
   {
      g_peak = c_eq;
      SGVSet("peak", g_peak);
      SGVSet("peakOk", 1);
      g_peakDirty = true;
   }

   datetime peakLocalNow = TimeLocal();
   if(g_peakDirty &&
      (g_lastPeakFlush == 0 || peakLocalNow - g_lastPeakFlush >= 60))
   {
      GlobalVariablesFlush();
      g_lastPeakFlush = peakLocalNow;
      g_peakDirty = false;
   }

   if(g_fullClosePending && PositionsTotal() == 0 && OrdersTotal() == 0)
   {
      g_fullClosePending = false;
      g_protectionIssue = "";
      g_protectionFailurePending = false;
      SaveState();
      GlobalVariablesFlush();
   }

   bool dEn = s_daily > 0, tEn = s_max > 0;

   if(g_liveReady && (!g_dayRefVerified || g_dayKey != ds))
   {
      g_liveReady = false;
      g_liveReason = s_higher
         ? "مرجع جدید Daily Max Balance/Equity تأیید نشده؛ مقدار و تاریخ را در ورودی Live وارد کن."
         : "مرجع جدید Daily Balance تأیید نشده؛ مقدار و تاریخ را در ورودی Live وارد کن.";
      SaveState();
   }
   else if(!g_liveReady)
   {
      // Re-enable protection automatically once the required baseline is verified.
      RefreshLiveReadiness();
   }

   //--- زیان روزانه
   c_dailyLimit = s_account * s_daily / 100.0;
   c_dailyLoss  = MathMax(0.0, g_dayRef - c_eq);
   c_dailyLeft  = dEn ? c_dailyLimit - c_dailyLoss : 1e12;

   //--- افت کل
   double top = s_trailing ? g_peak : s_account;
   c_floor = s_account * (1.0 - s_max / 100.0);
   if(s_trailing)
   {
      c_floor = g_peak - s_account * s_max / 100.0;
      if(c_floor > s_account) c_floor = s_account;
   }
   double totalLeft = tEn ? c_eq - c_floor : 1e12;
   c_ddUsed  = MathMax(0.0, top - c_eq);
   c_ddLimit = top - c_floor;
   c_ddRatio = (tEn && c_ddLimit > 0) ? c_ddUsed / c_ddLimit : 0;

   //--- تارگت
   c_target = s_account * s_target / 100.0;
   // Target progress must include floating P/L, matching the live Equity figures above.
   c_profit = c_eq - s_account;
   c_pRatio = c_target > 0 ? c_profit / c_target : 0;

   if(refreshStats || now - g_lastStatsRefresh >= 60)
   {
      c_tdays = CountTradingDays();
      g_lastStatsRefresh = now;
   }
   c_elapsed = (int)((now - g_start) / 86400);

   //--- نقض و موفقیت
   if(g_liveReady)
   {
      // Max Drawdown is an account-level failure and takes priority over
      // an earlier daily block, including when Auto Close is disabled.
      if(tEn && totalLeft <= 0 && g_blocked != 2 && g_blocked != 4)
      {
         g_blocked = 2;
         if(s_auto && (PositionsTotal() > 0 || OrdersTotal() > 0))
            g_fullClosePending = true;
         SaveState();
         GlobalVariablesFlush();
      }
      else if(dEn && c_dailyLeft <= 0 &&
              (g_blocked == 0 || g_blocked == 3))
      {
         g_blocked = 1;
         if(s_auto && (PositionsTotal() > 0 || OrdersTotal() > 0))
            g_fullClosePending = true;
         SaveState();
         GlobalVariablesFlush();
      }
   }
   if(g_liveReady && g_blocked == 0 && c_target > 0 && c_profit >= c_target &&
      c_tdays >= (int)s_mindays && PositionsTotal() == 0 && OrdersTotal() == 0)
   {
      g_blocked = 3;
      if(s_auto && s_stop && (PositionsTotal() > 0 || OrdersTotal() > 0))
         g_fullClosePending = true;
      SaveState(); GlobalVariablesFlush();

   }
   if(g_liveReady && g_blocked == 0 && s_maxdays > 0 && c_elapsed >= (int)s_maxdays)
   {
      g_blocked = 4;
      if(s_auto && (PositionsTotal() > 0 || OrdersTotal() > 0))
         g_fullClosePending = true;
      SaveState(); GlobalVariablesFlush();

   }

   //--- مسدودی
   bool needsFullClose = (g_blocked == 1 || g_blocked == 2 || g_blocked == 4 ||
                          (g_blocked == 3 && s_stop) || g_fullClosePending);
   // A previously recorded breach/close intent must survive later Setup or
   // daily-reference uncertainty. It is safe to retry the account-wide close
   // independently of the current challenge baseline readiness.
   if(s_auto && needsFullClose && CanSendLiveRequests() &&
      (PositionsTotal() > 0 || OrdersTotal() > 0 || g_fullClosePending) &&
      (g_lastProtectionAttempt == 0 || now - g_lastProtectionAttempt >= 2))
   {
      g_lastProtectionAttempt = now;
      CloseEverything();
   }

   //--- ریسک شناور
   if(g_liveReady && g_blocked == 0 && CanSendLiveRequests() &&
      (g_lastRiskEnforce == 0 || now - g_lastRiskEnforce >= 1))
   {
      g_lastRiskEnforce = now;
      EnforceRisk();
   }
   CalcRisk();

   //--- مدیریت سرمایه: تریلینگ، پلن روی چارت
   if(g_msg != "" && TimeLocal() - g_msgT > 12) g_msg = "";
   if(g_liveReady && g_blocked == 0 && CanSendLiveRequests()) TrailTick();
   PlanTick();

   if(drawPanel && !g_drag && g_pl_drag == 0)
   {
      if(g_page == 0) DrawStatus();
      else if(g_page == 2)
      {
         string vio = g_pl_bad != "" ? g_pl_bad : g_pl_rule;
         long sig = (long)PositionsTotal() + (g_pl_on ? 100 : 0) + (vio != "" ? 1000 : 0) + (g_msg != "" ? 10000 : 0);
         if(sig != g_sig){ g_sig = sig; Redraw(); }
         else DrawTrade();
      }
   }
}

//+------------------------------------------------------------------+
int OnInit()
{
   ENUM_ACCOUNT_TRADE_MODE accountMode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   g_realAccount = (accountMode == ACCOUNT_TRADE_MODE_REAL);
   if(accountMode == ACCOUNT_TRADE_MODE_REAL) g_accountMode = "LIVE";
   else if(accountMode == ACCOUNT_TRADE_MODE_CONTEST) g_accountMode = "CONTEST";
   else g_accountMode = "DEMO TEST";

   // Separate Global Variables and chart objects from Practice Edition.
   string accountScope = AccountScope();
   string accountLogin = (string)AccountInfoInteger(ACCOUNT_LOGIN);
   P  = "PGL_"  + accountLogin + "_" + accountScope + "_";
   PS = "PGSL_" + accountLogin + "_" + accountScope + "_";
   PL = "PGPL_" + accountLogin + "_" + accountScope + "_";
   g_atr = iATR(_Symbol, _Period, 14);
   trade.SetAsyncMode(false);
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(30);
   LoadSettings();

   double baselineSignature = LiveBaselineSignature();
   bool hasSavedState = GlobalVariableCheck(PS + "start");
   bool hasSignature = GlobalVariableCheck(PS + "baselineSigV2");
   bool baselineInputsChanged = hasSavedState && hasSignature &&
      MathAbs(SGVGet("baselineSigV2", -1) - baselineSignature) > 0.5;

   if(!hasSavedState || baselineInputsChanged)
   {
      int previousBlock = hasSavedState ? (int)SGVGet("blocked", 0) : 0;
      bool previousFullClosePending = hasSavedState &&
         SGVGet("closePending", 0) > 0.5;
      bool previousProtectionFailure = hasSavedState &&
         SGVGet("protFail", 0) > 0.5;
      InitializeLiveChallenge();
      // Editing imported baselines must never silently erase a recorded violation,
      // an account-wide close or an unresolved protection failure.
      if(hasSavedState && (previousBlock != 0 || previousFullClosePending ||
                           previousProtectionFailure))
      {
         if(previousBlock != 0) g_blocked = previousBlock;
         g_fullClosePending = previousFullClosePending;
         g_protectionFailurePending = previousProtectionFailure;
         if(previousProtectionFailure)
            g_protectionIssue = "خطای حفاظتی از اجرای قبلی ثبت شده؛ وضعیت پوزیشن‌ها و سفارش‌ها را بررسی کن.";
         SaveState();
      }
   }
   else
   {
      LoadState();
      if(!hasSignature) SGVSet("baselineSigV2", baselineSignature);

      // A supplied historical peak restores confidence and may raise the
      // stored watermark without resetting the challenge or removing a block.
      if(!g_manualFreshStart && InpLivePeakEquity > 0)
      {
         if(InpLivePeakEquity > g_peak) g_peak = InpLivePeakEquity;
         g_peakVerified = (g_peak > 0);
         SGVSet("peak", g_peak);
         SaveState();
      }

      bool hasDayRefVerified = (GlobalVariableCheck(PS + "dayRefOk") ||
         (StringLen(PS + "dayRefVerified") <= 63 &&
          GlobalVariableCheck(PS + "dayRefVerified")));
      if(!hasDayRefVerified)
      {
         datetime currentDay = DayStart(TimeCurrent());
         g_dayRefVerified = false;

         if(g_dayKey == currentDay)
         {
            if(s_higher && g_manualFreshStart &&
               (datetime)SGVGet("dayEqKey", 0) == currentDay &&
               SGVGet("dayEq", 0) > 0)
            {
               g_dayRef = SGVGet("dayEq", 0);
               g_dayRefVerified = true;
            }
            else if(!s_higher)
            {
               double reconstructedBalance = 0;
               if(BalAtDayStart(currentDay, reconstructedBalance))
               {
                  g_dayRef = reconstructedBalance;
                  SGVSet("dayEq", reconstructedBalance);
                  SGVSet("dayEqKey", (double)currentDay);
                  g_dayRefVerified = true;
               }
            }
         }
         SGVSet("dayRefOk", g_dayRefVerified ? 1 : 0);
         SaveState();
      }

      double currentTrailModeSignature = LiveTrailingModeSignature();
      bool hasTrailModeSignature = GlobalVariableCheck(PS + "trailModeSig");
      bool trailModeChanged = !hasTrailModeSignature ||
         MathAbs(SGVGet("trailModeSig", -1) - currentTrailModeSignature) > 0.5;
      if(trailModeChanged)
      {
         // When enabling trailing on an existing challenge, the live peak
         // since attachment is not a substitute for the historical challenge peak.
         if(s_trailing && !g_manualFreshStart && InpLivePeakEquity <= 0)
         {
            g_peakVerified = false;
            g_liveReady = false;
            g_liveReason = "برای فعال‌کردن Trailing در چالش جاری، Peak Equity تاریخی را وارد کن.";
         }
         SGVSet("trailModeSig", currentTrailModeSignature);
         SaveState();
      }

      double dailyRefSignature = LiveDailyReferenceSignature();
      bool hasDailyRefSignature = GlobalVariableCheck(PS + "dailyRefSig");
      bool dailyRefInputsChanged = !hasDailyRefSignature ||
         MathAbs(SGVGet("dailyRefSig", -1) - dailyRefSignature) > 0.5;

      double currentModeSignature = LiveRuleModeSignature();
      bool hasModeSignature = GlobalVariableCheck(PS + "modeSig");
      bool modeChanged = !hasModeSignature ||
         MathAbs(SGVGet("modeSig", -1) - currentModeSignature) > 0.5;
      if(modeChanged)
      {
         // Old daily references were created under a different reset/basis.
         // If the user did not update the daily input, require a fresh value
         // instead of accepting an old timestamp that still maps to today's day.
         g_dayKey = 0;
         g_dayRef = 0;
         g_dayRefVerified = false;
         SGVSet("dayEq", 0);
         SGVSet("dayEqKey", 0);
         g_dailyReferenceMustChange = (hasSavedState && !dailyRefInputsChanged);
         SGVSet("modeSig", currentModeSignature);
         SaveState();
      }
      else if(dailyRefInputsChanged)
      {
         g_dailyReferenceMustChange = false;
         SaveState();
      }

      bool dailyRefChanged = dailyRefInputsChanged || modeChanged;
      if(dailyRefChanged)
      {
         SGVSet("dailyRefSig", dailyRefSignature);
         datetime todayKey = DayStart(TimeCurrent());
         double dailyReference = s_higher ? InpLiveDailyReferenceEquity : InpLiveDailyReferenceBalance;
         if(!g_dailyReferenceMustChange &&
            (!g_manualFreshStart || dailyRefInputsChanged) &&
            dailyReference > 0 && InpLiveDailyReferenceDate > 0 &&
            InpLiveDailyReferenceDate <= TimeCurrent() &&
            DayStart(InpLiveDailyReferenceDate) == todayKey)
         {
            g_dayKey = todayKey;
            g_dayRef = dailyReference;
            g_dayRefVerified = true;
            SGVSet("dayEq", g_dayRef);
            SGVSet("dayEqKey", (double)g_dayKey);
            SaveState();
         }
      }

      bool hasImportedStart = (InpLiveStartBalance > 0 && InpLiveStartDate > 0 &&
                               InpLiveStartDate <= TimeCurrent());
      bool historyAvailable = true;
      bool hasHistory = false;
      bool noOpenExposure = (PositionsTotal() == 0 && OrdersTotal() == 0);
      if(!hasImportedStart && !g_manualFreshStart)
         hasHistory = HasPriorTradingHistory(historyAvailable);
      bool setupReady = (g_startBalance > 0 && (g_manualFreshStart || hasImportedStart)) &&
                        (!s_trailing || (g_peakVerified &&
                         (g_manualFreshStart || InpLivePeakEquity > 0))) &&
                        (!g_dailyReferenceMustChange && g_dayRefVerified &&
                         g_dayKey == DayStart(TimeCurrent()));
      if(setupReady)
      {
         if(!g_liveReady)
         {
            g_liveReady = true;
            g_liveReason = "";
            SaveState();
         }
      }
      else
      {
         g_liveReady = false;
         if(g_startBalance <= 0)
            g_liveReason = "سرمایه شروع ذخیره نشده؛ Start Balance و Start Date معتبر را وارد کن.";
         else if(!hasImportedStart && !historyAvailable)
            g_liveReason = "تاریخچه حساب در دسترس نیست؛ اتصال را بررسی کن یا شروع تازه را تأیید کن.";
         else if(!hasImportedStart && hasHistory)
            g_liveReason = "سابقه معامله پیدا شد؛ اطلاعات شروع چالش را وارد کن.";
         else if(!hasImportedStart && !noOpenExposure)
            g_liveReason = "برای شروع تازه، ابتدا تمام پوزیشن‌ها و سفارش‌های معلق را ببند.";
         else if(!hasImportedStart && !hasHistory)
            g_liveReason = "برای شروع چالش تازه از بالانس فعلی، دکمه شروع تازه را بزن؛ برای چالش فعال، Start Balance و Start Date را وارد کن.";
         else if(!hasImportedStart)
            g_liveReason = "برای چالش قبلی، Start Balance و Start Date را وارد کن.";
         else if(s_trailing && (!g_peakVerified ||
                                  (!g_manualFreshStart && InpLivePeakEquity <= 0)))
            g_liveReason = g_manualFreshStart
               ? "Peak ذخیره‌شدهٔ چالش تازه پیدا نشد؛ در حساب خالی، چالش را دوباره از همین لحظه شروع کن."
               : "Peak Equity معتبر نیست؛ قله تاریخی را وارد کن.";
         else
            g_liveReason = s_higher
               ? "Daily Max Balance/Equity روز جاری لازم است."
               : "Daily Reference Balance روز جاری قابل بازیابی نیست.";
         SaveState();
      }
   }
   // Keep persisted day key so daily-unblock logic survives terminal restarts.

   LoadLayout();
   g_theme = (int)GVGet("theme", 0);
   if(g_theme < 0 || g_theme > 5) g_theme = 0;
   SetPanelPalette();
   if(g_theme > 0) ApplyChart();
   g_page = 0;
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   EventSetTimer(1);
   Update();
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, false);
   ClearUI();
   ObjectsDeleteAll(0, PL);
   RestoreOriginals();
   if(g_atr != INVALID_HANDLE) IndicatorRelease(g_atr);
   GlobalVariablesFlush();
   ChartRedraw();
}
//--- نگه‌داشتن نشانگرهای تاریخچه معاملات متاتریدر پشت پنل
void SendTradeHistoryToBack()
{
   int total = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "autotrade") != 0) continue;
      ObjectSetInteger(0, name, OBJPROP_BACK, true);
   }
}

void OnTick()  { Update(false, false); }
void OnTimer() { Update(false, true); SendTradeHistoryToBack(); }
void OnTrade() { Update(true, true); SendTradeHistoryToBack(); }

//--- جابه‌جایی همه اجزای پنل با هم
void MovePanel(int dx, int dy)
{
   int total = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
   {
      string n = ObjectName(0, i, 0, -1);
      if(StringFind(n, P) != 0) continue;
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, ObjectGetInteger(0, n, OBJPROP_XDISTANCE) + dx);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, ObjectGetInteger(0, n, OBJPROP_YDISTANCE) + dy);
   }
   g_px += dx; g_py += dy;
   ChartRedraw();
}

//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lp, const double &dp, const string &sp)
{
   //--- کشیدن پنل با ماوس از روی هدر
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      int mx = (int)lp, my = (int)dp;
      bool down = (((uint)StringToInteger(sp)) & 1) != 0;
      if(down && !g_prevDown && !g_drag)
      {
         if(mx >= g_px && mx <= g_px + S(PW - 100) && my >= g_py && my <= g_py + S(HDR_H - 3))
         {
            g_drag = true; g_dx = mx - g_px; g_dy = my - g_py;
            ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
         }
         else if(g_pl_on && g_pl_drag == 0 && !InPanel(mx, my)) PlanDragStart(mx, my);
      }
      else if(down && g_pl_drag != 0 && !g_drag) PlanDragMove(mx, my);
      else if(!down && g_pl_drag != 0) PlanDragEnd();
      else if(down && g_drag)
      {
         int nx = mx - g_dx, ny = my - g_dy;
         int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
         int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
         nx = MathMax(0, MathMin(nx, MathMax(0, cw - S(PW))));
         ny = MathMax(0, MathMin(ny, MathMax(0, ch - S(HDR_H))));
         if(nx != g_px || ny != g_py) MovePanel(nx - g_px, ny - g_py);
      }
      else if(!down && g_drag)
      {
         g_drag = false;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
         SaveLayout();
      }
      g_prevDown = down;
      return;
   }
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      int ox = g_px, oy = g_py;
      ClampPanel();
      if(ox != g_px || oy != g_py){ SaveLayout(); Redraw(); }
      if(g_pl_on){ PlanLayout(); ChartRedraw(); }
      return;
   }

   if(id == CHARTEVENT_OBJECT_CLICK && StringFind(sp, PL) == 0)
   {
      string pk = StringSubstr(sp, StringLen(PL));
      if(pk == "bset" || pk == "bcan") ObjectSetInteger(0, sp, OBJPROP_STATE, false);
      if(pk == "bset"){ PlaceOrder(); Update(); Redraw(); }
      else if(pk == "bcan"){ CancelPlan(); Redraw(); }
      return;
   }

   if(StringFind(sp, P) != 0) return;
   string k = StringSubstr(sp, StringLen(P));

   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(StringFind(k, "btn_") == 0 || StringFind(k, "t_") == 0 || StringFind(k, "tr_") == 0 ||
         StringFind(k, "ac_") == 0 || StringFind(k, "px_") == 0 || StringFind(k, "pr_") == 0 || StringFind(k, "mt") == 0)
         ObjectSetInteger(0, sp, OBJPROP_STATE, false);

      if(k == "btn_close")
      {
         string removeWarning = "با حذف اکسپرت از چارت، پایش و اعمال قوانین پراپ متوقف می‌شود. ادامه می‌دهی؟";
         if(g_fullClosePending || g_protectionIssue != "")
            removeWarning = "هشدار مهم: عملیات حفاظتی کامل نشده یا خطای حفاظتی وجود دارد. حذف اکسپرت، تلاش‌های بعدی برای مدیریت/بستن معاملات را متوقف می‌کند. ابتدا وضعیت معاملات باز را بررسی کن. با این حال حذف شود؟";
         if(MessageBox(removeWarning, "PropFirmGuard Live", MB_YESNO | MB_ICONWARNING) == IDYES)
            ExpertRemove();
      }
      else if(k == "btn_min"){ g_min = !g_min; ClampPanel(); SaveLayout(); Redraw(); }
      else if(k == "btn_scale")
      {
         g_scale = (g_scale < 0.95) ? 1.0 : ((g_scale < 1.05) ? 1.15 : 0.9);
         ClampPanel(); SaveLayout(); Redraw();
      }
      else if(StringFind(k, "th") == 0)
      {
         int tix = (int)StringToInteger(StringSubstr(k, 2));
         if(tix >= 0 && tix < 6){ g_theme = tix; GVSet("theme", tix); SetPanelPalette(); ApplyChart(); Redraw(); }
      }
      else if(k == "btn_set"){ g_page = 1; Redraw(); }
      else if(k == "btn_back"){ g_page = 0; Redraw(); }
      else if(StringFind(k, "btn_tab") == 0)
      {
         g_tab = (int)MathMax(0, MathMin(4, StringToInteger(StringSubstr(k, 7))));
         Redraw();
      }
      else if(k == "float_toggle")
       {
          if(!s_floatEnabled && s_mfloat <= 0)
             Msg("برای فعال‌سازی، درصد ریسک شناور را در تنظیمات ریسک وارد کن.");
          else
          {
             s_floatEnabled = !s_floatEnabled;
             SaveSettings();
             Msg(s_floatEnabled ? "قانون ریسک شناور فعال شد." : "قانون ریسک شناور غیرفعال شد.");
          }
          Redraw();
       }
       else if(k == "btn_reset")
      {
         if(!TerminalInfoInteger(TERMINAL_CONNECTED))
         {
            Msg("برای شروع چالش تازه، ابتدا اتصال سرور را برقرار کن.");
            Redraw();
            return;
         }
         if(PositionsTotal() > 0 || OrdersTotal() > 0)
         {
            Msg("برای شروع چالش تازه، ابتدا تمام پوزیشن‌ها و سفارش‌های معلق را ببند.");
            Redraw();
            return;
         }
         if(MessageBox("این کار چالش فعلی را از همین لحظه و با بالانس فعلی شروع می‌کند. اگر می‌خواهی چالش قبلی را ادامه دهی، Cancel کن و Start Balance و Start Date را در ورودی‌های اکسپرت وارد کن.", "PropFirmGuard Live", MB_YESNO | MB_ICONWARNING) == IDYES)
         { ResetChallenge(); Update(); Redraw(); }
      }
      else if(k == "btn_def")
      {
         double fixedStartBalance = g_startBalance;
         LoadDefaults();
         s_alerts = false;
         s_account = fixedStartBalance;
         g_dayKey = 0;
         if(s_higher && !g_manualFreshStart) g_dayRefVerified = false;
         RefreshLiveReadiness();
         SaveSettings();
         SaveState();
         Update();
         Redraw();
      }
      else if(StringFind(k, "mt") == 0)
      {
         int mi = (int)StringToInteger(StringSubstr(k, 2));
         g_page = (mi == 0) ? 2 : ((mi == 1) ? 0 : 1);
         PW = (g_page == 2) ? PWT : PWM;
         g_sig = -1;
         ClampPanel(); SaveLayout();
         Redraw();
      }
      else if(k == "tr_minus"){ StepValue(-1); Redraw(); }
      else if(k == "tr_plus"){ StepValue(1); Redraw(); }
      else if(k == "tr_mode")
      {
         s_rmode = !s_rmode; SaveSettings();
         ObjectDelete(0, P + "e_tv");
         if(g_pl_on){ PlanCalc(); PlanLayout(); ChartRedraw(); }
         Redraw();
      }
      else if(k == "tr_cl" || k == "tr_cancel"){ CancelPlan(); Msg(""); Redraw(); }
      else if(k == "tr_buy"){ StartPlan(1, false); Redraw(); }
      else if(k == "tr_sell"){ StartPlan(-1, false); Redraw(); }
      else if(k == "tr_pbuy"){ StartPlan(1, true); Redraw(); }
      else if(k == "tr_psell"){ StartPlan(-1, true); Redraw(); }
      else if(k == "tr_set")
      {
         if(!g_pl_on) Msg("اول Buy یا Sell را بزن");
         else PlaceOrder();
         Update(); Redraw();
      }
      else if(StringFind(k, "pr_") == 0)
      {
         ulong tk = TicketAtRow((int)StringToInteger(StringSubstr(k, 3, 1)));
         if(tk != 0) g_sel = tk;
         Redraw();
      }
      else if(StringFind(k, "px_") == 0)
      {
         ulong tk = TicketAtRow((int)StringToInteger(StringSubstr(k, 3, 1)));
         if(tk != 0) ActClose(tk);
         Update(); Redraw();
      }
      else if(k == "ac_part"){ ActPartial(); Update(); Redraw(); }
      else if(k == "ac_tr"){ ActTR(); Update(); Redraw(); }
      else if(k == "ac_be"){ ActBE(); Update(); Redraw(); }
      else if(k == "ac_rf"){ ActRF(); Update(); Redraw(); }
      else if(StringFind(k, "t_") == 0)
      {
         string key = StringSubstr(k, 2);
         for(int i = 0; i < 10; i++)
            if(BKEY[i] == key)
            {
               BoolSet(i, !BoolGet(i));
               if(key == "higher")
               {
                  g_dayKey = 0;
                  if(s_higher) g_dayRefVerified = false;
               }
               if(key == "trail" || key == "higher") RefreshLiveReadiness();
               SaveSettings();
               if(key == "grid" || key == "tv") ApplyChart();
               Redraw();
               break;
            }
      }
   }
   else if(id == CHARTEVENT_OBJECT_ENDEDIT)
   {
      if(StringFind(k, "e_") != 0) return;
      string key = StringSubstr(k, 2);
      if(key == "account")
      {
         // Start capital is fixed from the challenge baseline and cannot be edited here.
         Update(); Redraw();
         return;
      }
      if(key == "tv")   // کادر مقدار (ریسک % یا لات) در صفحه معامله
      {
         string tx = NormNum(ObjectGetString(0, sp, OBJPROP_TEXT));
         double tv = StringToDouble(tx);
         if(StringLen(tx) > 0 && tv > 0)
         {
            if(s_rmode) s_riskpct = MathMax(0.01, MathMin(100.0, tv));
            else
            {
               double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
               s_lot = MathMax(mn, MathMin(mx, tv));
            }
            SaveSettings();
         }
         ObjectDelete(0, sp);
         if(g_pl_on){ PlanCalc(); PlanLayout(); ChartRedraw(); }
         Redraw();
         return;
      }
      for(int i = 0; i < 15; i++)
      {
         if(NKEY[i] != key) continue;
         if(key == "account") { Redraw(); return; } // سرمایه اولیه فقط با شروع/ریست چالش تغییر می‌کند.
         string txt = NormNum(ObjectGetString(0, sp, OBJPROP_TEXT));
         double v = StringToDouble(txt);
         bool ok = (StringLen(txt) > 0) && v >= NMIN[i] && v <= NMAX[i];
         if(ok)
         {
            if(NINT[i]) v = MathRound(v);
            NumSet(i, v);
            SaveSettings();
            
            
         }
         else Print("PropFirmGuard: مقدار نامعتبر برای ", key);
         Update();
         Redraw();   // نمایش مقدار نهایی (یا برگرداندن مقدار قبلی)
         break;
      }
   }
}
//+------------------------------------------------------------------+
