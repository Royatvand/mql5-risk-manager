//+------------------------------------------------------------------+
//|  ATLAS.mq5  v6.60 -  شبیه ساز و پایشگر قوانین پراپ با پنل فارسی |
//|  پنل شناور، تم‌های TradingView، مدیریت سرمایه و پلن معامله روی چارت |
//+------------------------------------------------------------------+
#property copyright "ATLAS"
#property link      "https://chartmasters.top"
#property version   "6.60"
#property description "پایشگر قوانین پراپ (فقط هشدار، بدون بستن خودکار یا قفل دسترسی)"

#include <Trade\Trade.mqh>
CTrade trade;

//--- حالت‌های شروع/ورود به فاز چالش (معاملات قدیمی)
enum ENUM_PHASE_MODE
  {
   PHASE_FRESH           = 0, // چالش تازه (از الان)
   PHASE_INCLUDE_HISTORY = 1, // احتساب معاملات قدیمی (تاریخچه)
   PHASE_CARRYOVER       = 2  // فاز جدید با پوزیشن‌های باز فعلی
  };

//--- سیاست Stop Loss برای سفارش‌های پنل
enum ENUM_PANEL_NOSL
  {
   PANEL_SL_REQUIRED = 0, // سفارش پنل فقط با SL مجاز
   PANEL_SL_ALLOW    = 1  // اجازه ثبت سفارش بدون SL از پنل (لات ثابت + هشدار)
  };

//--- سیاست Stop Loss برای معاملات خارجی (دستی/موبایل/اکسپرت دیگر یا حذف SL)
enum ENUM_EXT_NOSL
  {
   EXT_NOSL_IGNORE   = 0, // بدون توجه (فقط در Balance/Equity حساب می‌شود)
   EXT_NOSL_GRACE    = 1, // مهلت ثانیه‌ای، بعد هشدار قرمز (بدون بستن)
   EXT_NOSL_WARN_NOW = 2  // هشدار قرمز فوری روی پنل (بدون بستن)
  };

//--- مقادیر پیش‌فرض (بعد از اجرا همه از داخل پنل قابل تغییرند)
input double InpAccountSize      = 100000;  // (فقط برای سازگاری) سرمایه از بالانس شروع چالش گرفته می‌شود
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
input bool   InpAutoClose        = false;   // (غیرفعال - اطلس فقط هشدار می‌دهد و معامله‌ای نمی‌بندد)
input bool   InpUnblockNextDay   = true;    // پاک‌کردن هشدار نقض روزانه در روز بعد
input bool   InpStopOnPass       = true;    // نگه‌داشتن نشان قبولی پس از رسیدن به تارگت (فقط هشدار)
input double InpWarnPct          = 70.0;    // هشدار در این درصد از حد مجاز
input bool   InpAlerts           = true;    // هشدار Alert
input double InpCommPerLot       = 0.0;     // کمیسیون تخمینی رفت‌وبرگشت به ازای هر لات (اختیاری)
input int    InpSlippage         = 30;      // حداکثر اسلیپیج سفارش‌ها (پوینت)
input bool   InpApplyInputsOnAttach = false; // اعمال اجباری ورودی‌ها روی تنظیمات ذخیره‌شده پنل
input ENUM_PHASE_MODE InpPhaseMode = PHASE_FRESH; // نحوه برخورد با معاملات قدیمی هنگام شروع چالش
input datetime InpHistoryFromDate  = 0;     // شروع تاریخچه برای Include History (0 = کل تاریخچه)
input double InpHistPeakOverride   = 0.0;   // Peak Equity دقیق پراپ برای Include History (0 = تخمینی)
input ENUM_PANEL_NOSL InpPanelNoSL = PANEL_SL_REQUIRED; // قانون Stop Loss سفارش‌های پنل
input ENUM_EXT_NOSL InpExtNoSLMode = EXT_NOSL_GRACE;    // قانون Stop Loss معاملات خارجی (فقط هشدار)
input int    InpExtNoSLGraceSec    = 5;     // مهلت گذاشتن SL قبل از هشدار قرمز (ثانیه)
input long   InpMagic            = 5150150; // مجیک نامبر معاملات پنل

//--- تنظیمات زنده (قابل ویرایش از پنل)
double s_account, s_daily, s_max, s_target, s_mindays, s_maxdays, s_reset, s_warn, s_mfloat, s_mtrade;
double s_riskpct = 1.0, s_lot = 0.10, s_rr = 2.0, s_atrm = 1.0, s_part = 10;
bool   s_trailing, s_higher, s_auto, s_unblock, s_stop, s_alerts, s_grid, s_tv;
bool   s_rmode = true, s_rbase = false, s_floatEnabled = false;
int    s_phaseMode = PHASE_FRESH;
int    s_panelNoSL = PANEL_SL_REQUIRED;
int    s_extNoSLMode = EXT_NOSL_GRACE;
int    s_extNoSLGraceSec = 5;
bool   g_pl_slOn = true;

string NKEY[16] = {"account","daily","max","target","mindays","maxdays","reset","warn","mfloat","mtrade",
                   "riskpct","lot","rr","atrm","part","back"};
string NLBL[16] = {"سرمایه اولیه (بالانس شروع چالش)","حداکثر زیان روزانه %","حداکثر افت کل %","تارگت سود %",
                   "حداقل روز معاملاتی","مهلت چالش به روز (0=نامحدود)","ساعت ریست روز (وقت سرور)",
                   "هشدار در % از حد مجاز","حداکثر ریسک شناور % (0=خاموش)","حداکثر ریسک هر معامله % (0=خاموش)",
                   "ریسک هر معامله %","حجم ثابت (Lot)","نسبت R/R پیش‌فرض","فاصله SL پیش‌فرض (× ATR)","درصد بستن بخشی (دکمه %)","روز سپری‌شده از شروع چالش"};
double NMIN[16] = {1,0,0,0,0,0,0,1,0,0, 0.01,0.0001,0.5,0.2,1,0};
double NMAX[16] = {1e9,100,100,1000,365,3650,23,99,100,100, 100,1000,20,10,100,3650};
bool   NINT[16] = {false,false,false,false,true,true,true,false,false,false, false,false,false,false,true,true};

string BKEY[10] = {"trail","higher","auto","unblock","stop","alerts","grid","tv","rmode","rbase"};
string BLBL[10] = {"افت کل شناور (Trailing)","مبنای روز: بیشتر از بالانس و اکوییتی","حالت پایش (بدون بستن خودکار)",
                   "پاک‌کردن هشدار روزانه فردا","نشان قبولی پس از تارگت (فقط هشدار)","هشدار صوتی (Alert)",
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
double CGVGet(string n, double def);
void   CGVSet(string n, double v);
string AccountScope();
string ToBase36(ulong v);
int    AccountDigits();
bool   IsFloatRiskActive();
void   SetFillingFor(string sym);
void   PruneTrailingKeys();
bool   ParseStrictDouble(string raw, double &out);

ENUM_CHART_PROPERTY_INTEGER CP[13] = {CHART_COLOR_BACKGROUND, CHART_COLOR_FOREGROUND, CHART_COLOR_GRID,
   CHART_COLOR_CHART_UP, CHART_COLOR_CHART_DOWN, CHART_COLOR_CHART_LINE, CHART_COLOR_CANDLE_BULL,
   CHART_COLOR_CANDLE_BEAR, CHART_COLOR_VOLUME, CHART_COLOR_BID, CHART_COLOR_ASK, CHART_COLOR_LAST,
   CHART_COLOR_STOP_LEVEL};
ENUM_CHART_PROPERTY_INTEGER OP[4] = {CHART_SHOW_GRID, CHART_SHOW_ASK_LINE, CHART_SHOW_PERIOD_SEP, CHART_MODE};

//--- وضعیت چالش
string   P, PS, PC;       // P: تنظیمات مشترک حساب، PS: وضعیت چالش، PC: تنظیمات ظاهری چارت
bool     g_accountReady = false;
double   g_dayRef, g_peak, g_startBalance;
datetime g_start, g_dayKey;
int      g_blocked = 0;   // 0 آزاد، 1 هشدار نقض روزانه، 2 هشدار نقض افت کل، 3 موفق، 4 پایان مهلت
bool     g_passed = false;
bool     g_dayRefEst = false;      // true وقتی مرجع روزانه به‌صورت تخمینی بازسازی شده
bool     g_peakEst = false;        // true وقتی پیک تاریخی تخمینی است
bool     g_cashflowWarn = false;   // هشدار واریز/برداشت/کردیت حین چالش
double   g_lastCashflowToday = 0;
datetime g_lastPersistTouch = 0;
datetime g_lastDayStatsTime = 0;
int      g_page = 0;      // 0 پنل اصلی، 1 تنظیمات
int      g_tab  = 0;      // تب تنظیمات
bool     g_warnDaily = false, g_warnTotal = false, g_warnRisk = false;
bool     g_warnCalcErr = false, g_historyError = false;
double   g_carryFloating = 0.0;
bool     g_histBreachWarn = false;
string   g_histBreachText = "";
ulong    g_noSLIds[];
ulong    g_noSLFirstMs[];
int      g_noSLActiveCount = 0;
bool     g_noSLGraceExpired = false;
int      g_noSLMinGraceLeft = 0;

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
bool     g_fresh = false, g_recovering = false;
int      g_atr = INVALID_HANDLE;
ulong    g_sel = 0;

//--- مقادیر محاسبه‌شده
double c_bal, c_eq, c_credit, c_dailyLimit, c_dailyLoss, c_dailyLeft, c_floor, c_ddUsed, c_ddLimit, c_ddRatio;
double c_target, c_profit, c_pRatio, c_totalRisk, c_slPnl;
int    c_noSL, c_riskErr, c_tdays, c_elapsed;
string c_cur;

const int    PWM    = 380;     // عرض پنل وضعیت و تنظیمات
const int    PWT    = 250;     // عرض پنل معامله (جمع‌وجور)
int          PW     = 380;     // عرض فعلی پنل (قبل از اعمال مقیاس)
int          g_bfs  = 9;       // اندازه فونت دکمه‌ها
const int    HDR_H  = 42;      // ارتفاع هدر
const string FONT   = "Tahoma";
const string FONT_B = "Tahoma Bold";

//--- رنگ‌های پنل (با تم تغییر می‌کنند)
color COL_BG     = C'11,16,26';
color COL_BORDER = C'62,84,118';
color COL_HDR    = C'19,29,46';
color COL_CARD   = C'20,29,43';
color COL_CARD2  = C'17,25,38';
color COL_CBORD  = C'36,50,74';
color COL_TRACK  = C'8,12,20';
color COL_TXT    = C'236,243,253';
color COL_MUTED  = C'140,157,184';
color COL_BTN    = C'41,98,255';
color COL_BTN2   = C'44,60,84';
color COL_TICK   = C'215,225,242';
color COL_FIELD  = C'8,12,20';
color cUp = C'50,205,50', cDown = C'255,99,71', cWarn = C'255,152,0', cInfo = C'41,98,255';
color cOn = C'27,112,83', cOff = C'111,59,65', cTgt = C'96,165,250';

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
   color bg = TH_BG[t], fg = TH_FG[t];
   g_light = Lum(bg) > 140;
   cUp = TH_UP[t]; cDown = TH_DN[t]; cWarn = C'255,152,0'; cInfo = C'41,98,255';
   color pbg = g_light ? Mix(bg, clrBlack, 0.03) : Mix(bg, clrWhite, 0.04);
   COL_BG     = pbg;
   COL_BORDER = Mix(pbg, fg, 0.32);
   COL_HDR    = Mix(pbg, fg, 0.08);
   COL_CARD   = Mix(pbg, fg, 0.06);
   COL_CARD2  = Mix(pbg, fg, 0.035);
   COL_CBORD  = Mix(pbg, fg, 0.16);
   COL_TRACK  = g_light ? Mix(pbg, fg, 0.12) : Mix(pbg, clrBlack, 0.4);
   COL_TXT    = g_light ? fg : Mix(fg, clrWhite, 0.55);
   COL_MUTED  = Mix(pbg, fg, g_light ? 0.70 : 0.75);
   COL_BTN    = C'41,98,255';
   COL_BTN2   = Mix(pbg, fg, 0.14);
   COL_TICK   = COL_TXT;
   COL_FIELD  = g_light ? clrWhite : COL_TRACK;
   cOn        = Mix(cUp, clrBlack, 0.30);
   cOff       = Mix(cDown, clrBlack, 0.30);
   cTgt       = g_light ? C'41,98,255' : C'96,165,250';
   if(!g_light)   // پالت پنل: بنفش-نیلی تیره، کارت‌های روشن‌تر، سبز مرواریدی و قرمز صورتی
   {
      COL_BG    = C'18,19,28';   COL_BORDER = C'38,38,56';  COL_HDR   = C'19,19,33';
      COL_CARD  = C'37,36,53';   COL_CARD2  = C'33,33,49';  COL_CBORD = C'46,45,66';
      COL_TRACK = C'18,19,28';   COL_FIELD  = C'18,19,28';  COL_BTN2  = C'57,59,77';
      COL_TXT   = C'236,238,245'; COL_MUTED = C'155,158,178'; COL_TICK = C'236,238,245';
      cUp = C'48,189,146'; cDown = C'224,72,104';
      cOn = C'27,112,83';  cOff = C'111,59,65';
   }
}

//--- ذخیره رنگ‌های اولیه چارت (فقط یک بار، قبل از اولین تغییر)
void SaveOriginals()
{
   if(PC == "" || GlobalVariableCheck(PC + "oc_s")) return;
   for(int i = 0; i < 13; i++) CGVSet("oc" + IntegerToString(i), (double)ChartGetInteger(0, CP[i]));
   for(int i = 0; i < 4; i++)  CGVSet("oo" + IntegerToString(i), (double)ChartGetInteger(0, OP[i]));
   CGVSet("oc_s", 1);
}
void DeleteOriginals()
{
   if(PC == "") return;
   for(int i = 0; i < 13; i++) GlobalVariableDel(PC + "oc" + IntegerToString(i));
   for(int i = 0; i < 4; i++)  GlobalVariableDel(PC + "oo" + IntegerToString(i));
   GlobalVariableDel(PC + "oc_s");
}
void RestoreOptions()
{
   if(PC == "" || !GlobalVariableCheck(PC + "oc_s")) return;
   for(int i = 0; i < 4; i++) ChartSetInteger(0, OP[i], (long)CGVGet("oo" + IntegerToString(i), 0));
}
void RestoreOriginals()
{
   if(PC == "" || !GlobalVariableCheck(PC + "oc_s")) return;
   for(int i = 0; i < 13; i++) ChartSetInteger(0, CP[i], (long)CGVGet("oc" + IntegerToString(i), 0));
   RestoreOptions();
}

//--- اعمال تم روی چارت متاتریدر
void ApplyChart()
{
   if(g_theme <= 0)
   {
      RestoreOriginals();
      ChartSetInteger(0, CHART_SHOW_GRID, s_grid);
      if(s_tv)
      {
         ChartSetInteger(0, CHART_SHOW_ASK_LINE, false);
         ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, false);
         ChartSetInteger(0, CHART_MODE, CHART_CANDLES);
      }
      ChartRedraw();
      return;
   }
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
      ChartSetInteger(0, CHART_SHOW_ASK_LINE,   (long)CGVGet("oo1", 0));
      ChartSetInteger(0, CHART_SHOW_PERIOD_SEP, (long)CGVGet("oo2", 0));
      ChartSetInteger(0, CHART_MODE,            (long)CGVGet("oo3", CHART_CANDLES));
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
string ToBase36(ulong v)
{
   if(v == 0) return "0";
   string chars = "0123456789abcdefghijklmnopqrstuvwxyz";
   string out = "";
   while(v > 0)
   {
      int idx = (int)(v % 36);
      out = StringSubstr(chars, idx, 1) + out;
      v /= 36;
   }
   return out;
}

double SafeGVGet(string fullKey, double def)
{
   if(fullKey == "" || StringLen(fullKey) > 63) return def;
   return GlobalVariableCheck(fullKey) ? GlobalVariableGet(fullKey) : def;
}
bool SafeGVSet(string fullKey, double v)
{
   if(fullKey == "" || StringLen(fullKey) > 63)
   {
      Print("ATLAS: GV key exceeds 63 chars or empty: ", StringLen(fullKey));
      return false;
   }
   if(!MathIsValidNumber(v)) return false;
   if(GlobalVariableSet(fullKey, v) == 0)
   {
      Print("ATLAS: failed to save GV ", fullKey, " err=", GetLastError());
      return false;
   }
   return true;
}

double GVGet(string n, double def){ return (P == "") ? def : SafeGVGet(P + n, def); }
void   GVSet(string n, double v){ if(P != "") SafeGVSet(P + n, v); }

// State is isolated by both broker company and server, not just account login.
double SGVGet(string n, double def){ return (PS == "") ? def : SafeGVGet(PS + n, def); }
void   SGVSet(string n, double v){ if(PS != "") SafeGVSet(PS + n, v); }

// Chart-local UI state (panel position, scale, minimize, theme, original chart colors).
double CGVGet(string n, double def){ return (PC == "") ? def : SafeGVGet(PC + n, def); }
void   CGVSet(string n, double v){ if(PC != "") SafeGVSet(PC + n, v); }

// 64-bit FNV-1a encoded in compact base36 so every GV key stays well within MT5's 63-char limit.
string AccountScope()
{
   string identity = AccountInfoString(ACCOUNT_COMPANY) + "|" + AccountInfoString(ACCOUNT_SERVER);
   ulong hash = 14695981039346656037;
   for(int i = 0; i < StringLen(identity); i++)
      hash = (hash ^ (ulong)StringGetCharacter(identity, i)) * 1099511628211;
   return ToBase36(hash);
}

int AccountDigits()
{
   string cur = AccountInfoString(ACCOUNT_CURRENCY);
   if(cur == "BTC" || cur == "ETH") return 6;
   if(cur == "JPY" || cur == "KRW" || cur == "HUF") return 0;
   return 2;
}

double RiskTolerance(double lim)
{
   return MathMax(lim * 0.001, MathPow(10.0, -AccountDigits()));
}

bool IsFloatRiskActive()
{
   return (s_floatEnabled && s_mfloat > 0);
}

string LegacyAccountScope()
{
   string server = AccountInfoString(ACCOUNT_SERVER);
   string identity = AccountInfoString(ACCOUNT_COMPANY) + "|" + server;
   ulong hash = 0;
   for(int i = 0; i < StringLen(identity); i++)
      hash = (hash * 131 + (ulong)StringGetCharacter(identity, i)) % 2147483647;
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

double ClampSetting(int i, double v)
{
   if(!MathIsValidNumber(v)) return NumGet(i);
   v = MathMax(NMIN[i], MathMin(NMAX[i], v));
   if(NINT[i]) v = MathRound(v);
   return v;
}

void LoadDefaults()
{
   s_account=InpAccountSize; s_daily=InpDailyLossPct; s_max=InpMaxLossPct; s_target=InpProfitTargetPct;
   s_mindays=InpMinTradingDays; s_maxdays=InpMaxDays; s_reset=InpResetHour; s_warn=InpWarnPct;
   s_mfloat=InpMaxFloatRiskPct; s_mtrade=InpMaxTradeRiskPct;
   s_trailing=InpTrailing; s_higher=InpDailyFromHigher; s_auto=false; // Monitor-only: never auto-closes
   s_unblock=InpUnblockNextDay; s_stop=InpStopOnPass; s_alerts=InpAlerts;
   s_grid=true; s_tv=true;
   s_riskpct=1.0; s_lot=0.10; s_rr=2.0; s_atrm=1.0; s_part=10; s_rmode=true; s_rbase=false;
   s_phaseMode = (int)InpPhaseMode;
   if(s_phaseMode < 0 || s_phaseMode > 2) s_phaseMode = PHASE_FRESH;
   s_panelNoSL = (int)InpPanelNoSL;
   if(s_panelNoSL < 0 || s_panelNoSL > 1) s_panelNoSL = PANEL_SL_REQUIRED;
   s_extNoSLMode = (int)InpExtNoSLMode;
   if(s_extNoSLMode < 0 || s_extNoSLMode > 2) s_extNoSLMode = EXT_NOSL_GRACE;
   s_extNoSLGraceSec = (int)MathMax(0, MathMin(300, InpExtNoSLGraceSec));
   for(int i=0;i<15;i++) NumSet(i, ClampSetting(i, NumGet(i)));
   s_floatEnabled = (s_mfloat > 0);
}
void SaveSettings()
{
   for(int i=0;i<15;i++) GVSet("s_"+NKEY[i], NumGet(i));
   for(int i=0;i<10;i++) GVSet("s_"+BKEY[i], BoolGet(i) ? 1 : 0);
   GVSet("s_floatEnabled", s_floatEnabled ? 1 : 0);
   GVSet("s_phMode", s_phaseMode);
   GVSet("s_pNoSL", s_panelNoSL);
   GVSet("s_eNoSL", s_extNoSLMode);
   GVSet("s_eGrace", s_extNoSLGraceSec);
   GVSet("s_inited", 1);
}
void LoadSettings()
{
   LoadDefaults();
   if(InpApplyInputsOnAttach || !GlobalVariableCheck(P+"s_inited"))
   {
      SaveSettings();
      return;
   }
   for(int i=0;i<15;i++)
   {
      double raw = GVGet("s_"+NKEY[i], NumGet(i));
      NumSet(i, ClampSetting(i, raw));
   }
   for(int i=0;i<10;i++) BoolSet(i, GVGet("s_"+BKEY[i], BoolGet(i) ? 1 : 0) > 0.5);
   s_auto = false; // Golden principle: monitor & warn only, never auto-close
   s_floatEnabled = (GVGet("s_floatEnabled", s_mfloat > 0 ? 1 : 0) > 0.5) && (s_mfloat > 0);
   s_phaseMode = (int)MathMax(0, MathMin(2, MathRound(GVGet("s_phMode", s_phaseMode))));
   s_panelNoSL = (int)MathMax(0, MathMin(1, MathRound(GVGet("s_pNoSL", s_panelNoSL))));
   s_extNoSLMode = (int)MathMax(0, MathMin(2, MathRound(GVGet("s_eNoSL", s_extNoSLMode))));
   s_extNoSLGraceSec = (int)MathMax(0, MathMin(300, MathRound(GVGet("s_eGrace", s_extNoSLGraceSec))));
}

void SaveState()
{
   SGVSet("start", (double)g_start);
   SGVSet("startBal", g_startBalance);
   SGVSet("dayKey", (double)g_dayKey);
   SGVSet("dayRef", g_dayRef);
   SGVSet("dayRefEst", g_dayRefEst ? 1 : 0);
   SGVSet("peak", g_peak);
   SGVSet("peakEst", g_peakEst ? 1 : 0);
   SGVSet("blocked", g_blocked);
   SGVSet("passed", g_passed ? 1 : 0);
   SGVSet("carryFl", g_carryFloating);
   SGVSet("histBr", g_histBreachWarn ? 1 : 0);
   SGVSet("wD", g_warnDaily ? 1 : 0);
   SGVSet("wT", g_warnTotal ? 1 : 0);
   SGVSet("wR", g_warnRisk ? 1 : 0);
   SGVSet("cfW", g_cashflowWarn ? 1 : 0);
}
void LoadState()
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   g_start = (datetime)SGVGet("start", (double)TimeCurrent());
   if(g_start <= 0) g_start = TimeCurrent();

   if(GlobalVariableCheck(PS+"startBal"))
      g_startBalance = SGVGet("startBal", bal);
   else if(GlobalVariableCheck(PS+"startBalance"))
   {
      g_startBalance = SGVGet("startBalance", bal);
      SGVSet("startBal", g_startBalance);
   }
   else
   {
      // Legacy fallback: try reconstructing balance at g_start from deal history (ATL-47).
      double recon = bal;
      datetime nowSrv = TimeTradeServer();
      if(nowSrv <= 0) nowSrv = TimeCurrent();
      if(HistorySelect(g_start, nowSrv + 86400))
      {
         double sum = 0;
         for(int i = 0; i < HistoryDealsTotal(); i++)
         {
            ulong t = HistoryDealGetTicket(i);
            if(t == 0) continue;
            datetime dTime = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
            if(dTime < g_start) continue;
            long dt = HistoryDealGetInteger(t, DEAL_TYPE);
            if(dt == DEAL_TYPE_CREDIT) continue;
            sum += HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
                 + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
         }
         recon = bal - sum;
      }
      g_startBalance = (recon > 0) ? recon : bal;
      SGVSet("startBal", g_startBalance);
   }
   if(!MathIsValidNumber(g_startBalance) || g_startBalance <= 0) g_startBalance = MathMax(bal, 0.0);
   s_account = g_startBalance;

   g_dayKey    = (datetime)SGVGet("dayKey", 0);
   g_dayRef    = SGVGet("dayRef", bal);
   if(!MathIsValidNumber(g_dayRef) || g_dayRef <= 0) g_dayRef = bal;
   g_dayRefEst = SGVGet("dayRefEst", 0) > 0.5;
   g_peak      = SGVGet("peak", MathMax(bal, eq));
   if(!MathIsValidNumber(g_peak) || g_peak <= 0) g_peak = MathMax(bal, eq);
   g_peakEst   = SGVGet("peakEst", 0) > 0.5;
   g_blocked   = (int)SGVGet("blocked", 0);
   if(g_blocked < 0 || g_blocked > 4) g_blocked = 0;
   g_passed    = (SGVGet("passed", (g_blocked == 3) ? 1 : 0) > 0.5);
   g_carryFloating = SGVGet("carryFl", 0.0);
   if(!MathIsValidNumber(g_carryFloating)) g_carryFloating = 0.0;
   g_histBreachWarn = SGVGet("histBr", 0) > 0.5;
   if(g_histBreachWarn && g_histBreachText == "") g_histBreachText = "هشدار: افت تاریخی در تاریخچه";
   g_warnDaily = SGVGet("wD", 0) > 0.5;
   g_warnTotal = SGVGet("wT", 0) > 0.5;
   g_warnRisk  = SGVGet("wR", 0) > 0.5;
   g_cashflowWarn = SGVGet("cfW", 0) > 0.5;
}

double TotalFloatingPL()
{
   double sum = 0.0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      sum += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return sum;
}

string PhaseModeName(int m)
{
   if(m == PHASE_INCLUDE_HISTORY) return "Include Hist";
   if(m == PHASE_CARRYOVER)       return "Carryover";
   return "Fresh";
}

string ExtNoSLName(int m)
{
   if(m == EXT_NOSL_IGNORE)   return "بی‌توجه (IGNORE)";
   if(m == EXT_NOSL_WARN_NOW) return "هشدار فوری";
   return "مهلت " + IntegerToString(s_extNoSLGraceSec) + "s";
}

//--- پیاده‌سازی سه حالت شروع/ورود به فاز چالش (Fresh / Include History / Carryover)
//    اصل کلی: بدون HOLD، بدون بلاک، بدون بستن خودکار؛ مقادیر تخمینی با EST مشخص می‌شوند.
void ResetChallenge()
{
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eqNoCredit = AccountInfoDouble(ACCOUNT_EQUITY) - AccountInfoDouble(ACCOUNT_CREDIT);

   g_blocked = 0;
   g_passed = false;
   g_warnDaily = g_warnTotal = g_warnRisk = g_warnCalcErr = g_cashflowWarn = false;
   g_histBreachWarn = false;
   g_histBreachText = "";
   g_carryFloating = 0.0;
   g_lastCashflowToday = 0.0;
   g_lastDayStatsTime = 0;
   g_dayRefEst = false;
   g_peakEst = false;

   if(s_phaseMode == PHASE_CARRYOVER)
   {
      g_start = now;
      g_startBalance = bal;
      g_carryFloating = TotalFloatingPL();
      g_dayKey = 0;
      g_dayRef = s_higher ? MathMax(bal, eqNoCredit) : bal;
      g_peak = MathMax(bal, eqNoCredit);
      g_fresh = true;
      SGVSet("dayEq", MathMax(bal, eqNoCredit));
      SGVSet("dayEqKey", 0);
      Msg("فاز Carryover شروع شد (شناور فعلی تفکیک شد)");
   }
   else if(s_phaseMode == PHASE_INCLUDE_HISTORY)
   {
      datetime fromT = (InpHistoryFromDate > 0 && InpHistoryFromDate <= now) ? InpHistoryFromDate : 0;
      bool histOK = HistorySelect(fromT, now + 86400);
      double totalTrade = 0.0, cfPre = 0.0, cfPost = 0.0;
      datetime firstTradeTime = 0;
      if(histOK)
      {
         int total = HistoryDealsTotal();
         for(int i = 0; i < total; i++)
         {
            ulong t = HistoryDealGetTicket(i);
            if(t == 0) continue;
            long dt = HistoryDealGetInteger(t, DEAL_TYPE);
            if(dt != DEAL_TYPE_BUY && dt != DEAL_TYPE_SELL) continue;
            datetime dTime = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
            if(fromT > 0 && dTime < fromT) continue;
            if(firstTradeTime == 0 || dTime < firstTradeTime) firstTradeTime = dTime;
         }
         for(int i = 0; i < total; i++)
         {
            ulong t = HistoryDealGetTicket(i);
            if(t == 0) continue;
            long dt = HistoryDealGetInteger(t, DEAL_TYPE);
            if(dt == DEAL_TYPE_CREDIT) continue;
            datetime dTime = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
            if(fromT > 0 && dTime < fromT) continue;
            double delta = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
                         + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
            if(dt == DEAL_TYPE_BUY || dt == DEAL_TYPE_SELL)
               totalTrade += delta;
            else if(IsCashflowDealType(dt))
            {
               if(firstTradeTime == 0 || dTime <= firstTradeTime) cfPre += delta;
               else cfPost += delta;
            }
         }
         // Keep initial account funding (deposits at/before first trade) as starting balance when full history is selected.
         double startBal = bal - totalTrade - cfPre - cfPost;
         if(fromT == 0 || startBal <= 1e-6)
            startBal = bal - totalTrade - cfPost;
         if(startBal <= 0) startBal = bal;
         g_start = (firstTradeTime > 0) ? firstTradeTime : (fromT > 0 ? fromT : now);
         g_startBalance = startBal;

         double curBal = startBal;
         double peakBal = MathMax(startBal, eqNoCredit);
         double maxDDSeen = 0.0;
         datetime maxDDBreachDay = 0;
         double ddLimit = (s_max > 0) ? (startBal * s_max / 100.0) : 0.0;
         double dailyLimit = (s_daily > 0) ? (startBal * s_daily / 100.0) : 0.0;
         datetime curDay = 0;
         double curDayStartBal = startBal;
         bool anyDailyBreach = false;
         for(int i = 0; i < total; i++)
         {
            ulong t = HistoryDealGetTicket(i);
            if(t == 0) continue;
            long dt = HistoryDealGetInteger(t, DEAL_TYPE);
            if(dt != DEAL_TYPE_BUY && dt != DEAL_TYPE_SELL) continue;
            datetime dTime = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
            if(fromT > 0 && dTime < fromT) continue;
            datetime dKey = DayStart(dTime);
            if(dKey != curDay){ curDay = dKey; curDayStartBal = curBal; }
            double delta = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
                         + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
            curBal += delta;
            if(curBal > peakBal) peakBal = curBal;
            double refTop = s_trailing ? peakBal : startBal;
            double dd = MathMax(0.0, refTop - curBal);
            if(dd > maxDDSeen){ maxDDSeen = dd; maxDDBreachDay = dTime; }
            if(dailyLimit > 0 && (curDayStartBal - curBal) >= dailyLimit) anyDailyBreach = true;
         }

         if(InpHistPeakOverride > 0)
         {
            g_peak = MathMax(InpHistPeakOverride, eqNoCredit);
            g_peakEst = false;
         }
         else
         {
            g_peak = MathMax(peakBal, eqNoCredit);
            g_peakEst = true;
         }

         if(ddLimit > 0 && maxDDSeen >= ddLimit)
         {
            g_histBreachWarn = true;
            g_histBreachText = "هشدار تاریخی: افت کل در تاریخچه رد شده (" + TimeToString(maxDDBreachDay, TIME_DATE) + ")";
         }
         else if(anyDailyBreach)
         {
            g_histBreachWarn = true;
            g_histBreachText = "هشدار تاریخی: حد روزانه قبلاً لمس شده (فقط اطلاع)";
         }

         datetime ds = DayStart(now);
         double dBal = bal, dCf = 0.0;
         if(BalAtDayStart(ds, dBal, dCf))
         {
            g_dayKey = ds;
            g_dayRef = dBal;
            g_dayRefEst = s_higher;
            if(MathAbs(dCf) > 1e-6){ g_cashflowWarn = true; g_lastCashflowToday = dCf; }
         }
         else
         {
            g_dayKey = 0;
            g_dayRef = s_higher ? MathMax(bal, eqNoCredit) : bal;
            g_dayRefEst = true;
         }
         g_fresh = false;
         SGVSet("dayEq", g_dayRef);
         SGVSet("dayEqKey", (double)g_dayKey);
         if(g_histBreachWarn) Msg(g_histBreachText);
         else Msg("تاریخچه معاملات قدیمی لحاظ شد (EST)");
      }
      else
      {
         g_start = now;
         g_startBalance = bal;
         g_dayKey = 0;
         g_dayRef = s_higher ? MathMax(bal, eqNoCredit) : bal;
         g_dayRefEst = true;
         g_peak = MathMax(bal, eqNoCredit);
         g_peakEst = true;
         g_historyError = true;
         g_fresh = true;
         Msg("خطای خواندن تاریخچه؛ مبنا تخمینی ثبت شد");
      }
   }
   else
   {
      g_start = now;
      g_startBalance = bal;
      g_dayKey = 0;
      g_dayRef = s_higher ? MathMax(bal, eqNoCredit) : bal;
      g_fresh = true;
      g_peak = MathMax(bal, eqNoCredit);
      SGVSet("dayEq", MathMax(bal, eqNoCredit));
      SGVSet("dayEqKey", 0);
      Msg("چالش تازه از بالانس فعلی شروع شد");
   }
   s_account = g_startBalance;
   SaveState();
}

//--- پایش معاملات بدون SL (دستی/موبایل/اکسپرت دیگر + پندینگ‌ها) — فقط هشدار، هیچ بستن خودکاری!
void UpdateNoSLTracker()
{
   g_noSLActiveCount = 0;
   g_noSLGraceExpired = false;
   g_noSLMinGraceLeft = 0;
   if(s_extNoSLMode == EXT_NOSL_IGNORE)
   {
      ArrayResize(g_noSLIds, 0);
      ArrayResize(g_noSLFirstMs, 0);
      return;
   }

   ulong aliveIds[];
   ulong nowMs = GetTickCount64();
   int aCount = 0;

   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetDouble(POSITION_SL) > 0) continue;
      ArrayResize(aliveIds, aCount + 1, 32);
      aliveIds[aCount++] = t;
   }
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetDouble(ORDER_SL) > 0) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot == ORDER_TYPE_BUY_LIMIT || ot == ORDER_TYPE_SELL_LIMIT ||
         ot == ORDER_TYPE_BUY_STOP  || ot == ORDER_TYPE_SELL_STOP  ||
         ot == ORDER_TYPE_BUY_STOP_LIMIT || ot == ORDER_TYPE_SELL_STOP_LIMIT)
      {
         ArrayResize(aliveIds, aCount + 1, 32);
         aliveIds[aCount++] = (t | ((ulong)1 << 63));
      }
   }

   g_noSLActiveCount = aCount;
   if(aCount == 0)
   {
      ArrayResize(g_noSLIds, 0);
      ArrayResize(g_noSLFirstMs, 0);
      return;
   }

   ulong newIds[];
   ulong newMs[];
   ArrayResize(newIds, aCount);
   ArrayResize(newMs, aCount);
   ulong graceMs = (ulong)MathMax(0, s_extNoSLGraceSec) * 1000;
   int minLeft = s_extNoSLGraceSec;

   for(int i = 0; i < aCount; i++)
   {
      ulong id = aliveIds[i];
      ulong seen = nowMs;
      for(int j = 0; j < ArraySize(g_noSLIds); j++)
         if(g_noSLIds[j] == id){ seen = g_noSLFirstMs[j]; break; }
      newIds[i] = id;
      newMs[i] = seen;

      if(s_extNoSLMode == EXT_NOSL_WARN_NOW || graceMs == 0)
         g_noSLGraceExpired = true;
      else
      {
         ulong elapsed = (nowMs >= seen) ? (nowMs - seen) : 0;
         if(elapsed >= graceMs)
            g_noSLGraceExpired = true;
         else
         {
            int left = (int)MathCeil((double)(graceMs - elapsed) / 1000.0);
            if(left < minLeft) minLeft = left;
         }
      }
   }
   ArrayResize(g_noSLIds, aCount);
   ArrayResize(g_noSLFirstMs, aCount);
   for(int i = 0; i < aCount; i++){ g_noSLIds[i] = newIds[i]; g_noSLFirstMs[i] = newMs[i]; }
   g_noSLMinGraceLeft = g_noSLGraceExpired ? 0 : minLeft;
}

void TouchPersistentGVs()
{
   SaveState();
   SaveSettings();
   SaveLayout();
   CGVSet("theme", g_theme);
   if(GlobalVariableCheck(PS + "dayEq")) SGVSet("dayEq", SGVGet("dayEq", 0));
   if(GlobalVariableCheck(PS + "dayEqKey")) SGVSet("dayEqKey", SGVGet("dayEqKey", 0));
   if(PC != "" && GlobalVariableCheck(PC + "oc_s"))
   {
      CGVSet("oc_s", 1);
      for(int i = 0; i < 13; i++) CGVSet("oc" + IntegerToString(i), CGVGet("oc" + IntegerToString(i), 0));
      for(int i = 0; i < 4; i++)  CGVSet("oo" + IntegerToString(i), CGVGet("oo" + IntegerToString(i), 0));
   }
   // Refresh active trailing distance keys so >28-day swing trades never lose trailing.
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      string k = "tr_" + ToBase36(t);
      if(GlobalVariableCheck(PS + k)) SGVSet(k, SGVGet(k, 0));
   }
   GlobalVariablesFlush();
}

//--- موقعیت، مینیمایز و اندازه پنل (chart-local PC prefix)
void ClampPanel()
{
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   int visH = g_min ? HDR_H : (g_panelH > HDR_H ? g_panelH : HDR_H);
   if(cw > 0) g_px = MathMax(0, MathMin(g_px, MathMax(0, cw - S(PW))));
   if(ch > 0) g_py = MathMax(0, MathMin(g_py, MathMax(0, ch - S(visH))));
}
void SaveLayout(){ CGVSet("px", g_px); CGVSet("py", g_py); CGVSet("min", g_min ? 1 : 0); CGVSet("scale", g_scale); }
void LoadLayout()
{
   g_scale = CGVGet("scale", 1.0);
   if(MathAbs(g_scale - 0.9) < 0.02) g_scale = 0.9;
   else if(MathAbs(g_scale - 1.15) < 0.02) g_scale = 1.15;
   else g_scale = 1.0;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   if(cw <= 0) cw = 900;
   g_px  = (int)CGVGet("px", cw - S(PW) - 16);
   g_py  = (int)CGVGet("py", 24);
   g_min = CGVGet("min", 0) > 0.5;
   ClampPanel();
}

//+------------------------------------------------------------------+
//| ابزارها                                                          |
//+------------------------------------------------------------------+
string Fmt(double v, int maxDigits = 6)
{
   if(!MathIsValidNumber(v)) return "0";
   if(MathAbs(v - MathRound(v)) < 1e-10) return IntegerToString((long)MathRound(v));
   string s = DoubleToString(v, maxDigits);
   int dot = StringFind(s, ".");
   if(dot >= 0)
   {
      int end = StringLen(s) - 1;
      while(end > dot && StringGetCharacter(s, end) == '0') end--;
      if(end == dot) end--;
      s = StringSubstr(s, 0, end + 1);
   }
   return s;
}

// عدد با جداکننده هزارگان (بدون خروجی "-0.00")
string Money(double v, int digits = 2)
{
   if(!MathIsValidNumber(v)) v = 0.0;
   double eps = 0.5 * MathPow(10.0, -digits);
   if(MathAbs(v) < eps) v = 0.0;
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

// تبدیل ارقام فارسی/عربی، حذف فاصله‌های نامرئی، و تشخیص دقیق هزارگان از اعشار (ATL-01)
string NormNum(string s)
{
   string r = "";
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
   {
      ushort c = StringGetCharacter(s, i);
      if(c >= 0x06F0 && c <= 0x06F9)      c = (ushort)('0' + (c - 0x06F0));
      else if(c >= 0x0660 && c <= 0x0669) c = (ushort)('0' + (c - 0x0660));
      else if(c == 0x2212)                c = '-';
      else if(c == 0x066B)                c = '.';   // Arabic decimal separator
      else if(c == 0x066C)                continue;  // Arabic thousands separator
      else if(c == ' ' || c == 9 || c == 13 || c == 10 ||
              c == 0x00A0 || c == 0x200C || c == 0x200E || c == 0x200F)
         continue;
      r += ShortToString(c);
   }

   // Handle ASCII ',' and Arabic comma 0x060C carefully:
   // - If '.' also exists, commas are thousands separators -> strip them.
   // - If multiple commas exist, all are thousands separators -> strip them.
   // - If a single comma is followed by 3 digits AND integer part is non-zero (e.g. "10,000"), treat as thousands separator.
   // - Otherwise treat single comma as decimal separator (e.g. "0,5" or "1,25").
   int commaCount = 0;
   int lastComma = -1;
   bool hasDot = (StringFind(r, ".") >= 0);
   for(int i = 0; i < StringLen(r); i++)
   {
      ushort c = StringGetCharacter(r, i);
      if(c == ',' || c == 0x060C){ commaCount++; lastComma = i; }
   }
   if(commaCount > 0)
   {
      bool stripCommas = (hasDot || commaCount > 1);
      if(!stripCommas && commaCount == 1)
      {
         int digitsAfter = StringLen(r) - lastComma - 1;
         string before = StringSubstr(r, 0, lastComma);
         if(StringFind(before, "-") == 0 || StringFind(before, "+") == 0)
            before = StringSubstr(before, 1);
         if(digitsAfter == 3 && StringLen(before) >= 1 && before != "0")
            stripCommas = true;
      }
      string cleaned = "";
      for(int i = 0; i < StringLen(r); i++)
      {
         ushort c = StringGetCharacter(r, i);
         if(c == ',' || c == 0x060C)
         {
            if(!stripCommas) cleaned += ".";
            continue;
         }
         cleaned += ShortToString(c);
      }
      r = cleaned;
   }
   return r;
}

bool ParseStrictDouble(string raw, double &out)
{
   out = 0.0;
   string s = NormNum(raw);
   int n = StringLen(s);
   if(n == 0) return false;
   int i = 0;
   if(StringGetCharacter(s, 0) == '-' || StringGetCharacter(s, 0) == '+') i = 1;
   if(i >= n) return false;
   bool hasDigit = false, hasDot = false;
   for(; i < n; i++)
   {
      ushort c = StringGetCharacter(s, i);
      if(c >= '0' && c <= '9') hasDigit = true;
      else if(c == '.' && !hasDot) hasDot = true;
      else return false; // reject trailing garbage, scientific noise, multiple dots
   }
   if(!hasDigit) return false;
   double v = StringToDouble(s);
   if(!MathIsValidNumber(v)) return false;
   out = v;
   return true;
}

bool IsCashflowDealType(long dt)
{
   return (dt == DEAL_TYPE_BALANCE || dt == DEAL_TYPE_BONUS ||
           dt == DEAL_TYPE_CHARGE || dt == DEAL_TYPE_CORRECTION ||
           dt == DEAL_TYPE_COMMISSION_DAILY || dt == DEAL_TYPE_COMMISSION_MONTHLY ||
           dt == DEAL_TYPE_COMMISSION_AGENT_DAILY || dt == DEAL_TYPE_COMMISSION_AGENT_MONTHLY ||
           dt == DEAL_TYPE_INTEREST || dt == DEAL_TYPE_COMMISSION);
}

//--- بالانس ابتدای روز از روی تاریخچه؛ جداکردن کردیت و گزارش شفاف واریز/برداشت (ATL-04, ATL-43)
bool BalAtDayStart(datetime ds, double &outBal, double &outCashflow)
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   outBal = bal;
   outCashflow = 0.0;
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   if(!HistorySelect(ds, now + 86400)) return false;

   double tradeSum = 0.0;
   double cfSum = 0.0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      datetime dtTime = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
      if(dtTime < ds) continue;
      long dt = HistoryDealGetInteger(t, DEAL_TYPE);
      if(dt == DEAL_TYPE_CREDIT) continue; // Credit does NOT affect ACCOUNT_BALANCE
      double delta = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
                   + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
      if(dt == DEAL_TYPE_BUY || dt == DEAL_TYPE_SELL)
         tradeSum += delta;
      else if(IsCashflowDealType(dt))
         cfSum += delta;
   }
   outCashflow = cfSum;
   // Exclude post-reset deposits/withdrawals from today's loss basis (balance before today's trading P/L,
   // adjusted cleanly by today's cashflow only via g_cashflowWarn).
   outBal = bal - tradeSum - cfSum;
   return true;
}

datetime DayStart(datetime now)
{
   int rh = (int)MathMax(0, MathMin(23, MathRound(s_reset)));
   MqlDateTime s; TimeToStruct(now, s);
   s.hour = rh; s.min = 0; s.sec = 0;
   datetime ds = StructToTime(s);
   if(ds > now) ds -= 86400;
   return ds;
}

// شمارش روزهای معاملاتی فقط از روی دیل‌های ورود (DEAL_ENTRY_IN / DEAL_ENTRY_INOUT) — Q4 & ATL-20
bool CountTradingDays(datetime fromTime, int &outDays)
{
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   if(!HistorySelect(fromTime, now + 86400)) return false;

   datetime days[];
   int cap = 64;
   ArrayResize(days, 0, cap);
   int n = 0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      long type = HistoryDealGetInteger(t, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;
      long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
      // Only entry legs count as trading days (closing a pre-challenge trade does NOT).
      if(entry != DEAL_ENTRY_IN && entry != DEAL_ENTRY_INOUT) continue;
      datetime d = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
      if(d < fromTime) continue;
      d = DayStart(d);
      bool found = false;
      for(int k = 0; k < n; k++) if(days[k] == d){ found = true; break; }
      if(!found)
      {
         ArrayResize(days, n + 1, cap);
         days[n++] = d;
      }
   }
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      datetime d = (datetime)PositionGetInteger(POSITION_TIME);
      if(d < fromTime) continue;
      d = DayStart(d);
      bool found = false;
      for(int k = 0; k < n; k++) if(days[k] == d){ found = true; break; }
      if(!found)
      {
         ArrayResize(days, n + 1, cap);
         days[n++] = d;
      }
   }
   outDays = n;
   return true;
}

// Golden principle: ATLAS is monitor & warning only — never auto-closes positions or deletes orders.

//+------------------------------------------------------------------+
//| ریسک شناور: زیان در صورت خوردن حد ضرر (از قیمت ورود تا SL)       |
//+------------------------------------------------------------------+
// پوزیشن باید قبلاً انتخاب شده باشد. خروجی: ریسک (مثبت)؛ ok=false در خطای OrderCalcProfit (جدا از No-SL!)
double PosRisk(double &pnlAtSL, bool &ok)
{
   pnlAtSL = 0;
   ok = true;
   double sl = PositionGetDouble(POSITION_SL);
   if(sl <= 0) return 0;
   double vol = PositionGetDouble(POSITION_VOLUME);
   ENUM_ORDER_TYPE ot = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double p = 0;
   if(!OrderCalcProfit(ot, PositionGetString(POSITION_SYMBOL), vol,
                       PositionGetDouble(POSITION_PRICE_OPEN), sl, p))
   {
      ok = false;
      return 0;
   }
   p += PositionGetDouble(POSITION_SWAP);
   if(InpCommPerLot > 0) p -= MathAbs(InpCommPerLot) * vol;
   pnlAtSL = p;
   return (p < 0) ? -p : 0;
}

void CalcRisk()
{
   c_totalRisk = 0; c_slPnl = 0; c_noSL = 0; c_riskErr = 0;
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
      double pnl = 0;
      bool ok = false;
      double r = PosRisk(pnl, ok);
      if(!ok)
      {
         // Separate from No-SL per Q8: warn only, never close, never pretend risk is 0 silently.
         c_riskErr++;
         c_slPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         continue;
      }
      c_totalRisk += r;
      c_slPnl += pnl;
   }
}

// Pending orders are included in risk display/warning calculations.
void CalcPendingRisk(double &totalRisk, double &pnlAtSL, int &noSL, int &calcErr)
{
   totalRisk = 0;
   pnlAtSL = 0;
   noSL = 0;
   calcErr = 0;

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
         if(stopLimitPrice <= 0)
         {
            calcErr++;
            continue;
         }
         entry = stopLimitPrice;
      }
      if(sl <= 0)
      {
         noSL++;
         continue;
      }
      if(volume <= 0 || entry <= 0)
      {
         calcErr++;
         continue;
      }

      double pnl = 0;
      ENUM_ORDER_TYPE calcType = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(!OrderCalcProfit(calcType, OrderGetString(ORDER_SYMBOL), volume, entry, sl, pnl))
      {
         calcErr++;
         continue;
      }
      if(InpCommPerLot > 0) pnl -= MathAbs(InpCommPerLot) * volume;
      // Only include loss side conservatively in pending worst-case equity.
      pnlAtSL += MathMin(0.0, pnl);
      if(pnl < 0) totalRisk += -pnl;
   }
}

//+------------------------------------------------------------------+
//| ابزارهای رسم (مختصات نسبت به گوشه بالا چپ پنل، قبل از مقیاس)      |
//+------------------------------------------------------------------+
void ClearUI(){ if(P != "") ObjectsDeleteAll(0, P); }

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
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_STATE, false);
   }
   BaseProps(n, rx, ry);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, S(w));
   ObjectSetInteger(0, n, OBJPROP_YSIZE, S(h));
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   ObjectSetString(0, n, OBJPROP_FONT, FONT_B);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, SF(g_bfs));
   ObjectSetInteger(0, n, OBJPROP_COLOR, tc);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, COL_BORDER);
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
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, COL_BORDER);
}

color RatioColor(double r){ double red = MathMax(0.9, s_warn / 100.0); return r >= red ? cDown : (r >= s_warn / 100.0 ? cWarn : cUp); }

color Tint(color c){ return Mix(COL_BG, c, g_light ? 0.16 : 0.22); }

string HMS(long sec)
{
   if(sec < 0) sec = 0;
   return StringFormat("%02d:%02d:%02d", (int)(sec / 3600), (int)((sec % 3600) / 60), (int)(sec % 60));
}

//--- کاشی کوچک: عنوان بالا، مقدار وسط
void Tile(string id, int rx, int ry, int w, int h, string label, string value, color c)
{
   Rect(id + "c", rx, ry, w, h, COL_CARD, COL_CBORD);
   Lbl(id + "l", label, rx + w / 2, ry + 11, COL_MUTED, 8, ANCHOR_CENTER);
   Lbl(id + "v", value, rx + w / 2, ry + h - 14, c, 10, ANCHOR_CENTER, true);
}

//--- وضعیت کلی چالش
void GetStatus(string &st, color &sc, string &sh)
{
   bool dEn = s_daily > 0, tEn = s_max > 0;
   switch(g_blocked)
   {
      case 1:  st = "هشدار: نقض زیان روزانه (فقط پایش)"; sh = "نقض روزانه";    sc = cDown; return;
      case 2:  st = "هشدار: نقض افت کل (فقط پایش)";     sh = "نقض افت کل";    sc = cDown; return;
      case 3:  st = "تبریک! چالش موفق شد";               sh = "موفق";          sc = cInfo; return;
      case 4:  st = "مهلت چالش تمام شد";                 sh = "پایان مهلت";    sc = cDown; return;
   }
   if(dEn && c_dailyLimit > 0 && c_dailyLoss / c_dailyLimit >= s_warn / 100.0)
   { st = "خطر - نزدیک حد زیان روزانه"; sh = "خطر"; sc = cWarn; return; }
   if(tEn && c_ddRatio >= s_warn / 100.0)
   { st = "خطر - نزدیک حد افت کل"; sh = "خطر"; sc = cWarn; return; }
   st = "فعال - مجاز به معامله"; sh = "فعال"; sc = cUp;
}

//--- قاب پنل: پس‌زمینه، هدر، خط وضعیت، دکمه‌های اندازه، مینیمایز و بستن (بدون MessageBox مودال)
ulong  g_confirmCloseMs = 0;
ulong  g_confirmResetMs = 0;
ulong  g_rowTickets[3] = {0, 0, 0};
int    g_posPage = 0;
int    g_lastMaxLevels = 0;
bool   g_savedShiftValid = false;
bool   g_savedShift = false;
double g_savedShiftSize = 20.0;
double g_lastPlanSig = 0.0;
string g_lastPlanStr = "";
ulong  g_dragStartMs = 0;
datetime g_lastBackScan = 0;

void DrawFrame(int H, string title)
{
   string st, sh; color sc;
   g_yoff = 0; g_panelH = H;
   GetStatus(st, sc, sh);
   Rect("bg", 0, 0, PW, H, COL_BG, COL_BORDER);
   Rect("hd", 1, 1, PW - 2, HDR_H - 4, COL_HDR, COL_HDR);
   Rect("acc", 1, HDR_H - 3, PW - 2, 2, sc, sc);
   //--- نام اکسپرت + نقطه وضعیت (یونی‌کد تا بدون فونت Wingdings هم درست نمایش داده شود)
   Lbl("title", "ATLAS", 14, 9, COL_TXT, 11, ANCHOR_LEFT_UPPER, true);
   int dx = 72;
   Rect("dotbg", dx, 8, 22, 20, Tint(sc), Tint(sc));
   ObjectSetString(0, P + "dotbg", OBJPROP_TOOLTIP, st);
   Lbl("dot", "●", dx + 11, 18, sc, 10, ANCHOR_CENTER);
   bool confirmClose = (g_confirmCloseMs > 0 && GetTickCount64() < g_confirmCloseMs);
   //--- دکمه‌های سمت راست: اندازه، مینیمایز، بستن (دو‌مرحله‌ای غیرمسدودکننده)
   Btn("btn_scale", "Aa", PW - 94, 8, 26, 22, COL_HDR, "Panel size", COL_MUTED);
   Btn("btn_min",   g_min ? "+" : "—", PW - 64, 8, 26, 22, COL_HDR, g_min ? "Expand" : "Minimize", COL_MUTED);
   Btn("btn_close", confirmClose ? "×?" : "×", PW - 34, 8, 26, 22, confirmClose ? cDown : COL_HDR,
       confirmClose ? "Click again to remove EA" : "Close (remove EA)", confirmClose ? clrWhite : COL_MUTED);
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
   for(int t = 0; t < 3; t++)
   {
      int rx = 12 + t * (tw + 4);
      bool on = (g_page == pg[t]);
      if(g_light)
         Btn("mt" + IntegerToString(t), lb[t], rx, HDR_H + 4, tw, 24, on ? COL_BTN : COL_BTN2, "", on ? clrWhite : COL_TXT);
      else
      {
         Btn("mt" + IntegerToString(t), lb[t], rx, HDR_H + 4, tw, 24, COL_CARD, "", on ? clrWhite : COL_MUTED);
         if(on) Rect("ul" + IntegerToString(t), rx + 8, HDR_H + 4 + 21, tw - 16, 2, clrWhite, clrWhite);
      }
   }
   g_bfs = sfs;
}

int TabItems(int tab, int &it[])
{
   // 0..9 = ردیف عددی، 100+b = کلید روشن/خاموش
   int n = 0;
   if(tab == 0){ int a[] = {0,15,1,2,3,4,5,6,100,101}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   else if(tab == 1){ int a[] = {8,9,7}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
   else if(tab == 2){ int a[] = {102,103,104,105}; n = ArraySize(a); for(int i = 0; i < n; i++) it[i] = a[i]; }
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
      if(on) Rect(id + "_a", rx - 2, ry - 2, tw + 4, 60, COL_BTN, COL_BTN);
      Rect(id, rx, ry, tw, 56, bg, on ? COL_BTN : Mix(bg, fg, 0.28));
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
   PW = PWM; g_bfs = 9;
   int rowH = 32;
   int H = g_min ? HDR_H : HDR_H + MT + 8 + 30 + 8 + 10 * rowH + 8 + 34 + 18 + 12;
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
      Btn("btn_tab" + IntegerToString(t), TABLBL[t], rx, y, tw, 30, t == g_tab ? COL_BTN : COL_BTN2, "", t == g_tab ? clrWhite : COL_TXT);
   }
   y += 38;
   if(g_tab == 3){ DrawThemeCards(y); y += 3 * 64; }

   //--- ردیف‌های تب فعال
   int it[10];
   int n = TabItems(g_tab, it);
   for(int r = 0; r < n; r++)
   {
      color rc = (r % 2 == 0) ? COL_CARD : COL_CARD2;
      Rect("row" + IntegerToString(r), 12, y, PW - 24, rowH - 2, rc, rc);
      int code = it[r];
      if(code < 100)
      {
         Lbl("sl" + IntegerToString(r), NLBL[code], PW - 22, y + 8, COL_MUTED, 9, ANCHOR_RIGHT_UPPER);
         string fv = (code == 11) ? DoubleToString(NumGet(code), LotDigits()) : Fmt(NumGet(code));
         EditBox("e_" + NKEY[code], fv, 22, y + 3, 100, rowH - 8);
         if(code == 0) // e_account is read-only (ATL-31)
         {
            ObjectSetInteger(0, P + "e_account", OBJPROP_READONLY, true);
            ObjectSetInteger(0, P + "e_account", OBJPROP_COLOR, COL_MUTED);
            ObjectSetInteger(0, P + "e_account", OBJPROP_BGCOLOR, rc);
         }
      }
      else
      {
         int b = code - 100;
         Lbl("sl" + IntegerToString(r), BLBL[b], PW - 22, y + 8, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
         bool on = BoolGet(b);
         if(b == 2) // Monitor-only golden rule
            Btn("t_" + BKEY[b], "فقط هشدار", 22, y + 3, 100, rowH - 8, COL_BTN2, "اطلس معامله‌ای نمی‌بندد", COL_MUTED);
         else
            Btn("t_" + BKEY[b], on ? "فعال" : "غیرفعال", 22, y + 3, 100, rowH - 8, on ? cOn : cOff);
      }
      y += rowH;
   }
   if(g_tab == 1)
   {
      Rect("rp1", 12, y, PW - 24, 30, COL_CARD, COL_CARD);
      Lbl("rpl1", "معاملات قدیمی (فاز)", PW - 22, y + 7, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Btn("opt_phase", PhaseModeName(s_phaseMode), 22, y + 3, 120, 24, COL_BTN2, "تغییر حالت شروع چالش", COL_TXT);
      y += 32;
      Rect("rp2", 12, y, PW - 24, 30, COL_CARD2, COL_CARD2);
      Lbl("rpl2", "SL سفارش‌های پنل", PW - 22, y + 7, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Btn("opt_pnosl", s_panelNoSL == PANEL_SL_REQUIRED ? "فقط با SL" : "بدون SL مجاز", 22, y + 3, 120, 24,
          s_panelNoSL == PANEL_SL_REQUIRED ? cOn : cWarn, "اجباری یا اختیاری بودن SL در پنل",
          s_panelNoSL == PANEL_SL_REQUIRED ? clrWhite : clrBlack);
      y += 32;
      Rect("rp3", 12, y, PW - 24, 30, COL_CARD, COL_CARD);
      Lbl("rpl3", "SL معاملات خارجی", PW - 22, y + 7, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Btn("opt_enosl", ExtNoSLName(s_extNoSLMode), 22, y + 3, 120, 24,
          s_extNoSLMode == EXT_NOSL_IGNORE ? COL_BTN2 : (s_extNoSLMode == EXT_NOSL_WARN_NOW ? cDown : cWarn),
          "کلیک برای جابه‌جایی: بی‌توجه / مهلت / هشدار فوری",
          s_extNoSLMode == EXT_NOSL_GRACE ? clrBlack : clrWhite);
      y += 32;
      Rect("rp4", 12, y, PW - 24, 30, COL_CARD2, COL_CARD2);
      Lbl("rpl4", "مهلت SL خارجی (ثانیه)", PW - 22, y + 7, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      EditBox("e_grace", IntegerToString(s_extNoSLGraceSec), 22, y + 3, 100, 24);
      y += 36;
      Lbl("n1", "0 = قانون خاموش | تغییر فاز با شروع چالش جدید اعمال می‌شود", PW - 22, y + 4, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "در حالت بدون SL، معامله خارجی بسته نمی‌شود (فقط هشدار)", PW - 22, y + 22, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }
   if(g_tab == 2)
   {
      Lbl("n1", "اطلس معامله‌ای را نمی‌بندد و دسترسی را قفل نمی‌کند.", PW - 22, y + 6, cWarn, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "فقط قوانین را نمایش و در نقض‌ها هشدار می‌دهد.", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }
   if(g_tab == 3)
   {
      Lbl("n1", "تم روی خود چارت اعمال می‌شود.", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "پیش‌فرض متاتریدر رنگ اولیه را برمی‌گرداند.", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }
   if(g_tab == 4)
   {
      Lbl("n1", "حجم از روی فاصله SL و ارزش واقعی پوینت حساب می‌شود.", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "SL = ATR × ضریب و TP = R/R × SL (قابل کشیدن روی چارت)", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }

   int by = HDR_H + 8 + 38 + 10 * rowH + 8;
   Btn("btn_back", "بازگشت به پنل", 194, by, 174, 34, COL_BTN);
   Btn("btn_def",  "بازنشانی تنظیمات", 12, by, 174, 34, COL_BTN2, "", COL_TXT);
   if(g_msg != "")
      Lbl("stmsg", g_msg, PW - 14, by + 38, cWarn, 8, ANCHOR_RIGHT_UPPER, true);
   else
      ObjectDelete(0, P + "stmsg");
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
   Rect(id+"a", x, y, 3, h, cc, cc);
   Lbl(id+"l", label, x+w-10, y+7, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   Lbl(id+"v", value, x+w-10, y+25, COL_TXT, 8, ANCHOR_RIGHT_UPPER, true);
   if(pct != "") Lbl(id+"p", pct, x+10, y+7, cc, 9, ANCHOR_LEFT_UPPER, true);
   else ObjectDelete(0, P + id + "p");
   int bw=w-20;
   Rect(id+"bb",x+10,y+h-10,bw,3,COL_TRACK,COL_TRACK);
   double rr=enabled ? MathMax(0.0,MathMin(1.0,ratio)) : 0.0;
   if(enabled && rr>0) Rect(id+"bf",x+10,y+h-10,(int)MathMax(1,bw*rr),3,cc,cc);
   else ObjectDelete(0, P + id + "bf"); // remove stale bar (ATL-29)
}

void DrawStatus()
{
   PW = PWM; g_bfs = 9;
   bool dEn = (s_daily > 0 && s_account > 0), tEn = (s_max > 0 && s_account > 0);
   double riskLimit = IsFloatRiskActive() ? s_account * s_mfloat / 100.0 : 0;
   double pendingRisk = 0, pendingPnlAtSL = 0;
   int pendingNoSL = 0, pendingErr = 0;
   CalcPendingRisk(pendingRisk, pendingPnlAtSL, pendingNoSL, pendingErr);
   double managedRisk = c_totalRisk + pendingRisk;
   int managedNoSL = c_noSL + pendingNoSL;
   bool hasBanner = (g_msg != "" || g_cashflowWarn || g_historyError || g_histBreachWarn ||
                     g_noSLActiveCount > 0 || (c_riskErr + pendingErr > 0));
   int H = g_min ? HDR_H : (hasBanner ? 380 : 356);
   DrawFrame(H, "شبیه‌ساز قوانین پراپ فرم");
   if(g_min){ ChartRedraw(); return; }
   MainTabs(); g_yoff = 0;

   string st, sh; color sc; GetStatus(st, sc, sh);
   double pl = c_profit, plPct = s_account > 0 ? pl / s_account * 100.0 : 0;
   color plc = pl >= 0 ? cUp : cDown;

   // خلاصه چالش: وضعیت و سود/زیان بدون تداخل h_v2 / h_p2 (ATL-29)
   Rect("hero",12,80,PW-24,44,COL_CARD,COL_CBORD);
   Rect("heros",PW-16,81,4,42,sc,sc);
   Lbl("h_l1","وضعیت",PW-27,85,COL_MUTED,8,ANCHOR_RIGHT_UPPER);
   Lbl("h_v1",sh,PW-27,101,sc,9,ANCHOR_RIGHT_UPPER,true);
   Lbl("h_l2","سود/زیان"+(g_passed?" ★":""),24,84,COL_MUTED,8,ANCHOR_LEFT_UPPER);
   Lbl("h_v2",(pl>=0?"+":"")+Money(pl,2)+" "+c_cur,24,98,plc,10,ANCHOR_LEFT_UPPER,true);
   Lbl("h_p2",(pl>=0?"+":"")+DoubleToString(plPct,2)+"%",180,101,COL_MUTED,8,ANCHOR_LEFT_UPPER);

   int gap=8, cw=(PW-24-gap)/2, xR=12+cw+gap;
   double dRatio=dEn && c_dailyLimit>0 ? c_dailyLoss/c_dailyLimit : 0;
   double tRatio=tEn ? c_ddRatio : 0;
   string dLbl = g_dayRefEst ? "Daily DD (EST)" : "Daily Drawdown";
   string tLbl = (s_trailing ? "Max DD (Trl" : "Max DD (Fix") + (g_peakEst ? ",EST)" : ")");
   CompactStatusCard("cd",12,132,cw,60,dLbl,
      dEn ? Money(c_dailyLoss,0)+" / "+Money(c_dailyLimit,0)+" "+c_cur : "بدون محدودیت",
      dEn ? DoubleToString(dRatio*100,0)+"%" : "OFF",
      dRatio,dEn?RatioColor(dRatio):COL_MUTED,dEn);
   CompactStatusCard("ct",xR,132,cw,60,tLbl,
      tEn ? Money(c_ddUsed,0)+" / "+Money(c_ddLimit,0)+" "+c_cur : "بدون محدودیت",
      tEn ? DoubleToString(c_ddRatio*100,0)+"%" : "OFF",
      tRatio,tEn?RatioColor(tRatio):COL_MUTED,tEn);

   double pr=c_target>0?MathMax(0.0,c_pRatio):0;
   CompactStatusCard("cp",12,200,cw,62,"Target",
      c_target>0?Money(MathMax(0.0,c_profit),0)+" / "+Money(c_target,0)+" "+c_cur:Money(c_profit,2)+" "+c_cur,
      c_target>0?DoubleToString(pr*100,0)+"%":"OFF",
      pr,cTgt,c_target>0);

   double rRatio=0;
   if(riskLimit>0) rRatio=managedRisk/riskLimit;
   bool flAct = IsFloatRiskActive();
   if(riskLimit<=0 && flAct && dEn && c_dailyLeft>0) rRatio=managedRisk/c_dailyLeft;
   else if(riskLimit<=0 && flAct && dEn) rRatio=1;
   string rtxt=!flAct?"غیرفعال":
      (Money(managedRisk,0)+(riskLimit>0?"/"+Money(riskLimit,0):
      " ("+DoubleToString(managedRisk/MathMax(s_account,1.0)*100.0,1)+"%)"));
   if(managedNoSL>0) rtxt+=" NoSL:"+IntegerToString(managedNoSL);
   if(c_riskErr+pendingErr>0) rtxt+=" Err:"+IntegerToString(c_riskErr+pendingErr);
   CompactStatusCard("cr",xR,200,cw,62,"ریسک باز+معلق",rtxt,"",
      rRatio,
      flAct?(managedNoSL>0||c_riskErr+pendingErr>0?cWarn:RatioColor(rRatio)):COL_MUTED,flAct);
   // Place float_toggle neatly in top-left of card header so it never collides with text or progress bar (ATL-29)
   Btn("float_toggle",flAct?"روشن":"خاموش",xR+8,204,48,17,
       flAct?cOn:cOff,"فعال/غیرفعال کردن هشدار ریسک شناور",COL_TXT);

   // آمار کلیدی
   datetime nowSrv = TimeTradeServer();
   if(nowSrv <= 0) nowSrv = TimeCurrent();
   int tw=(PW-24-12)/4;
   Tile("d1",12+3*(tw+4),270,tw,40,"روز معاملاتی",IntegerToString(c_tdays)+"/"+IntegerToString((int)s_mindays),c_tdays>=(int)s_mindays?cUp:COL_TXT);
   Tile("d2",12+2*(tw+4),270,tw,40,"روز سپری‌شده",IntegerToString(c_elapsed),(s_maxdays>0&&c_elapsed>=(int)s_maxdays-3)?cWarn:COL_TXT);
   Tile("d3",12+(tw+4),270,tw,40,"ریست روز",HMS((long)(g_dayKey+86400-nowSrv)),COL_MUTED);
   Tile("d4",12,270,tw,40,"مانده امروز",dEn?Money(MathMax(0.0,c_dailyLeft),0):"بدون حد",(dEn&&c_dailyLeft<=0)?cDown:COL_TXT);

   bool confirmReset = (g_confirmResetMs > 0 && GetTickCount64() < g_confirmResetMs);
   Btn("btn_reset", confirmReset ? "تأیید شروع چالش جدید؟ (کلیک دوباره)" : "شروع چالش جدید",
       12,318,PW-24,28,confirmReset ? cDown : COL_BTN2,"",confirmReset ? clrWhite : COL_TXT);

   if(hasBanner)
   {
      string btxt = g_msg;
      color bclr = cWarn;
      if(btxt == "" && g_noSLActiveCount > 0)
      {
         if(g_noSLGraceExpired)
         {
            btxt = "هشدار قرمز: " + IntegerToString(g_noSLActiveCount) + " معامله/پندینگ بدون SL!";
            bclr = cDown;
         }
         else
            btxt = "مهلت SL (" + IntegerToString(g_noSLMinGraceLeft) + "s) برای " + IntegerToString(g_noSLActiveCount) + " معامله";
      }
      if(btxt == "" && g_histBreachWarn){ btxt = g_histBreachText; bclr = cDown; }
      if(btxt == "" && g_historyError) btxt = "خطای موقت خواندن تاریخچه حساب";
      if(btxt == "" && (c_riskErr + pendingErr > 0)) btxt = "هشدار: خطای محاسبه ریسک (OrderCalcProfit)";
      if(btxt == "" && g_cashflowWarn) btxt = "هشدار: واریز/برداشت امروز (" + Money(g_lastCashflowToday, 0) + ")";
      Lbl("stmsg", btxt, PW - 14, 354, bclr, 8, ANCHOR_RIGHT_UPPER, true);
   }
   else ObjectDelete(0, P + "stmsg");
   g_yoff=0; ChartRedraw();
}
//+------------------------------------------------------------------+
//| محاسبه، بررسی قوانین، رسم                                        |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| مدیریت سرمایه: پلن معامله روی چارت، سایز بر اساس ریسک، مدیریت پوزیشن
//+------------------------------------------------------------------+
void Msg(string t){ g_msg = t; g_msgT = TimeLocal(); }

int LotDigitsFor(string sym)
{
   double st = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(st <= 0) return 2;
   for(int digits = 0; digits <= 8; digits++)
      if(MathAbs(st - NormalizeDouble(st, digits)) <= 1e-10) return digits;
   return 8;
}
int LotDigits(){ return LotDigitsFor(_Symbol); }
bool PlanHasSL(){ return (g_pl_slOn && g_pl_sl > 0); }

double NormLots(double lots)
{
   if(!MathIsValidNumber(lots) || lots <= 0) return 0;
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vl = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);
   if(st <= 0 || mn <= 0 || mx < mn) return 0;
   if(vl > 0 && vl < mx) mx = vl;
   if(lots < mn - 1e-12) return 0;
   lots = MathMin(lots, mx);
   lots = mn + MathFloor((lots - mn) / st + 1e-9) * st;
   if(lots < mn - 1e-12) return 0;
   return NormalizeDouble(lots, LotDigits());
}

//--- کش هندل‌های ATR برای چند نماد (ATL-16)
string g_atrSyms[];
int    g_atrHandles[];

void ReleaseATRCache()
{
   for(int i = 0; i < ArraySize(g_atrHandles); i++)
      if(g_atrHandles[i] != INVALID_HANDLE) IndicatorRelease(g_atrHandles[i]);
   ArrayResize(g_atrSyms, 0);
   ArrayResize(g_atrHandles, 0);
}

double RoundToTick(string sym, double price)
{
   int dg = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double ts = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) ts = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(ts > 0) price = MathRound(price / ts) * ts;
   return NormalizeDouble(price, dg);
}

bool CanSendRequests()
{
   return (TerminalInfoInteger(TERMINAL_CONNECTED) &&
           TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) &&
           MQLInfoInteger(MQL_TRADE_ALLOWED) &&
           AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) &&
           AccountInfoInteger(ACCOUNT_TRADE_EXPERT));
}

double GetATRForSymbol(string sym)
{
   int handle = INVALID_HANDLE;
   if(sym == _Symbol)
      handle = g_atr;
   else
   {
      for(int i = 0; i < ArraySize(g_atrSyms); i++)
         if(g_atrSyms[i] == sym){ handle = g_atrHandles[i]; break; }
      if(handle == INVALID_HANDLE)
      {
         handle = iATR(sym, PERIOD_H1, 14);
         int k = ArraySize(g_atrSyms);
         ArrayResize(g_atrSyms, k + 1);
         ArrayResize(g_atrHandles, k + 1);
         g_atrSyms[k] = sym;
         g_atrHandles[k] = handle;
      }
   }
   double value = 0;
   if(handle != INVALID_HANDLE && BarsCalculated(handle) > 1)
   {
      double buffer[1];
      if(CopyBuffer(handle, 0, 1, 1, buffer) == 1 && buffer[0] > 0)
         value = buffer[0];
   }
   return value;
}
double GetATR()
{
   double v = GetATRForSymbol(_Symbol);
   if(v <= 0)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(bid > 0) v = bid * 0.003;
   }
   return v;
}

double MinStopDist(string sym, bool forModify = false)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double lv = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   if(forModify)
      lv = MathMax(lv, (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL));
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

bool IsMarketExecution(string sym)
{
   ENUM_SYMBOL_TRADE_EXECUTION ex = (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(sym, SYMBOL_TRADE_EXEMODE);
   return (ex == SYMBOL_TRADE_EXECUTION_MARKET || ex == SYMBOL_TRADE_EXECUTION_EXCHANGE);
}

//--- بررسی هشدارهای قوانین پراپ (اصل کلی: فقط هشدار، هیچ مسدودیتی روی سفارش ایجاد نمی‌کند!)
string RuleCheck(double risk)
{
   if(g_blocked == 2) return "هشدار: افت کل نقض شده";
   if(g_blocked == 1) return "هشدار: زیان روزانه نقض شده";
   if(g_blocked == 4) return "هشدار: مهلت چالش تمام شده";
   if(g_blocked == 3) return "اطلاع: تارگت چالش تکمیل شده است";
   double trLim = s_account * s_mtrade / 100.0;
   if(s_mtrade > 0 && risk > trLim + RiskTolerance(trLim)) return "هشدار: ریسک بیش از حد هر معامله";

   double pendingRisk = 0, pendingPnlAtSL = 0;
   int pendingNoSL = 0, pendingErr = 0;
   CalcPendingRisk(pendingRisk, pendingPnlAtSL, pendingNoSL, pendingErr);

   if((c_riskErr + pendingErr) > 0)
      return "هشدار: خطای محاسبه ریسک در برخی معاملات";
   if((IsFloatRiskActive() || s_mtrade > 0) && (c_noSL + pendingNoSL) > 0)
      return "هشدار: معامله/پندینگ بدون SL باز است";
   double floatLim = s_account * s_mfloat / 100.0;
   if(IsFloatRiskActive() &&
      c_totalRisk + pendingRisk + risk > floatLim + RiskTolerance(floatLim))
      return "هشدار: مجموع ریسک باز+معلق از سقف می‌گذرد";
   double eqNoCredit = c_eq - c_credit;
   if(s_daily > 0 && s_account > 0)
   {
      double worst = g_dayRef - (c_bal + c_slPnl + pendingPnlAtSL - risk);
      if(worst >= c_dailyLimit) return "هشدار: با خوردن SL حد روزانه نقض می‌شود";
   }
   if(s_max > 0 && s_account > 0)
   {
      double worstEq = MathMin(eqNoCredit, c_bal + c_slPnl + pendingPnlAtSL) - risk;
      if(worstEq <= c_floor) return "هشدار: با خوردن SL حد افت کل نقض می‌شود";
   }
   return "";
}

//--- محاسبه حجم، ریسک و سود پلن (پشتیبانی از Panel No-SL Policy — Q7)
void PlanCalc()
{
   g_pl_bad = ""; g_pl_rule = "";
   g_pl_entry = RoundToTick(_Symbol, g_pl_entry);
   bool hasSL = PlanHasSL();
   if(hasSL) g_pl_sl = RoundToTick(_Symbol, g_pl_sl);
   if(g_pl_tp > 0) g_pl_tp = RoundToTick(_Symbol, g_pl_tp);

   ENUM_ORDER_TYPE ot = g_pl_dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double p1 = 0, p2 = 0;
   bool ok1 = hasSL && OrderCalcProfit(ot, _Symbol, 1.0, g_pl_entry, g_pl_sl, p1);
   bool ok2 = (g_pl_tp > 0) && OrderCalcProfit(ot, _Symbol, 1.0, g_pl_entry, g_pl_tp, p2);
   g_pl_loss1 = ok1 ? (-p1 + MathAbs(InpCommPerLot)) : 0;
   g_pl_prof1 = ok2 ? p2 : 0;
   g_pl_base  = s_rbase ? s_account : AccountInfoDouble(ACCOUNT_BALANCE);
   double dist = hasSL ? MathAbs(g_pl_entry - g_pl_sl) : 0;
   double tdist = (g_pl_tp > 0) ? MathAbs(g_pl_tp - g_pl_entry) : 0;
   g_pl_rr    = (dist > 0 && tdist > 0) ? tdist / dist : 0;
   g_pl_ptsSL = dist / _Point;
   g_pl_ptsTP = tdist / _Point;
   g_pl_lots = 0; g_pl_risk = 0; g_pl_profit = 0;

   if(!hasSL)
   {
      if(s_panelNoSL == PANEL_SL_REQUIRED){ g_pl_bad = "SL اجباری است"; return; }
      g_pl_lots = NormLots(s_lot);
      if(g_pl_lots <= 0){ g_pl_bad = "حجم ثابت نامعتبر است"; return; }
      if(g_pl_tp > 0 && (!ok2 || g_pl_prof1 <= 0)){ g_pl_bad = "TP نامعتبر است"; return; }
      g_pl_profit = g_pl_lots * g_pl_prof1;
      g_pl_rule = "ریسک نامحدود (بدون SL)!";
      return;
   }

   if(!ok1 || g_pl_loss1 <= 0){ g_pl_bad = "SL نامعتبر است"; return; }
   if(g_pl_tp > 0 && (!ok2 || g_pl_prof1 <= 0)){ g_pl_bad = "TP نامعتبر است"; return; }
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
   //--- R/R labels already created above; dead vt/vs removed (ATL-45)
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
int TextW(string s)
{
   double w = 0;
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
   {
      ushort c = StringGetCharacter(s, i);
      w += (c > 127) ? 7.4 : ((c >= 'A' && c <= 'Z') ? 7.2 : 6.4);
   }
   return (int)MathRound(w) + 18;
}

//--- چیدمان پلن: خطوط و باکس‌ها با زمان/قیمت، نوارها و دکمه‌ها با پیکسل (با clamp و سقف maxLevels)
void PlanLayout()
{
   if(!g_pl_on) return;
   if(PL == "") return;
   if(ObjectFind(0, PL + "be") < 0) PlanCreateObjects();
   bool hasSL = PlanHasSL();
   color bg = (color)ChartGetInteger(0, CHART_COLOR_BACKGROUND);
   color up = (color)ChartGetInteger(0, CHART_COLOR_CANDLE_BULL);
   color dn = (color)ChartGetInteger(0, CHART_COLOR_CANDLE_BEAR);
   bool lb = Lum(bg) > 140;
   color fg = lb ? clrBlack : clrWhite;

   //--- باکس‌ها و خطوط
   string z[2] = {"zt", "zs"};
   double zp[2];
   zp[0] = (g_pl_tp > 0 ? g_pl_tp : g_pl_entry);
   zp[1] = (hasSL ? g_pl_sl : g_pl_entry);
   for(int i = 0; i < 2; i++)
   {
      string n = PL + z[i];
      ObjectSetInteger(0, n, OBJPROP_TIME, 0, g_pl_t1);
      ObjectSetInteger(0, n, OBJPROP_TIME, 1, g_pl_t2);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 0, g_pl_entry);
      ObjectSetDouble(0, n, OBJPROP_PRICE, 1, zp[i]);
      color zc = (i == 1 && !hasSL) ? clrNONE : Mix(bg, i == 0 ? up : dn, lb ? 0.22 : 0.30);
      ObjectSetInteger(0, n, OBJPROP_COLOR, zc);
   }
   ObjectSetDouble(0, PL + "ht", OBJPROP_PRICE, zp[0]);
   ObjectSetDouble(0, PL + "hs", OBJPROP_PRICE, zp[1]);
   ObjectSetDouble(0, PL + "he", OBJPROP_PRICE, g_pl_entry);
   ObjectSetInteger(0, PL + "ht", OBJPROP_COLOR, g_pl_tp > 0 ? up : clrNONE);
   ObjectSetInteger(0, PL + "hs", OBJPROP_COLOR, hasSL ? dn : clrNONE);
   ObjectSetInteger(0, PL + "he", OBJPROP_COLOR, Mix(bg, fg, 0.65));

   //--- سطوح پاداش پویا (سقف 10 سطح تا هیچ‌گاه آبجکت‌بمب ایجاد نشود — ATL-26)
   double dist = hasSL ? MathAbs(g_pl_entry - g_pl_sl) : 0;
   int maxLevels = (dist > 0 && g_pl_lots > 0 && g_pl_tp > 0) ? (int)MathFloor(g_pl_rr + 0.000001) : 0;
   if(maxLevels < 0) maxLevels = 0;
   if(maxLevels > 10) maxLevels = 10;
   for(int k = 1; k <= maxLevels; k++)
   {
      string lid = PL + "l" + IntegerToString(k), xid = PL + "x" + IntegerToString(k);
      double pr = RoundToTick(_Symbol, g_pl_dir > 0 ? g_pl_entry + k * dist : g_pl_entry - k * dist);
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
   for(int k = maxLevels + 1; k <= g_lastMaxLevels; k++)
   {
      ObjectDelete(0, PL + "l" + IntegerToString(k));
      ObjectDelete(0, PL + "x" + IntegerToString(k));
   }
   g_lastMaxLevels = maxLevels;

   //--- موقعیت پیکسلی با بررسی هر ۴ فراخوانی (ATL-27)
   int xl = 0, xr = 0, yE = 0, yT = 0, yS = 0, tmp = 0;
   if(!ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_entry, xl, yE)) return;
   if(!ChartTimePriceToXY(0, 0, g_pl_t2, g_pl_entry, xr, tmp)) xr = xl + 180;
   bool okT = ChartTimePriceToXY(0, 0, g_pl_t1, zp[0], tmp, yT);
   bool okS = ChartTimePriceToXY(0, 0, g_pl_t1, zp[1], tmp, yS);
   if(!okT) yT = yE;
   if(!okS) yS = yE;
   int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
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
   string tTP = (g_pl_tp > 0)
      ? StringFormat("TP %s | +%.2f %s | +%.2f %% | %.0f pts | %.2fR",
                     DoubleToString(g_pl_tp, _Digits), g_pl_profit, c_cur, g_pl_profit / bse * 100.0, g_pl_ptsTP, g_pl_rr)
      : "TP OFF";
   string tSL = hasSL
      ? StringFormat("SL %s | -%.2f %s | -%.2f %% | %.0f pts | -1R",
                     DoubleToString(g_pl_sl, _Digits), g_pl_risk, c_cur, g_pl_risk / bse * 100.0, g_pl_ptsSL)
      : "SL OFF (ریسک نامحدود)";
   string tEN = hasSL
      ? StringFormat("%s %s | Risk %.2f %s (%.2f %%)", side, DoubleToString(g_pl_lots, LotDigits()), g_pl_risk, c_cur, g_pl_risk / bse * 100.0)
      : StringFormat("%s %s | NO SL (ریسک نامحدود)", side, DoubleToString(g_pl_lots, LotDigits()));
   string vio = g_pl_bad != "" ? g_pl_bad : g_pl_rule;
   if(vio != "") tEN += " | " + vio;

   //--- نوار TP و SL با clamp در عرض صفحه و جلوگیری از هم‌پوشانی با نوار ورود
   int wT = MathMin(TextW(tTP), MathMax(120, cw - 12));
   int wS = MathMin(TextW(tSL), MathMax(120, cw - 12));
   int wE = MathMin(TextW(tEN), MathMax(140, cw - 140));
   int bxE = (cw > 0) ? MathMax(6, MathMin(bx, MathMax(6, cw - wE - 130))) : bx;
   int bxT = (cw > 0) ? MathMax(6, MathMin(bx, MathMax(6, cw - wT - 6))) : bx;
   int bxS = (cw > 0) ? MathMax(6, MathMin(bx, MathMax(6, cw - wS - 6))) : bx;
   int yEb = (ch > 0) ? MathMax(BH / 2 + 2, MathMin(yE, ch - BH / 2 - 2)) : yE;
   int yTb = (yT < yE) ? MathMin(yT - BH, yEb - BH / 2 - BH - 2) : MathMax(yT, yEb + BH / 2 + 2);
   int ySb = !hasSL ? (g_pl_dir > 0 ? yEb + BH / 2 + 2 : yEb - BH / 2 - BH - 2)
                    : ((yS < yE) ? MathMin(yS - BH, yEb - BH / 2 - BH - 2) : MathMax(yS, yEb + BH / 2 + 2));
   if(ch > 0){ yTb = MathMax(2, MathMin(yTb, ch - BH - 2)); ySb = MathMax(2, MathMin(ySb, ch - BH - 2)); }
   PxRect("bt", bxT, yTb, wT, BH);
   PxRect("bs", bxS, ySb, wS, BH);
   color tcU = Lum(up) > 170 ? clrBlack : clrWhite;
   color tcD = Lum(dn) > 170 ? clrBlack : clrWhite;
   PxBar("bt", tTP, tcU, up, up);
   PxBar("bs", tSL, hasSL ? tcD : clrBlack, hasSL ? dn : cWarn, hasSL ? dn : cWarn);

   //--- نوار ورود و دکمه‌ها (همیشه داخل پنجره چارت!)
   color ebg = Mix(bg, fg, 0.14);
   color etx = (g_pl_bad != "") ? dn : (g_pl_rule != "" ? cWarn : fg);
   if(vio != "" && lb) etx = C'180,30,30';
   PxRect("be", bxE, yEb - BH / 2, wE, BH);
   PxBar("be", tEN, etx, ebg, Mix(bg, fg, 0.30));
   int bxx = bxE + wE + 6;
   if(cw > 0 && bxx + 124 > cw - 4) bxx = MathMax(6, cw - 128);
   PxRect("bcan", bxx, yEb - BH / 2, 60, BH);
   PxRect("bset", bxx + 66, yEb - BH / 2, 58, BH);
   ObjectSetString(0, PL + "bcan", OBJPROP_TEXT, "Cancel");
   ObjectSetInteger(0, PL + "bcan", OBJPROP_COLOR, fg);
   ObjectSetInteger(0, PL + "bcan", OBJPROP_BGCOLOR, ebg);
   ObjectSetInteger(0, PL + "bcan", OBJPROP_BORDER_COLOR, Mix(bg, fg, 0.30));
   ObjectSetString(0, PL + "bset", OBJPROP_TEXT, "Set >");
   // Button color matches monitor-only semantics: red=invalid, orange=rule warning (still clickable), white=OK
   color bsetBg = (g_pl_bad != "") ? dn : (g_pl_rule != "" ? cWarn : clrWhite);
   color bsetFg = (g_pl_bad != "") ? clrWhite : clrBlack;
   ObjectSetInteger(0, PL + "bset", OBJPROP_COLOR, bsetFg);
   ObjectSetInteger(0, PL + "bset", OBJPROP_BGCOLOR, bsetBg);
   ObjectSetInteger(0, PL + "bset", OBJPROP_BORDER_COLOR, bsetBg);

   //--- R/R در سمت چپ باکس
   int lx = MathMax(bxE - 10, 84);
   ObjectSetInteger(0, PL + "rr1", OBJPROP_XDISTANCE, lx);
   ObjectSetInteger(0, PL + "rr1", OBJPROP_YDISTANCE, yEb - 20);
   ObjectSetString(0, PL + "rr1", OBJPROP_TEXT, "R/R");
   ObjectSetInteger(0, PL + "rr1", OBJPROP_COLOR, Mix(bg, fg, 0.6));
   ObjectSetInteger(0, PL + "rr2", OBJPROP_XDISTANCE, lx);
   ObjectSetInteger(0, PL + "rr2", OBJPROP_YDISTANCE, yEb - 2);
   ObjectSetString(0, PL + "rr2", OBJPROP_TEXT, (g_pl_rr > 0 ? StringFormat("1 : %.2f", g_pl_rr) : "—"));
   ObjectSetInteger(0, PL + "rr2", OBJPROP_COLOR, fg);
}

void RestoreChartShift()
{
   if(!g_savedShiftValid) return;
   ChartSetInteger(0, CHART_SHIFT, g_savedShift);
   ChartSetDouble(0, CHART_SHIFT_SIZE, g_savedShiftSize);
   g_savedShiftValid = false;
}

void CancelPlan()
{
   if(PL != "") ObjectsDeleteAll(0, PL);
   g_pl_on = false;
   g_lastMaxLevels = 0;
   g_lastPlanSig = 0.0;
   g_lastPlanStr = "";
   if(g_pl_drag != 0){ g_pl_drag = 0; ChartSetInteger(0, CHART_MOUSE_SCROLL, true); }
   RestoreChartShift();
   ChartRedraw();
}

void StartPlan(int dir, bool pend)
{
   CancelPlan();
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0){ Msg("قیمت در دسترس نیست"); return; }
   datetime t0 = iTime(_Symbol, _Period, 0);
   if(t0 <= 0){ Msg("داده کندل آماده نیست"); return; }

   double atr = GetATR();
   double minD = MinStopDist(_Symbol, false);
   double dist = MathMax(atr * s_atrm, minD * 2.0);
   double pendOff = MathMax(0.5 * atr, minD * 1.5);
   g_pl_dir = dir; g_pl_pend = pend;
   g_pl_slOn = true;
   if(!pend) g_pl_entry = dir > 0 ? ask : bid;
   else      g_pl_entry = dir > 0 ? bid - pendOff : ask + pendOff;
   g_pl_entry = RoundToTick(_Symbol, g_pl_entry);
   g_pl_sl = RoundToTick(_Symbol, dir > 0 ? g_pl_entry - dist : g_pl_entry + dist);
   g_pl_tp = RoundToTick(_Symbol, dir > 0 ? g_pl_entry + dist * s_rr : g_pl_entry - dist * s_rr);
   int ps = PeriodSeconds();
   if(ps <= 0) ps = 60;
   g_pl_t0 = t0;
   g_pl_t1 = t0 - 8 * ps;
   g_pl_t2 = t0 + 22 * ps;
   if(!g_savedShiftValid)
   {
      g_savedShift = (bool)ChartGetInteger(0, CHART_SHIFT);
      g_savedShiftSize = ChartGetDouble(0, CHART_SHIFT_SIZE);
      g_savedShiftValid = true;
   }
   ChartSetInteger(0, CHART_SHIFT, true);
   ChartSetDouble(0, CHART_SHIFT_SIZE, 35.0);
   g_pl_on = true;
   PlanCreateObjects();
   PlanCalc();
   PlanLayout();
   ChartRedraw();
   Msg(g_pl_rule);
}

//--- هر تیک: فقط در صورت تغییر واقعی بازمحاسبه/رسم شود و در گپ آخر هفته با تعداد کندل جابه‌جا شود (ATL-28)
void PlanTick()
{
   if(!g_pl_on) return;
   bool dirty = false;
   datetime t0 = iTime(_Symbol, _Period, 0);
   if(t0 != g_pl_t0 && t0 > 0)
   {
      int ps = PeriodSeconds();
      if(ps <= 0) ps = 60;
      g_pl_t0 = t0;
      g_pl_t1 = t0 - 8 * ps;
      g_pl_t2 = t0 + 22 * ps;
      dirty = true;
   }
   if(!g_pl_pend && g_pl_drag == 0)
   {
      double p = g_pl_dir > 0 ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(p > 0)
      {
         p = RoundToTick(_Symbol, p);
         if(MathAbs(p - g_pl_entry) > _Point * 0.1)
         { g_pl_entry = p; dirty = true; }
      }
   }
   if(!dirty) return;
   PlanCalc();
   double sigNum = g_pl_entry + g_pl_sl * 3.1 + g_pl_tp * 7.3 + g_pl_lots * 11.7 + (double)g_pl_t0;
   string sigStr = g_pl_bad + "|" + g_pl_rule;
   if(MathAbs(sigNum - g_lastPlanSig) > 1e-10 || sigStr != g_lastPlanStr)
   {
      g_lastPlanSig = sigNum;
      g_lastPlanStr = sigStr;
      PlanLayout();
      ChartRedraw();
   }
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
   if(InObj(PL + "bset", mx, my) || InObj(PL + "bcan", mx, my)) return;
   bool hasSL = PlanHasSL();
   int best = 0, bd = 9;
   // Check pill hit-boxes BEFORE xl..xr bounds so wide bars are always draggable (ATL-27)
   if(InObj(PL + "bt", mx, my) && g_pl_tp > 0){ best = 3; bd = 0; }
   else if(InObj(PL + "bs", mx, my) && hasSL){ best = 2; bd = 0; }
   else if(g_pl_pend && InObj(PL + "be", mx, my)){ best = 1; bd = 0; }
   else
   {
      int xl = 0, xr = 0, yE = 0, yT = 0, yS = 0, tmp = 0;
      if(!ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_entry, xl, yE)) return;
      if(!ChartTimePriceToXY(0, 0, g_pl_t2, g_pl_entry, xr, tmp)) return;
      bool okT = (g_pl_tp > 0) && ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_tp, tmp, yT);
      bool okS = hasSL && ChartTimePriceToXY(0, 0, g_pl_t1, g_pl_sl, tmp, yS);
      int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
      if(mx < MathMax(0, xl - 60) || mx > MathMin(cw, xr)) return;
      if(okT && MathAbs(my - yT) < bd){ best = 3; bd = MathAbs(my - yT); }
      if(okS && MathAbs(my - yS) < bd){ best = 2; bd = MathAbs(my - yS); }
      if(g_pl_pend && MathAbs(my - yE) < bd){ best = 1; bd = MathAbs(my - yE); }
   }
   if(best > 0)
   {
      g_pl_drag = best;
      g_dragStartMs = GetTickCount64();
      ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
   }
}
void PlanDragMove(int mx, int my)
{
   datetime tt; double pp; int sw;
   // Ignore indicator subwindows (sw != 0) and non-positive prices
   if(!ChartXYToTimePrice(0, mx, my, sw, tt, pp) || sw != 0 || pp <= 0) return;
   pp = RoundToTick(_Symbol, pp);
   double minD = MinStopDist(_Symbol, false);
   bool hasSL = PlanHasSL();
   if(g_pl_drag == 2 && hasSL)
   {
      if(g_pl_dir > 0) pp = MathMin(pp, g_pl_entry - minD); else pp = MathMax(pp, g_pl_entry + minD);
      g_pl_sl = RoundToTick(_Symbol, pp);
   }
   else if(g_pl_drag == 3 && g_pl_tp > 0)
   {
      if(g_pl_dir > 0) pp = MathMax(pp, g_pl_entry + minD); else pp = MathMin(pp, g_pl_entry - minD);
      g_pl_tp = RoundToTick(_Symbol, pp);
   }
   else if(g_pl_drag == 1)
   {
      double lo = -1e18, hi = 1e18;
      if(g_pl_dir > 0)
      {
         if(hasSL) lo = g_pl_sl + minD;
         if(g_pl_tp > 0) hi = g_pl_tp - minD;
      }
      else
      {
         if(g_pl_tp > 0) lo = g_pl_tp + minD;
         if(hasSL) hi = g_pl_sl - minD;
      }
      if(lo <= hi) pp = MathMax(lo, MathMin(pp, hi));
      g_pl_entry = RoundToTick(_Symbol, pp);
   }
   PlanCalc();
   PlanLayout();
   ChartRedraw();
}
void PlanDragEnd()
{
   g_pl_drag = 0;
   g_dragStartMs = 0;
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
}

//--- ثبت سفارش
void PlaceOrder()
{
   if(!g_pl_on) return;
   if(!CanSendRequests()){ Msg("اتصال یا مجوز معامله برقرار نیست"); return; }

   long tmode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tmode == SYMBOL_TRADE_MODE_DISABLED || tmode == SYMBOL_TRADE_MODE_CLOSEONLY)
   { Msg("معامله روی این نماد مجاز نیست"); return; }
   if(g_pl_dir > 0 && tmode == SYMBOL_TRADE_MODE_SHORTONLY)
   { Msg("این نماد فقط فروش مجاز است"); return; }
   if(g_pl_dir < 0 && tmode == SYMBOL_TRADE_MODE_LONGONLY)
   { Msg("این نماد فقط خرید مجاز است"); return; }

   c_bal = AccountInfoDouble(ACCOUNT_BALANCE);
   c_eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   c_credit = AccountInfoDouble(ACCOUNT_CREDIT);
   CalcRisk();

   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0 || bid <= 0){ Msg("قیمت لحظه‌ای نماد در دسترس نیست"); return; }

   if(!g_pl_pend)
      g_pl_entry = RoundToTick(_Symbol, g_pl_dir > 0 ? ask : bid);
   else
      g_pl_entry = RoundToTick(_Symbol, g_pl_entry);

   PlanCalc();
   if(g_pl_bad != ""){ Msg(g_pl_bad); return; }

   // Validate stops distance against the broker's actual reference quote (Bid for Buy SL/TP, Ask for Sell SL/TP)
   double minD = MinStopDist(_Symbol, false);
   double sl = (g_pl_slOn && g_pl_sl > 0) ? RoundToTick(_Symbol, g_pl_sl) : 0.0;
   if(sl <= 0 && s_panelNoSL == PANEL_SL_REQUIRED){ Msg("SL اجباری است"); return; }
   double tp = (g_pl_tp > 0) ? RoundToTick(_Symbol, g_pl_tp) : 0.0;
   double lots = g_pl_lots, e = g_pl_entry;
   if(!g_pl_pend)
   {
      double refStop = (g_pl_dir > 0) ? bid : ask;
      if(sl > 0 && MathAbs(refStop - sl) < minD){ Msg("SL خیلی نزدیک قیمت بازار است"); return; }
      if(tp > 0 && MathAbs(tp - refStop) < minD){ Msg("TP خیلی نزدیک قیمت بازار است"); return; }
   }
   else
   {
      if(sl > 0 && MathAbs(e - sl) < minD){ Msg("SL خیلی نزدیک قیمت ورود است"); return; }
      if(tp > 0 && MathAbs(tp - e) < minD){ Msg("TP خیلی نزدیک قیمت ورود است"); return; }
   }

   ENUM_ORDER_TYPE orderType = (g_pl_dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   ENUM_ORDER_TYPE_TIME pendingTime = ORDER_TIME_GTC;
   datetime expTime = 0;
   ENUM_ORDER_TYPE_FILLING fillMode = GetFillingFor(_Symbol);
   long ordModes = SymbolInfoInteger(_Symbol, SYMBOL_ORDER_MODE);
   if(g_pl_pend)
   {
      long expModes = SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE);
      if((expModes & SYMBOL_EXPIRATION_GTC) != 0) pendingTime = ORDER_TIME_GTC;
      else if((expModes & SYMBOL_EXPIRATION_DAY) != 0) pendingTime = ORDER_TIME_DAY;
      else if((expModes & SYMBOL_EXPIRATION_SPECIFIED_DAY) != 0)
      { pendingTime = ORDER_TIME_SPECIFIED_DAY; expTime = TimeTradeServer() + 86400; }
      else if((expModes & SYMBOL_EXPIRATION_SPECIFIED) != 0)
      { pendingTime = ORDER_TIME_SPECIFIED; expTime = TimeTradeServer() + 86400; }
      else { Msg("این نماد از سفارش معلق پشتیبانی نمی‌کند"); return; }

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
      bool isLim = (orderType == ORDER_TYPE_BUY_LIMIT || orderType == ORDER_TYPE_SELL_LIMIT);
      if(isLim && (ordModes & SYMBOL_ORDER_LIMIT) == 0){ Msg("سفارش Limit روی این نماد مجاز نیست"); return; }
      if(!isLim && (ordModes & SYMBOL_ORDER_STOP) == 0){ Msg("سفارش Stop روی این نماد مجاز نیست"); return; }
      fillMode = ORDER_FILLING_RETURN;
   }
   else if((ordModes & SYMBOL_ORDER_MARKET) == 0)
   { Msg("سفارش مارکت روی این نماد مجاز نیست"); return; }

   bool mktExec = IsMarketExecution(_Symbol);
   // Always pass valid live quote price to OrderCheck (0.0 fails with INVALID_PRICE on many MT5 builds)
   double checkPrice = g_pl_pend ? e : (g_pl_dir > 0 ? ask : bid);
   int dev = (int)MathMax(0, InpSlippage);

   MqlTradeRequest req = {};
   MqlTradeCheckResult chk = {};
   req.action       = g_pl_pend ? TRADE_ACTION_PENDING : TRADE_ACTION_DEAL;
   req.magic        = InpMagic;
   req.symbol       = _Symbol;
   req.volume       = lots;
   req.sl           = sl;
   req.tp           = tp;
   req.deviation    = (ulong)dev;
   req.type         = orderType;
   req.type_filling = fillMode;
   req.price        = checkPrice;
   req.type_time    = pendingTime;
   req.expiration   = expTime;
   req.comment      = "ATLAS";

   bool twoStepStops = false;
   ResetLastError();
   bool chkOK = (OrderCheck(req, chk) && (chk.retcode == 0 || chk.retcode == TRADE_RETCODE_DONE));
   if(!chkOK && chk.retcode == TRADE_RETCODE_INVALID_FILL)
   {
      ENUM_ORDER_TYPE_FILLING tries[3] = {ORDER_FILLING_FOK, ORDER_FILLING_IOC, ORDER_FILLING_RETURN};
      for(int fi = 0; fi < 3; fi++)
      {
         if(tries[fi] == fillMode) continue;
         req.type_filling = tries[fi];
         ResetLastError();
         if(OrderCheck(req, chk) && (chk.retcode == 0 || chk.retcode == TRADE_RETCODE_DONE))
         { fillMode = tries[fi]; chkOK = true; break; }
      }
   }
   if(!chkOK && !g_pl_pend && mktExec && (sl > 0 || tp > 0) && chk.retcode == TRADE_RETCODE_INVALID_STOPS)
   {
      // Strict ECN/Market Execution fallback: open without stops, then attach SL/TP immediately
      req.sl = 0.0; req.tp = 0.0;
      ResetLastError();
      if(OrderCheck(req, chk) && (chk.retcode == 0 || chk.retcode == TRADE_RETCODE_DONE))
      { twoStepStops = true; chkOK = true; }
   }
   if(!chkOK)
   {
      Msg("پیش‌بررسی رد شد: " + (chk.comment != "" ? chk.comment : IntegerToString((int)chk.retcode)));
      return;
   }
   if(chk.margin_free < 0){ Msg("مارجین آزاد کافی نیست"); return; }

   trade.SetAsyncMode(false);
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(dev);
   trade.SetTypeFilling(fillMode);

   bool ok = false;
   double sendPrice = mktExec ? 0.0 : checkPrice;
   double sendSL = twoStepStops ? 0.0 : sl;
   double sendTP = twoStepStops ? 0.0 : tp;
   if(!g_pl_pend)
   {
      if(g_pl_dir > 0) ok = trade.Buy(lots, _Symbol, sendPrice, sendSL, sendTP, "ATLAS");
      else             ok = trade.Sell(lots, _Symbol, sendPrice, sendSL, sendTP, "ATLAS");
   }
   else
   {
      if(orderType == ORDER_TYPE_BUY_LIMIT)       ok = trade.BuyLimit(lots, e, _Symbol, sl, tp, pendingTime, expTime, "ATLAS");
      else if(orderType == ORDER_TYPE_BUY_STOP)   ok = trade.BuyStop(lots, e, _Symbol, sl, tp, pendingTime, expTime, "ATLAS");
      else if(orderType == ORDER_TYPE_SELL_LIMIT) ok = trade.SellLimit(lots, e, _Symbol, sl, tp, pendingTime, expTime, "ATLAS");
      else                                        ok = trade.SellStop(lots, e, _Symbol, sl, tp, pendingTime, expTime, "ATLAS");
   }

   uint rc = trade.ResultRetcode();
   string warnSuffix = (g_pl_rule != "") ? (" | " + g_pl_rule) : "";
   if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL))
   {
      string stopWarn = "";
      if(twoStepStops && (sl > 0 || tp > 0))
      {
         ulong posTicket = 0;
         ulong dealTicket = trade.ResultDeal();
         if(dealTicket > 0 && HistoryDealSelect(dealTicket))
         {
            ulong posId = (ulong)HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
            if(posId > 0 && PositionSelectByTicket(posId) &&
               PositionGetString(POSITION_SYMBOL) == _Symbol &&
               PositionGetInteger(POSITION_MAGIC) == InpMagic)
               posTicket = posId;
         }
         if(posTicket == 0)
         {
            ulong ordTicket = trade.ResultOrder();
            if(ordTicket > 0 && PositionSelectByTicket(ordTicket) &&
               PositionGetString(POSITION_SYMBOL) == _Symbol &&
               PositionGetInteger(POSITION_MAGIC) == InpMagic)
               posTicket = ordTicket;
         }
         if(posTicket == 0)
            stopWarn = " (SL/TP روی تیکت جدید ثبت نشد!)";
         else
         {
            bool modOk = trade.PositionModify(posTicket, sl, tp);
            uint modRc = trade.ResultRetcode();
            if(!modOk || (modRc != TRADE_RETCODE_DONE && modRc != TRADE_RETCODE_NO_CHANGES))
               stopWarn = " (خطا در ثبت SL/TP!)";
         }
      }
      if(rc == TRADE_RETCODE_DONE_PARTIAL)
         Msg("اجرای جزئی انجام شد" + stopWarn + warnSuffix);
      else
         Msg((g_pl_pend ? "سفارش پندینگ ثبت شد" : "معامله باز شد") + stopWarn + warnSuffix);
      CancelPlan();
   }
   else
   {
      string desc = trade.ResultRetcodeDescription();
      if(desc == "") desc = "retcode " + IntegerToString((int)rc);
      Msg("خطا: " + desc);
   }
}

//+------------------------------------------------------------------+
//| مدیریت پوزیشن‌های باز: بستن بخشی، تریلینگ، BE، ریسک‌فری            |
//+------------------------------------------------------------------+
bool SelPos()
{
   if(g_sel != 0 && PositionSelectByTicket(g_sel)) return true;
   // Never silently jump to another position when the selected trade closes (ATL-17).
   g_sel = 0;
   return false;
}
string TrKey(ulong t){ return "tr_" + ToBase36(t); }
bool TrOn(ulong t){ return (PS != "" && GlobalVariableCheck(PS + TrKey(t))); }
//--- backoff state for TrailTick so rejected modifies never spam the server (ATL-15)
ulong g_trailRetryTickets[];
ulong g_trailRetryNextMs[];

void PruneTrailingKeys()
{
   if(PS != "")
   {
      string pref = PS + "tr_";
      int prefLen = StringLen(pref);
      for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
      {
         string nm = GlobalVariableName(i);
         if(StringFind(nm, pref) != 0) continue;
         string suf = StringSubstr(nm, prefLen);
         bool alive = false;
         for(int p = 0; p < PositionsTotal(); p++)
         {
            ulong t = PositionGetTicket(p);
            if(t != 0 && ToBase36(t) == suf){ alive = true; break; }
         }
         if(!alive) GlobalVariableDel(nm);
      }
   }
   // Prune closed tickets from trailing retry backoff arrays
   int n = ArraySize(g_trailRetryTickets);
   if(n > 0)
   {
      int w = 0;
      for(int i = 0; i < n; i++)
      {
         if(PositionSelectByTicket(g_trailRetryTickets[i]))
         {
            g_trailRetryTickets[w] = g_trailRetryTickets[i];
            g_trailRetryNextMs[w]  = g_trailRetryNextMs[i];
            w++;
         }
      }
      if(w != n)
      {
         ArrayResize(g_trailRetryTickets, w);
         ArrayResize(g_trailRetryNextMs, w);
      }
   }
}

bool TrailCanTry(ulong ticket)
{
   ulong nowMs = GetTickCount64();
   for(int i = 0; i < ArraySize(g_trailRetryTickets); i++)
      if(g_trailRetryTickets[i] == ticket)
         return (nowMs >= g_trailRetryNextMs[i]);
   return true;
}
void TrailRecordResult(ulong ticket, bool ok)
{
   ulong nowMs = GetTickCount64();
   int idx = -1;
   for(int i = 0; i < ArraySize(g_trailRetryTickets); i++)
      if(g_trailRetryTickets[i] == ticket){ idx = i; break; }
   if(ok)
   {
      if(idx >= 0) g_trailRetryNextMs[idx] = 0;
      return;
   }
   if(idx < 0)
   {
      idx = ArraySize(g_trailRetryTickets);
      ArrayResize(g_trailRetryTickets, idx + 1);
      ArrayResize(g_trailRetryNextMs, idx + 1);
      g_trailRetryTickets[idx] = ticket;
   }
   g_trailRetryNextMs[idx] = nowMs + 5000; // 5s backoff on rejected modify
}

bool ClosePct(ulong ticket, double pct)
{
   if(!CanSendRequests()){ Msg("اتصال یا مجوز معامله برقرار نیست"); return false; }
   if(!PositionSelectByTicket(ticket)) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   double vol = PositionGetDouble(POSITION_VOLUME);
   double st  = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   double mn  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   double mx  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   if(st <= 0) st = 0.01;
   int digits = 0;
   for(; digits <= 8; digits++) if(MathAbs(st - NormalizeDouble(st, digits)) <= 1e-10) break;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints((int)MathMax(0, InpSlippage));
   SetFillingFor(sym);

   if(pct >= 99.999)
   {
      bool fullSent = trade.PositionClose(ticket);
      uint fullCode = trade.ResultRetcode();
      if(fullSent && (fullCode == TRADE_RETCODE_DONE || fullCode == TRADE_RETCODE_DONE_PARTIAL))
      {
         if(!PositionSelectByTicket(ticket)) return true;
         Msg("فقط بخشی بسته شد؛ باقی‌مانده باز است");
         return false;
      }
      Msg("خطا: " + trade.ResultRetcodeDescription());
      return false;
   }

   double cv = NormalizeDouble(mn + MathFloor((vol * pct / 100.0 - mn) / st + 1e-9) * st, MathMin(digits, 8));
   if(vol * pct / 100.0 < mn - 1e-12) cv = 0;
   if(mx > 0 && cv > mx) cv = NormalizeDouble(mx, MathMin(digits, 8));
   if(cv < mn - 1e-12 || vol - cv < mn - 1e-12){ Msg("حجم برای بستن بخشی کافی نیست"); return false; }

   bool hedging = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   bool sent = false;
   if(hedging)
      sent = trade.PositionClosePartial(ticket, cv);
   else
   {
      // Re-verify ticket right before sending opposite netting deal (ATL-14)
      if(!PositionSelectByTicket(ticket) || PositionGetDouble(POSITION_VOLUME) < cv - 1e-12)
      { Msg("پوزیشن تغییر کرده؛ بستن بخشی لغو شد"); return false; }
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double refPrice = SymbolInfoDouble(sym, buy ? SYMBOL_BID : SYMBOL_ASK);
      if(refPrice <= 0)
      { Msg("قیمت لحظه‌ای در دسترس نیست"); return false; }
      ENUM_ORDER_TYPE_FILLING fm = GetFillingFor(sym);
      MqlTradeRequest req = {};
      MqlTradeCheckResult chk = {};
      req.action = TRADE_ACTION_DEAL;
      req.magic = InpMagic;
      req.symbol = sym;
      req.volume = cv;
      req.type = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      req.price = refPrice;
      req.deviation = (ulong)MathMax(0, InpSlippage);
      req.type_filling = fm;
      req.comment = "ATLAS partial close";
      bool chkOK = (OrderCheck(req, chk) && (chk.retcode == 0 || chk.retcode == TRADE_RETCODE_DONE));
      if(!chkOK && chk.retcode == TRADE_RETCODE_INVALID_FILL)
      {
         ENUM_ORDER_TYPE_FILLING tries[3] = {ORDER_FILLING_FOK, ORDER_FILLING_IOC, ORDER_FILLING_RETURN};
         for(int fi = 0; fi < 3; fi++)
         {
            if(tries[fi] == fm) continue;
            req.type_filling = tries[fi];
            if(OrderCheck(req, chk) && (chk.retcode == 0 || chk.retcode == TRADE_RETCODE_DONE))
            { fm = tries[fi]; chkOK = true; break; }
         }
      }
      if(!chkOK)
      { Msg("پیش‌بررسی بستن بخشی رد شد"); return false; }
      trade.SetTypeFilling(fm);
      sent = buy ? trade.Sell(cv, sym, refPrice, 0, 0, "ATLAS partial close")
                 : trade.Buy(cv, sym, refPrice, 0, 0, "ATLAS partial close");
   }
   uint rc = trade.ResultRetcode();
   if(sent && rc == TRADE_RETCODE_DONE) return true;
   if(sent && rc == TRADE_RETCODE_DONE_PARTIAL)
   { Msg("بستن بخشی فقط تا حدی اجرا شد"); return false; }
   Msg("خطا: " + trade.ResultRetcodeDescription());
   return false;
}

bool MoveToBE(ulong ticket)
{
   if(!CanSendRequests()){ Msg("اتصال یا مجوز اصلاح SL برقرار نیست"); return false; }
   if(!PositionSelectByTicket(ticket)) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0){ Msg("قیمت لحظه‌ای در دسترس نیست"); return false; }
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   double freeze = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL) * pt;
   double ref = buy ? bid : ask;
   if(freeze > 0 && ((sl > 0 && MathAbs(ref - sl) < freeze) || (tp > 0 && MathAbs(ref - tp) < freeze)))
   { Msg("قیمت در محدوده Freeze بروکر است"); return false; }
   double minD = MinStopDist(sym, true);
   double nsl = RoundToTick(sym, open);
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
   if(!SelPos()){ Msg("ابتدا یک پوزیشن را انتخاب کن"); return; }
   if(ClosePct(g_sel, s_part))
      Msg(s_part >= 99.999 ? "کل معامله بسته شد" : "بخشی از معامله بسته شد");
}
void ActBE(){ if(!SelPos()){ Msg("ابتدا یک پوزیشن را انتخاب کن"); return; } if(MoveToBE(g_sel)) Msg("SL به نقطه ورود رفت"); }
void ActRF()
{
   if(!SelPos()){ Msg("ابتدا یک پوزیشن را انتخاب کن"); return; }
   if(!MoveToBE(g_sel)) return;
   if(ClosePct(g_sel, 50.0)) Msg("ریسک‌فری شد: نیمی از حجم بسته و SL روی ورود");
   else Msg("SL روی ورود رفت (بستن نیمی از حجم ممکن نشد)");
}
void ActTR()
{
   if(!SelPos()){ Msg("ابتدا یک پوزیشن را انتخاب کن"); return; }
   if(TrOn(g_sel)){ GlobalVariableDel(PS + TrKey(g_sel)); Msg("تریلینگ خاموش شد"); return; }
   if(!CanSendRequests()){ Msg("اتصال یا مجوز معامله برقرار نیست"); return; }
   string sym = PositionGetString(POSITION_SYMBOL);
   bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL);
   double cur = SymbolInfoDouble(sym, buy ? SYMBOL_BID : SYMBOL_ASK);
   double minD = MinStopDist(sym, true);
   double d = 0;
   if(sl > 0 && ((buy && sl < open) || (!buy && sl > open)))
      d = MathAbs(open - sl);
   else if(sl > 0 && cur > 0)
      d = MathAbs(cur - sl);
   if(d <= 0) d = GetATRForSymbol(sym);
   if(d <= 0 && cur > 0) d = cur * 0.003;
   if(d <= 0){ Msg("فاصله تریلینگ قابل محاسبه نیست"); return; }
   d = MathMax(d, minD * 2.0);
   SGVSet(TrKey(g_sel), d);
   Msg("تریلینگ روشن شد");
}
void ActClose(ulong t)
{
   if(!CanSendRequests()){ Msg("اتصال یا مجوز بستن معامله برقرار نیست"); return; }
   if(!PositionSelectByTicket(t)) return;
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints((int)MathMax(0, InpSlippage));
   SetFillingFor(PositionGetString(POSITION_SYMBOL));
   bool sent = trade.PositionClose(t);
   uint rc = trade.ResultRetcode();
   if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL))
   {
      if(!PositionSelectByTicket(t)) Msg("معامله بسته شد");
      else Msg("بخشی بسته شد؛ باقی‌مانده باز است");
   }
   else Msg("خطا: " + trade.ResultRetcodeDescription());
}

//--- تریلینگ: فاصله ثابت از قیمت، فقط در جهت سود (با گارد quote صفر، tick_size، FREEZE_LEVEL و backoff)
void TrailTick()
{
   if(!CanSendRequests()) return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !TrOn(t) || !PositionSelectByTicket(t)) continue;
      if(!TrailCanTry(t)) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double d = SGVGet(TrKey(t), 0);
      if(d <= 0) continue;
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      if(bid <= 0 || ask <= 0) continue;
      double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
      double freeze = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL) * pt;
      double ref = buy ? bid : ask;
      if(freeze > 0 && ((sl > 0 && MathAbs(ref - sl) < freeze) || (tp > 0 && MathAbs(ref - tp) < freeze))) continue;
      double minD = MinStopDist(sym, true), step = MathMax(d * 0.1, pt);
      if(buy)
      {
         double nsl = RoundToTick(sym, bid - d);
         if(nsl > 0 && nsl > sl + step && bid - nsl >= minD)
         {
            bool sent = trade.PositionModify(t, nsl, tp);
            uint rc = trade.ResultRetcode();
            bool ok = (sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_NO_CHANGES));
            TrailRecordResult(t, ok);
            if(!ok) Print("ATLAS TrailTick failed #", t, ": ", trade.ResultRetcodeDescription());
         }
      }
      else
      {
         double nsl = RoundToTick(sym, ask + d);
         if(nsl > 0 && (sl <= 0 || nsl < sl - step) && nsl - ask >= minD)
         {
            bool sent = trade.PositionModify(t, nsl, tp);
            uint rc = trade.ResultRetcode();
            bool ok = (sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_NO_CHANGES));
            TrailRecordResult(t, ok);
            if(!ok) Print("ATLAS TrailTick failed #", t, ": ", trade.ResultRetcodeDescription());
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
      double step = (s_riskpct < 0.1 || (dir < 0 && s_riskpct <= 0.1 + 1e-9)) ? 0.01 : 0.1;
      s_riskpct = MathMax(0.01, MathMin(100.0, MathRound((s_riskpct + dir * step) * 100.0) / 100.0));
   }
   else
   {
      double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      double vl = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);
      if(st <= 0) st = 0.01;
      if(mn <= 0) mn = st;
      if(mx < mn) mx = mn;
      if(vl > 0 && vl < mx) mx = vl;
      double raw = MathMax(mn, MathMin(mx, s_lot + dir * st));
      s_lot = NormalizeDouble(mn + MathRound((raw - mn) / st) * st, LotDigits());
      s_lot = MathMax(mn, MathMin(mx, s_lot));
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
   int maxPage = (total > 0) ? ((total - 1) / 3) : 0;
   if(g_posPage > maxPage) g_posPage = maxPage;
   if(g_posPage < 0) g_posPage = 0;
   int startIdx = g_posPage * 3;
   int rows = MathMin(3, MathMax(0, total - startIdx));
   int hsum = g_pl_on ? 32 : 0;
   int secH = 4 + 22 + rows * 24 + (total > 3 ? 18 : 0) + (total > 0 ? 24 : 0) + 26 + 4;
   int yc = HDR_H + 14;
   int ys2 = yc + 98 + hsum;
   int H = g_min ? HDR_H : ys2 + secH + ((g_msg != "" || g_noSLActiveCount > 0) ? 18 : 0) + 6 + MT;
   DrawFrame(H, "Trade");
   if(g_min){ ChartRedraw(); return; }
   MainTabs();
   g_yoff = MT;
   g_bfs = 8;
   int W = PW;
   int y = yc;
   Rect("sec1", 4, y - 11, W - 8, 106, COL_CARD, COL_CARD);

   //--- ردیف مقدار: - مقدار + حالت CL
   Btn("tr_minus", "-", 11, y, 20, 27, COL_BTN2, "", COL_TXT);
   EditKeep("e_tv", s_rmode ? Fmt(s_riskpct) : DoubleToString(s_lot, LotDigits()), 32, y, 78, 27);
   Btn("tr_plus", "+", 110, y, 20, 27, COL_BTN2, "", COL_TXT);
   Btn("tr_mode", s_rmode ? "%" : "Lot", 135, y, 40, 27, COL_BTN2, s_rmode ? "Risk % mode" : "Fixed lot mode", COL_TXT);
   Btn("tr_cl", (s_panelNoSL == PANEL_SL_ALLOW && g_pl_on) ? (g_pl_slOn ? "SL" : "NoSL") : "CL",
       189, y, 50, 27, (s_panelNoSL == PANEL_SL_ALLOW && g_pl_on && !g_pl_slOn) ? cWarn : COL_BTN2,
       (s_panelNoSL == PANEL_SL_ALLOW && g_pl_on) ? "Toggle SL ON/OFF" : "Clear plan",
       (s_panelNoSL == PANEL_SL_ALLOW && g_pl_on && !g_pl_slOn) ? clrBlack : COL_TXT);

   //--- Buy / Sell / Set
   y += 36;
   color bBuy  = g_light ? Mix(COL_CARD, cUp, 0.40)   : C'30,54,60';
   color bSell = g_light ? Mix(COL_CARD, cDown, 0.40) : C'80,37,58';
   color tcB = g_light ? COL_TXT : C'176,205,200', tcS = g_light ? COL_TXT : C'214,178,194';
   Btn("tr_buy",  "Buy",  11, y, 79, 23, bBuy, "", tcB);
   Btn("tr_sell", "Sell", 94, y, 79, 23, bSell, "", tcS);
   Rect("trsep", 181, y, 1, 50, COL_CBORD, COL_CBORD);
   color tsetBg = !g_pl_on ? COL_BTN2 : (g_pl_bad != "" ? cDown : (g_pl_rule != "" ? cWarn : clrWhite));
   color tsetFg = !g_pl_on ? COL_TXT  : (g_pl_bad != "" ? clrWhite : clrBlack);
   Btn("tr_set", "Set >", 189, y, 50, 23, tsetBg, "", tsetFg);
   y += 27;
   Btn("tr_pbuy",  "Pend. Buy",  11, y, 79, 23, bBuy, "", tcB);
   Btn("tr_psell", "Pend. Sell", 94, y, 79, 23, bSell, "", tcS);
   Btn("tr_cancel", "Cancel", 189, y, 50, 23, COL_BTN2, "", COL_TXT);

   //--- خلاصه پلن (کوتاه‌شده تا از عرض 250px بیرون نزند — ATL-30)
   if(g_pl_on)
   {
      double b = g_pl_base > 0 ? g_pl_base : 1.0;
      string vio = g_pl_bad != "" ? g_pl_bad : g_pl_rule;
      string sumTxt = PlanHasSL()
         ? StringFormat("Lot %s | %.1f%% (%.0f %s)", DoubleToString(g_pl_lots, LotDigits()), g_pl_risk / b * 100.0, g_pl_risk, c_cur)
         : StringFormat("Lot %s | NO SL", DoubleToString(g_pl_lots, LotDigits()));
      Lbl("trsum", sumTxt, 10, yc + 98, COL_TXT, 8, ANCHOR_LEFT_UPPER);
      if(vio != "")
      {
         string vt = (StringLen(vio) > 36) ? (StringSubstr(vio, 0, 33) + "...") : vio;
         Lbl("trvio", vt, 10, yc + 112, (g_pl_bad != "" ? cDown : cWarn), 8, ANCHOR_LEFT_UPPER, true);
      }
      else
         Lbl("trvio", StringFormat("R/R 1:%.2f | Spr %d", g_pl_rr, (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)),
             10, yc + 112, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
   }

   //--- کارت پوزیشن‌های باز (ذخیره ticket واقعی هر ردیف — حذف race شرطی ATL-17)
   y = ys2;
   Rect("sec2", 4, y, W - 8, secH, COL_CARD, COL_CARD);
   y += 4;
   Lbl("tph_l", "Open Positions", 14, y + 4, COL_MUTED, 9, ANCHOR_LEFT_UPPER);
   Rect("tph_nb", 112, y + 2, 22, 17, COL_BTN2, COL_BTN2);
   Lbl("tph_n", IntegerToString(total), 123, y + 10, COL_TXT, 8, ANCHOR_CENTER, true);
   y += 22;
   if(g_sel != 0 && !PositionSelectByTicket(g_sel)) g_sel = 0;
   double sumP = 0;
   for(int i = 0; i < total; i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      sumP += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   double bal = MathMax(AccountInfoDouble(ACCOUNT_BALANCE), 1.0);
   for(int r = 0; r < 3; r++) g_rowTickets[r] = 0;
   for(int r = 0; r < rows; r++)
   {
      ulong t = TicketAtRow(startIdx + r);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      g_rowTickets[r] = t;
      string rid = IntegerToString(r);
      bool sel = (t == g_sel);
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double pr = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      string fullSym = PositionGetString(POSITION_SYMBOL);
      string symS = (StringLen(fullSym) > 7) ? StringSubstr(fullSym, 0, 7) : fullSym;
      Btn("pr_" + rid, "", 8, y, W - 16, 22, sel ? Mix(COL_CARD2, COL_BTN, 0.35) : COL_CARD2);
      Lbl("pr_" + rid + "_a", symS, 12, y + 5, COL_TXT, 7, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_b", buy ? "B" : "S", 62, y + 5, buy ? cUp : cDown, 7, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_c", DoubleToString(PositionGetDouble(POSITION_VOLUME), LotDigitsFor(fullSym)), 74, y + 5, COL_MUTED, 7, ANCHOR_LEFT_UPPER);
      Lbl("pr_" + rid + "_d", (pr >= 0 ? "+" : "") + DoubleToString(pr, 1), 116, y + 5, pr >= 0 ? cUp : cDown, 7, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_e", StringFormat("%s%.1f%%", pr >= 0 ? "+" : "", pr / bal * 100.0), 166, y + 5, COL_MUTED, 7, ANCHOR_LEFT_UPPER);
      if(TrOn(t)) Lbl("pr_" + rid + "_f", "T", 208, y + 5, cInfo, 7, ANCHOR_LEFT_UPPER, true);
      else ObjectDelete(0, P + "pr_" + rid + "_f");
      Btn("px_" + rid, "x", W - 8 - 20, y + 2, 18, 18, COL_BTN2, "Close position", COL_TXT);
      y += 24;
   }
   if(total > 3)
   {
      Btn("pg_prev", "<", 10, y, 24, 15, COL_BTN2, "Prev", COL_TXT);
      Lbl("pmore", IntegerToString(g_posPage + 1) + "/" + IntegerToString(maxPage + 1), W / 2, y + 7, COL_MUTED, 7, ANCHOR_CENTER);
      Btn("pg_next", ">", W - 34, y, 24, 15, COL_BTN2, "Next", COL_TXT);
      y += 18;
   }

   //--- دکمه‌های عملیات روی پوزیشن انتخابی
   if(total > 0)
   {
      bool tron = (g_sel != 0 && TrOn(g_sel));
      int bw = (W - 16 - 9) / 4;
      Btn("ac_part", DoubleToString(s_part, 0) + "%", 8, y, bw, 20, g_light ? Mix(COL_CARD, COL_BTN, 0.45) : C'31,52,88', "Partial close", COL_TXT);
      Btn("ac_tr", tron ? "TR ✓" : "TR", 8 + bw + 3, y, bw, 20, COL_BTN2, "Trailing stop", tron ? cUp : COL_TXT);
      Btn("ac_be", "BE", 8 + 2 * (bw + 3), y, bw, 20, COL_BTN2, "Move SL to entry", COL_TXT);
      Btn("ac_rf", "RF", 8 + 3 * (bw + 3), y, bw, 20, COL_BTN2, "Risk free: close half and SL to entry", COL_TXT);
      y += 24;
   }

   //--- Total Profit
   color pc = sumP >= 0 ? cUp : cDown;
   Lbl("tpr_l", "Total", 14, y + 6, COL_TXT, 8, ANCHOR_LEFT_UPPER, true);
   Rect("tpr_b", 58, y + 3, W - 70, 20, g_light ? Tint(pc) : C'19,26,40', g_light ? pc : C'30,40,53');
   Lbl("tpr_v", StringFormat("%s%.2f %s (%s%.2f%%)", sumP >= 0 ? "+" : "", sumP, c_cur, sumP >= 0 ? "+" : "", sumP / bal * 100.0),
       58 + (W - 70) / 2, y + 13, pc, 8, ANCHOR_CENTER, true);
   y = ys2 + secH + 4;
   if(g_msg != "")
   {
      string mt = (StringLen(g_msg) > 38) ? (StringSubstr(g_msg, 0, 35) + "...") : g_msg;
      Lbl("trmsg", mt, W - 10, y, cWarn, 8, ANCHOR_RIGHT_UPPER, true);
   }
   else if(g_noSLActiveCount > 0)
   {
      string nt = g_noSLGraceExpired
         ? ("No-SL x" + IntegerToString(g_noSLActiveCount) + "!")
         : ("SL? " + IntegerToString(g_noSLMinGraceLeft) + "s (x" + IntegerToString(g_noSLActiveCount) + ")");
      Lbl("trmsg", nt, W - 10, y, g_noSLGraceExpired ? cDown : cWarn, 8, ANCHOR_RIGHT_UPPER, true);
   }
   else ObjectDelete(0, P + "trmsg");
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
   if(!g_accountReady) return;
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();

   // Refresh persisted GVs daily so nothing expires under MT5's 28-day TTL.
   datetime localNow = TimeLocal();
   if(g_lastPersistTouch == 0) g_lastPersistTouch = localNow;
   else if(localNow - g_lastPersistTouch >= 86400)
   {
      TouchPersistentGVs();
      g_lastPersistTouch = localNow;
   }

   c_bal    = AccountInfoDouble(ACCOUNT_BALANCE);
   c_eq     = AccountInfoDouble(ACCOUNT_EQUITY);
   c_credit = AccountInfoDouble(ACCOUNT_CREDIT);
   c_cur    = AccountInfoString(ACCOUNT_CURRENCY);
   double eqNoCredit = c_eq - c_credit;

   //--- ریست روزانه (با حفظ g_recovering تا رسیدن زمان واقعی روز جدید — ATL-07, ATL-08, ATL-42)
   datetime ds = DayStart(now);
   if(g_dayKey == 0 || ds > g_dayKey)
   {
      bool running = (g_dayKey != 0 && ds > g_dayKey);
      double base = c_bal;
      double cfToday = 0.0;
      bool est = false;

      if(running && g_recovering)
      {
         double recon = c_bal;
         if(BalAtDayStart(ds, recon, cfToday))
         {
            base = recon;
            if(s_higher)
            {
               if((datetime)SGVGet("dayEqKey", 0) == ds)
                  base = MathMax(base, SGVGet("dayEq", base));
               else
                  est = true; // Equity at offline reset is not in MT5 deal history
            }
         }
         else
         {
            base = (s_higher ? MathMax(c_bal, eqNoCredit) : c_bal);
            est = true;
         }
         SGVSet("dayEq", base);
         SGVSet("dayEqKey", (double)ds);
      }
      else if(running || g_fresh)
      {
         base = s_higher ? MathMax(c_bal, eqNoCredit) : c_bal;
         SGVSet("dayEq", MathMax(c_bal, eqNoCredit));
         SGVSet("dayEqKey", (double)ds);
      }
      else
      {
         double recon = c_bal;
         if(BalAtDayStart(ds, recon, cfToday))
         {
            base = recon;
            if(s_higher)
            {
               if((datetime)SGVGet("dayEqKey", 0) == ds)
                  base = MathMax(base, SGVGet("dayEq", base));
               else
                  est = true;
            }
         }
         else
         {
            base = s_higher ? MathMax(c_bal, eqNoCredit) : c_bal;
            est = true;
         }
         SGVSet("dayEq", base);
         SGVSet("dayEqKey", (double)ds);
      }

      if(MathAbs(cfToday) > 1e-6)
      {
         g_cashflowWarn = true;
         g_lastCashflowToday = cfToday;
      }
      else if(running)
      {
         g_cashflowWarn = false;
         g_lastCashflowToday = 0.0;
      }

      g_fresh = false;
      g_recovering = false;
      g_dayKey = ds;
      g_dayRef = base;
      g_dayRefEst = est;
      g_warnDaily = false;
      g_warnRisk = false;
      if(running && g_blocked == 1 && s_unblock) g_blocked = 0;
      SaveState();
   }
   else if(g_recovering && TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      g_recovering = false;
   }

   if(eqNoCredit > g_peak)
   {
      g_peak = eqNoCredit;
      SGVSet("peak", g_peak);
   }

   bool dEn = (s_daily > 0 && s_account > 0);
   bool tEn = (s_max > 0 && s_account > 0);

   //--- زیان روزانه (بدون کردیت تا واریز/اعتبار بروکر محاسبه را مسموم نکند)
   c_dailyLimit = s_account * s_daily / 100.0;
   c_dailyLoss  = MathMax(0.0, g_dayRef - eqNoCredit);
   c_dailyLeft  = dEn ? c_dailyLimit - c_dailyLoss : 1e12;

   //--- افت کل
   double top = s_trailing ? g_peak : s_account;
   c_floor = s_account * (1.0 - s_max / 100.0);
   if(s_trailing)
   {
      c_floor = g_peak - s_account * s_max / 100.0;
      if(c_floor > s_account) c_floor = s_account;
   }
   double totalLeft = tEn ? eqNoCredit - c_floor : 1e12;
   c_ddUsed  = MathMax(0.0, top - eqNoCredit);
   c_ddLimit = top - c_floor;
   c_ddRatio = (tEn && c_ddLimit > 0) ? c_ddUsed / c_ddLimit : 0;

   //--- تارگت
   c_target = s_account * s_target / 100.0;
   c_profit = (eqNoCredit - s_account) - g_carryFloating;
   c_pRatio = c_target > 0 ? c_profit / c_target : 0;

   // Cached trading-day counter (ATL-20, ATL-38, ATL-43)
   if(refreshStats || g_lastDayStatsTime == 0 || localNow - g_lastDayStatsTime >= 30)
   {
      int td = c_tdays;
      if(CountTradingDays(g_start, td))
      {
         c_tdays = td;
         g_historyError = false;
      }
      else g_historyError = true;
      g_lastDayStatsTime = localNow;
   }
   c_elapsed = (int)MathMax(0, (long)((now - g_start) / 86400));

   //--- وضعیت قوانین (اصل کلی: فقط هشدار و نمایش، هیچ بستن یا قفل‌کردن دسترسی!)
   // Max DD always dominates Daily DD / Pass / Expiry (ATL-03).
   if(tEn && totalLeft <= 0 && g_blocked != 2)
   {
      g_blocked = 2; SaveState();
      if(s_alerts) Alert("ATLAS (هشدار): حد افت کل نقض شد! هیچ معامله‌ای بسته نشد.");
   }
   else if(dEn && c_dailyLeft <= 0 && g_blocked == 0)
   {
      g_blocked = 1; SaveState();
      if(s_alerts) Alert("ATLAS (هشدار): حد زیان روزانه نقض شد! هیچ معامله‌ای بسته نشد.");
   }
   else if(g_blocked == 0 && !g_passed && c_target > 0 && c_profit >= c_target &&
           c_tdays >= (int)s_mindays && PositionsTotal() == 0 && OrdersTotal() == 0)
   {
      g_passed = true;
      if(s_stop) g_blocked = 3;
      SaveState();
      if(s_alerts) Alert("ATLAS: تبریک! تارگت سود و حداقل روز معاملاتی کامل شد.");
   }
   else if(g_blocked == 0 && s_maxdays > 0 && c_elapsed >= (int)s_maxdays)
   {
      g_blocked = 4; SaveState();
      if(s_alerts) Alert("ATLAS (هشدار): مهلت چالش تمام شد.");
   }
   else if(g_blocked == 4 && (s_maxdays <= 0 || c_elapsed < (int)s_maxdays))
   {
      // Allow recovering expiry warning if user extends s_maxdays or reduces e_back (ATL-19).
      g_blocked = 0; SaveState();
   }

   //--- محاسبه ریسک و پایش بدون SL (بدون بستن خودکار — اصل کلی کاربر)
   CalcRisk();
   UpdateNoSLTracker();

   //--- هشدارها با hysteresis و ذخیره پایدار (ATL-06, ATL-23)
   double warnFrac = s_warn / 100.0;
   double resetFrac = MathMax(0.0, (s_warn - 10.0) / 100.0);
   double dRatioNow = (dEn && c_dailyLimit > 0) ? c_dailyLoss / c_dailyLimit : 0.0;
   if(dRatioNow < resetFrac) g_warnDaily = false;
   if(c_ddRatio < resetFrac) g_warnTotal = false;

   double pendRisk = 0, pendPnl = 0;
   int pendNoSL = 0, pendErr = 0;
   CalcPendingRisk(pendRisk, pendPnl, pendNoSL, pendErr);
   if(PositionsTotal() == 0 && OrdersTotal() == 0) g_warnRisk = false;
   else if(dEn && (c_totalRisk + pendRisk) < c_dailyLeft) g_warnRisk = false;

   if(s_alerts && g_blocked == 0)
   {
      if(!g_warnDaily && dEn && c_dailyLimit > 0 && dRatioNow >= warnFrac)
      { g_warnDaily = true; SaveState(); Alert("ATLAS: به ", DoubleToString(s_warn, 0), "% حد زیان روزانه رسیدی!"); }
      if(!g_warnTotal && tEn && c_ddRatio >= warnFrac)
      { g_warnTotal = true; SaveState(); Alert("ATLAS: به ", DoubleToString(s_warn, 0), "% حد افت کل رسیدی!"); }
      if(IsFloatRiskActive() && !g_warnRisk && dEn && (PositionsTotal() > 0 || OrdersTotal() > 0) &&
         c_dailyLeft > 0 && (c_totalRisk + pendRisk) >= c_dailyLeft)
      { g_warnRisk = true; SaveState(); Alert("ATLAS: ریسک باز+معلق از زیان روزانه باقی‌مانده بیشتر است!"); }
      if(!g_warnCalcErr && (c_riskErr + pendErr) > 0)
      { g_warnCalcErr = true; Alert("ATLAS: خطای محاسبه ریسک در برخی معاملات/پندینگ‌ها (OrderCalcProfit)."); }
      else if((c_riskErr + pendErr) == 0) g_warnCalcErr = false;
   }

   //--- مدیریت سرمایه: تریلینگ، پلن روی چارت
   if(g_msg != "" && TimeLocal() - g_msgT > 12) g_msg = "";
   TrailTick();
   PlanTick();

   if(drawPanel && !g_drag && g_pl_drag == 0)
   {
      if(g_page == 0) DrawStatus();
      else if(g_page == 1)
      {
         // Refresh close-confirm button and status banner in-place without disturbing EditBox focus
         bool confirmClose = (g_confirmCloseMs > 0 && GetTickCount64() < g_confirmCloseMs);
         if(ObjectFind(0, P + "btn_close") >= 0)
         {
            string curTxt = ObjectGetString(0, P + "btn_close", OBJPROP_TEXT);
            string wantTxt = confirmClose ? "×?" : "×";
            if(curTxt != wantTxt)
            {
               g_yoff = 0;
               Btn("btn_close", wantTxt, PWM - 34, 8, 26, 22, confirmClose ? cDown : COL_HDR,
                   confirmClose ? "Click again to remove EA" : "Close (remove EA)", confirmClose ? clrWhite : COL_MUTED);
               ChartRedraw();
            }
         }
         if(g_msg == "" && ObjectFind(0, P + "stmsg") >= 0)
         {
            ObjectDelete(0, P + "stmsg");
            ChartRedraw();
         }
      }
      else if(g_page == 2)
      {
         // Structural-only signature: never destroy e_tv mid-typing on transient message/warning changes
         long sig = ((long)PositionsTotal() & 0xFFFF)
                  | ((long)g_posPage << 16)
                  | ((long)(g_pl_on ? 1 : 0) << 24);
         if(sig != g_sig){ g_sig = sig; Redraw(); }
         else DrawTrade();
      }
   }
}

//+------------------------------------------------------------------+
bool InitAccountState()
{
   long login = AccountInfoInteger(ACCOUNT_LOGIN);
   string server = AccountInfoString(ACCOUNT_SERVER);
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(login <= 0 || server == "" || bal <= 0) return false;

   string scope = AccountScope();
   string loginB36 = ToBase36((ulong)login);
   string chartB36 = ToBase36((ulong)ChartID());
   // Compact keys strictly <= 63 chars; PC isolates chart-local layout/theme/original colors.
   P  = "AT_"  + loginB36 + "_" + scope + "_";
   PS = "ATS_" + loginB36 + "_" + scope + "_";
   PC = "ATC_" + loginB36 + "_" + chartB36 + "_";
   PL = "ATP_" + loginB36 + "_" + chartB36 + "_";

   LoadSettings();

   // Check both new compact PS and legacy PGS_ state so upgrading preserves existing challenge state.
   string legacyPS = "PGS_" + (string)login + "_" + LegacyAccountScope() + "_";
   if(!GlobalVariableCheck(PS + "start") && GlobalVariableCheck(legacyPS + "start"))
   {
      SGVSet("start",        SafeGVGet(legacyPS + "start", (double)TimeCurrent()));
      SGVSet("startBal",     SafeGVGet(legacyPS + "startBalance", bal));
      SGVSet("dayKey",       SafeGVGet(legacyPS + "dayKey", 0));
      SGVSet("dayRef",       SafeGVGet(legacyPS + "dayRef", bal));
      SGVSet("peak",         SafeGVGet(legacyPS + "peak", MathMax(bal, AccountInfoDouble(ACCOUNT_EQUITY))));
      SGVSet("blocked",      SafeGVGet(legacyPS + "blocked", 0));
      SGVSet("dayEq",        SafeGVGet(legacyPS + "dayEq", bal));
      SGVSet("dayEqKey",     SafeGVGet(legacyPS + "dayEqKey", 0));
   }

   if(!GlobalVariableCheck(PS + "start"))
      ResetChallenge();
   else
      LoadState();

   PruneTrailingKeys();
   g_recovering = true;
   LoadLayout();
   g_theme = (int)CGVGet("theme", 0);
   if(g_theme < 0 || g_theme > 5) g_theme = 0;
   SetPanelPalette();
   if(g_theme > 0) ApplyChart();
   g_accountReady = true;
   return true;
}

int OnInit()
{
   g_atr = iATR(_Symbol, _Period, 14);
   g_page = 0;
   g_accountReady = false;
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   EventSetTimer(1);
   if(InitAccountState()) Update();
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   EventKillTimer();
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, false);
   ClearUI();
   if(PL != "") ObjectsDeleteAll(0, PL);
   RestoreChartShift();
   // Restore original chart colors ONLY on actual EA removal, never on TF switch / recompile (ATL-35)
   if(reason == REASON_REMOVE || reason == REASON_CLOSE || reason == REASON_CHARTCLOSE)
   {
      if(g_theme > 0) RestoreOriginals();
      DeleteOriginals();
   }
   if(g_atr != INVALID_HANDLE) IndicatorRelease(g_atr);
   ReleaseATRCache();
   ChartRedraw();
}
//--- نگه‌داشتن نشانگرهای تاریخچه معاملات متاتریدر پشت پنل (throttled + dirty-check — ATL-38)
void SendTradeHistoryToBack()
{
   datetime lnow = TimeLocal();
   if(g_lastBackScan != 0 && lnow - g_lastBackScan < 10) return;
   g_lastBackScan = lnow;
   int total = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
   {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "autotrade") != 0) continue;
      if(ObjectGetInteger(0, name, OBJPROP_BACK) == 0)
         ObjectSetInteger(0, name, OBJPROP_BACK, true);
   }
}

void OnTick()  { if(!g_accountReady) return; Update(false, false); }
void OnTimer()
{
   if(!g_accountReady)
   {
      if(InitAccountState()) Update(true, true);
      return;
   }
   // Recover from stuck drag if mouse-up happened outside chart window (ATL-34)
   if((g_drag || g_pl_drag != 0) && g_dragStartMs > 0 && GetTickCount64() - g_dragStartMs > 15000)
   {
      g_drag = false; g_pl_drag = 0; g_dragStartMs = 0;
      ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
      SaveLayout();
   }
   Update(false, true);
   SendTradeHistoryToBack();
}
void OnTrade()
{
   if(!g_accountReady) return;
   PruneTrailingKeys();
   g_lastBackScan = 0;
   Update(true, true);
   SendTradeHistoryToBack();
}
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(!g_accountReady) return;
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD ||
      trans.type == TRADE_TRANSACTION_POSITION ||
      trans.type == TRADE_TRANSACTION_ORDER_ADD ||
      trans.type == TRADE_TRANSACTION_ORDER_UPDATE)
   {
      UpdateNoSLTracker();
      if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
         g_lastDayStatsTime = 0;
      Update(trans.type == TRADE_TRANSACTION_DEAL_ADD, true);
   }
}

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
   if(!g_accountReady) return;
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
            g_dragStartMs = GetTickCount64();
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
         int visH = g_min ? HDR_H : (g_panelH > HDR_H ? g_panelH : HDR_H);
         nx = MathMax(0, MathMin(nx, MathMax(0, cw - S(PW))));
         ny = MathMax(0, MathMin(ny, MathMax(0, ch - S(visH))));
         if(nx != g_px || ny != g_py) MovePanel(nx - g_px, ny - g_py);
      }
      else if(!down && g_drag)
      {
         g_drag = false;
         g_dragStartMs = 0;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
         SaveLayout();
      }
      g_prevDown = down;
      return;
   }
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      if(g_drag || g_pl_drag != 0)
      {
         g_drag = false; g_pl_drag = 0; g_dragStartMs = 0;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
      }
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
         StringFind(k, "ac_") == 0 || StringFind(k, "px_") == 0 || StringFind(k, "pr_") == 0 ||
         StringFind(k, "mt") == 0 || StringFind(k, "pg_") == 0 || StringFind(k, "opt_") == 0 ||
         k == "float_toggle")
         ObjectSetInteger(0, sp, OBJPROP_STATE, false);

      if(k == "btn_close")
      {
         // Non-blocking two-step in-panel confirmation (replaces modal MessageBox — Q11)
         if(g_confirmCloseMs > 0 && GetTickCount64() < g_confirmCloseMs)
            ExpertRemove();
         else
         {
            g_confirmCloseMs = GetTickCount64() + 5000;
            Msg("برای حذف اکسپرت، دوباره روی × کلیک کن");
            Redraw();
         }
      }
      else if(k == "btn_min"){ g_min = !g_min; ClampPanel(); SaveLayout(); Redraw(); }
      else if(k == "btn_scale")
      {
         g_scale = (g_scale < 0.95) ? 1.0 : ((g_scale < 1.05) ? 1.15 : 0.9);
         ClampPanel(); SaveLayout(); Redraw();
      }
      else if(StringLen(k) >= 3 && StringFind(k, "th") == 0 && StringGetCharacter(k, 2) >= '0' && StringGetCharacter(k, 2) <= '5')
      {
         int tix = (int)(StringGetCharacter(k, 2) - '0');
         g_theme = tix; CGVSet("theme", tix); SetPanelPalette(); ApplyChart(); Redraw();
      }
      else if(k == "btn_back"){ g_page = 0; ClampPanel(); Redraw(); }
      else if(StringFind(k, "btn_tab") == 0)
      {
         g_tab = (int)MathMax(0, MathMin(4, StringToInteger(StringSubstr(k, 7))));
         Redraw();
      }
      else if(k == "float_toggle")
      {
         if(!s_floatEnabled && s_mfloat <= 0)
            Msg("برای فعال‌سازی، درصد ریسک شناور را در تنظیمات وارد کن");
         else
         {
            s_floatEnabled = !s_floatEnabled;
            SaveSettings();
            Msg(s_floatEnabled ? "هشدار ریسک شناور فعال شد" : "هشدار ریسک شناور غیرفعال شد");
         }
         Redraw();
      }
      else if(k == "btn_reset")
      {
         // Non-blocking two-step in-panel confirmation (replaces modal MessageBox — Q11)
         if(g_confirmResetMs > 0 && GetTickCount64() < g_confirmResetMs)
         {
            g_confirmResetMs = 0;
            ResetChallenge();
            Update(true, true);
            Redraw();
         }
         else
         {
            g_confirmResetMs = GetTickCount64() + 5000;
            Msg("برای شروع چالش جدید، دوباره کلیک کن");
            Redraw();
         }
      }
      else if(k == "btn_def")
      {
         double fixedStartBalance = g_startBalance;
         LoadDefaults();
         s_account = fixedStartBalance;
         SaveSettings();
         g_dayKey = 0;
         g_warnDaily = g_warnTotal = false;
         ApplyChart();
         if(g_pl_on){ PlanCalc(); PlanLayout(); }
         Update(true, true);
         Redraw();
      }
      else if(StringLen(k) == 3 && StringFind(k, "mt") == 0)
      {
         int mi = (int)StringToInteger(StringSubstr(k, 2));
         g_page = (mi == 0) ? 2 : ((mi == 1) ? 0 : 1);
         PW = (g_page == 2) ? PWT : PWM;
         g_sig = -1;
         ClampPanel(); SaveLayout();
         Redraw();
      }
      else if(k == "opt_phase")
      {
         s_phaseMode = (s_phaseMode + 1) % 3;
         SaveSettings();
         Msg("حالت فاز: " + PhaseModeName(s_phaseMode) + " (با شروع چالش جدید اعمال می‌شود)");
         Redraw();
      }
      else if(k == "opt_pnosl")
      {
         s_panelNoSL = (s_panelNoSL == PANEL_SL_REQUIRED) ? PANEL_SL_ALLOW : PANEL_SL_REQUIRED;
         if(s_panelNoSL == PANEL_SL_REQUIRED) g_pl_slOn = true;
         SaveSettings();
         if(g_pl_on){ PlanCalc(); PlanLayout(); }
         Redraw();
      }
      else if(k == "opt_enosl")
      {
         s_extNoSLMode = (s_extNoSLMode + 1) % 3;
         SaveSettings();
         UpdateNoSLTracker();
         Update(false, true);
         Redraw();
      }
      else if(k == "pg_prev"){ if(g_posPage > 0) g_posPage--; Redraw(); }
      else if(k == "pg_next"){ g_posPage++; Redraw(); }
      else if(k == "tr_minus"){ StepValue(-1); Redraw(); }
      else if(k == "tr_plus"){ StepValue(1); Redraw(); }
      else if(k == "tr_mode")
      {
         s_rmode = !s_rmode; SaveSettings();
         ObjectDelete(0, P + "e_tv");
         if(g_pl_on){ PlanCalc(); PlanLayout(); ChartRedraw(); }
         Redraw();
      }
      else if(k == "tr_cl")
      {
         if(s_panelNoSL == PANEL_SL_ALLOW && g_pl_on)
         {
            g_pl_slOn = !g_pl_slOn;
            if(!g_pl_slOn){ s_rmode = false; SaveSettings(); }
            else
            {
               double minD = MinStopDist(_Symbol, false);
               bool validSide = (g_pl_sl > 0) && (g_pl_dir > 0 ? (g_pl_sl <= g_pl_entry - minD) : (g_pl_sl >= g_pl_entry + minD));
               if(!validSide)
               {
                  double dist = MathMax(GetATR() * s_atrm, minD * 2.0);
                  g_pl_sl = RoundToTick(_Symbol, g_pl_dir > 0 ? g_pl_entry - dist : g_pl_entry + dist);
               }
            }
            PlanCalc(); PlanLayout();
         }
         else { CancelPlan(); Msg(""); }
         Redraw();
      }
      else if(k == "tr_cancel"){ CancelPlan(); Msg(""); Redraw(); }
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
      else if(StringLen(k) >= 4 && StringFind(k, "pr_") == 0 && StringGetCharacter(k, 3) >= '0' && StringGetCharacter(k, 3) <= '2')
      {
         int rowIdx = (int)(StringGetCharacter(k, 3) - '0');
         if(g_rowTickets[rowIdx] != 0)
            g_sel = g_rowTickets[rowIdx];
         Redraw();
      }
      else if(StringLen(k) == 4 && StringFind(k, "px_") == 0)
      {
         int rowIdx = (int)StringToInteger(StringSubstr(k, 3, 1));
         if(rowIdx >= 0 && rowIdx < 3 && g_rowTickets[rowIdx] != 0)
            ActClose(g_rowTickets[rowIdx]);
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
               if(key == "auto")
               {
                  s_auto = false;
                  Msg("اطلس فقط هشدار می‌دهد و معامله‌ای نمی‌بندد");
                  Redraw();
                  break;
               }
               BoolSet(i, !BoolGet(i));
               SaveSettings();
               if(key == "higher"){ g_dayKey = 0; g_dayRefEst = false; Update(true, true); }
               if(key == "stop" && !s_stop && g_blocked == 3){ g_blocked = 0; SaveState(); Update(false, false); }
               if(key == "trail"){ Update(false, false); if(g_pl_on){ PlanCalc(); PlanLayout(); } }
               if((key == "rmode" || key == "rbase") && g_pl_on){ PlanCalc(); PlanLayout(); }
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
      if(key == "grace")
      {
         double gv = 0;
         if(ParseStrictDouble(ObjectGetString(0, sp, OBJPROP_TEXT), gv) && gv >= 0 && gv <= 300)
         {
            s_extNoSLGraceSec = (int)MathRound(gv);
            SaveSettings();
            UpdateNoSLTracker();
         }
         else Msg("مهلت SL باید بین 0 تا 300 ثانیه باشد");
         Update(false, true); Redraw();
         return;
      }
      if(key == "account")
      {
         Msg("سرمایه اولیه فقط با شروع چالش جدید تغییر می‌کند");
         Update(); Redraw();
         return;
      }
      if(key == "back")
      {
         double v2 = 0;
         if(ParseStrictDouble(ObjectGetString(0, sp, OBJPROP_TEXT), v2) && v2 >= NMIN[15] && v2 <= NMAX[15])
         {
            long days = (long)MathRound(v2);
            datetime nowT = TimeTradeServer();
            if(nowT <= 0) nowT = TimeCurrent();
            g_start = (nowT > days * 86400) ? (nowT - (datetime)(days * 86400)) : 0;
            g_lastDayStatsTime = 0;
            SaveState();
         }
         else Msg("مقدار نامعتبر برای روز سپری‌شده");
         Update(true, true); Redraw();
         return;
      }
      if(key == "tv")   // کادر مقدار (ریسک % یا لات) در صفحه معامله
      {
         double tv = 0;
         if(ParseStrictDouble(ObjectGetString(0, sp, OBJPROP_TEXT), tv) && tv > 0)
         {
            if(s_rmode) s_riskpct = MathMax(0.01, MathMin(100.0, tv));
            else
            {
               double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
               if(mn <= 0) mn = 0.01;
               if(mx < mn) mx = mn;
               s_lot = MathMax(mn, MathMin(mx, tv));
            }
            SaveSettings();
         }
         else Msg("عدد نامعتبر");
         ObjectDelete(0, sp);
         if(g_pl_on){ PlanCalc(); PlanLayout(); ChartRedraw(); }
         Redraw();
         return;
      }
      for(int i = 0; i < 15; i++)
      {
         if(NKEY[i] != key) continue;
         double v = 0;
         bool ok = ParseStrictDouble(ObjectGetString(0, sp, OBJPROP_TEXT), v) &&
                   v >= NMIN[i] && v <= NMAX[i];
         if(ok)
         {
            if(NINT[i]) v = MathRound(v);
            NumSet(i, v);
            if(key == "mfloat") s_floatEnabled = (v > 0);
            SaveSettings();
            if(key == "reset"){ g_dayKey = 0; g_dayRefEst = false; }
            if(key == "warn"){ g_warnDaily = g_warnTotal = false; }
            if(g_pl_on){ PlanCalc(); PlanLayout(); }
         }
         else Msg("مقدار نامعتبر برای " + NLBL[i]);
         Update(true, true);
         Redraw();
         break;
      }
   }
}
//+------------------------------------------------------------------+
