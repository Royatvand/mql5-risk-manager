//+------------------------------------------------------------------+
//|  PropFirmGuard.mq5  v6.3 -  شبیه ساز قوانین پراپ فرم با پنل فارسی   |
//|  پنل شناور، تم‌های TradingView، مدیریت سرمایه و پلن معامله روی چارت |
//+------------------------------------------------------------------+
#property copyright "PropFirmGuard"
#property version   "6.30"
#property description "شبیه ساز قوانین پراپ: زیان روزانه، افت کل، تارگت، روز معاملاتی، ریسک شناور"

#include <Trade\Trade.mqh>
CTrade trade;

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
input bool   InpAutoClose        = true;    // بستن خودکار پس از نقض قانون
input bool   InpUnblockNextDay   = true;    // رفع مسدودی زیان روزانه در روز بعد
input bool   InpStopOnPass       = true;    // توقف معامله پس از موفقیت
input double InpWarnPct          = 70.0;    // هشدار در این درصد از حد مجاز
input bool   InpAlerts           = true;    // هشدار Alert
input long   InpMagic            = 5150150; // مجیک نامبر معاملات پنل

//--- تنظیمات زنده (قابل ویرایش از پنل)
double s_account, s_daily, s_max, s_target, s_mindays, s_maxdays, s_reset, s_warn, s_mfloat, s_mtrade;
double s_riskpct = 1.0, s_lot = 0.10, s_rr = 2.0, s_atrm = 1.0, s_part = 10;
bool   s_trailing, s_higher, s_auto, s_unblock, s_stop, s_alerts, s_grid, s_tv;
bool   s_rmode = true, s_rbase = false;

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
string BLBL[10] = {"افت کل شناور (Trailing)","مبنای روز: بیشتر از بالانس و اکوییتی","بستن خودکار پس از نقض",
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
bool   SetFillingFor(string sym);

ENUM_CHART_PROPERTY_INTEGER CP[13] = {CHART_COLOR_BACKGROUND, CHART_COLOR_FOREGROUND, CHART_COLOR_GRID,
   CHART_COLOR_CHART_UP, CHART_COLOR_CHART_DOWN, CHART_COLOR_CHART_LINE, CHART_COLOR_CANDLE_BULL,
   CHART_COLOR_CANDLE_BEAR, CHART_COLOR_VOLUME, CHART_COLOR_BID, CHART_COLOR_ASK, CHART_COLOR_LAST,
   CHART_COLOR_STOP_LEVEL};
ENUM_CHART_PROPERTY_INTEGER OP[4] = {CHART_SHOW_GRID, CHART_SHOW_ASK_LINE, CHART_SHOW_PERIOD_SEP, CHART_MODE};

//--- وضعیت چالش
string   P;
double   g_dayRef, g_peak, g_startBalance;
datetime g_start, g_dayKey;
int      g_blocked = 0;   // 0 آزاد، 1 زیان روزانه، 2 افت کل، 3 موفق، 4 اتمام مهلت
int      g_page = 0;      // 0 پنل اصلی، 1 تنظیمات
int      g_tab  = 0;      // تب تنظیمات
bool     g_warnDaily = false, g_warnTotal = false, g_warnRisk = false;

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
double c_bal, c_eq, c_dailyLimit, c_dailyLoss, c_dailyLeft, c_floor, c_ddUsed, c_ddLimit, c_ddRatio;
double c_target, c_profit, c_pRatio, c_totalRisk, c_slPnl, c_maxTradeRisk;
int    c_noSL, c_tdays, c_elapsed;
string c_cur;

const int    PWM    = 380;     // عرض پنل وضعیت و تنظیمات
const int    PWT    = 262;     // عرض پنل معامله (جمع‌وجور)
int          PW     = 380;     // عرض فعلی پنل (قبل از اعمال مقیاس)
int          g_bfs  = 9;       // اندازه فونت دکمه‌ها
const int    HDR_H  = 52;      // ارتفاع هدر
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
double GVGet(string n, double def){ return GlobalVariableCheck(P+n) ? GlobalVariableGet(P+n) : def; }
void   GVSet(string n, double v){ GlobalVariableSet(P+n, v); }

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
   s_unblock=InpUnblockNextDay; s_stop=InpStopOnPass; s_alerts=InpAlerts;
   s_grid=true; s_tv=true;
   s_riskpct=1.0; s_lot=0.10; s_rr=2.0; s_atrm=1.0; s_part=10; s_rmode=true; s_rbase=false;
}
void SaveSettings()
{
   for(int i=0;i<15;i++) GVSet("s_"+NKEY[i], NumGet(i));
   for(int i=0;i<10;i++) GVSet("s_"+BKEY[i], BoolGet(i) ? 1 : 0);
   GVSet("s_inited", 1);
}
void LoadSettings()
{
   LoadDefaults();
   if(!GlobalVariableCheck(P+"s_inited")){ SaveSettings(); return; }
   for(int i=0;i<15;i++) NumSet(i, GVGet("s_"+NKEY[i], NumGet(i)));
   for(int i=0;i<10;i++) BoolSet(i, GVGet("s_"+BKEY[i], BoolGet(i) ? 1 : 0) > 0.5);
}

void SaveState()
{
   GVSet("start", (double)g_start); GVSet("startBalance", g_startBalance);
   GVSet("dayKey", (double)g_dayKey);
   GVSet("dayRef", g_dayRef); GVSet("peak", g_peak); GVSet("blocked", g_blocked);
}
void LoadState()
{
   g_start   = (datetime)GVGet("start", (double)TimeCurrent());
   // سرمایه شروع فقط یک بار ثبت می‌شود و با تغییر بالانس جاری عوض نمی‌شود.
   if(GlobalVariableCheck(P+"startBalance"))
      g_startBalance = GVGet("startBalance", AccountInfoDouble(ACCOUNT_BALANCE));
   else
   {
      g_startBalance = AccountInfoDouble(ACCOUNT_BALANCE); // سازگاری با نسخه‌های قدیمی
      GVSet("startBalance", g_startBalance);
   }
   s_account = g_startBalance;
   g_dayKey  = (datetime)GVGet("dayKey", 0);
   g_dayRef  = GVGet("dayRef", AccountInfoDouble(ACCOUNT_BALANCE));
   g_peak    = GVGet("peak", AccountInfoDouble(ACCOUNT_EQUITY));
   g_blocked = (int)GVGet("blocked", 0);
}
void ResetChallenge()
{
   g_start = TimeCurrent();
   // در شروع/ریست چالش، بالانس واقعی حساب مبنای تمام محاسبات می‌شود.
   g_startBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   s_account = g_startBalance;
   g_dayKey = 0; g_fresh = true;
   g_peak = AccountInfoDouble(ACCOUNT_EQUITY);
   g_blocked = 0;
   g_warnDaily = g_warnTotal = g_warnRisk = false;
   SaveState();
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
bool BalAtDayStart(datetime ds, double &balAtStart)
{
   balAtStart = 0;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   if(!HistorySelect(ds, TimeCurrent())) return false;
   double sum = 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      sum += HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
           + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
   }
   balAtStart = bal - sum;
   return MathIsValidNumber(balAtStart) && balAtStart > 0;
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

void CloseEverything()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t > 0 && PositionSelectByTicket(t))
      {
         string sym = PositionGetString(POSITION_SYMBOL);
         if(!SetFillingFor(sym)) continue;
         bool sent = trade.PositionClose(t);
         uint rc = trade.ResultRetcode();
         if(!sent || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_DONE_PARTIAL))
            Print("PropFirmGuard: failed to close position ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
      }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t > 0)
      {
         bool sent = trade.OrderDelete(t);
         uint rc = trade.ResultRetcode();
         if(!sent || rc != TRADE_RETCODE_DONE)
            Print("PropFirmGuard: failed to delete pending order ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| ریسک شناور: زیان در صورت خوردن حد ضرر (از قیمت ورود تا SL)       |
//+------------------------------------------------------------------+
// پوزیشن باید قبلاً انتخاب شده باشد. خروجی false یعنی ریسک قابل محاسبه/نامشخص است.
bool PosRisk(double &risk, double &pnlAtSL)
{
   risk = 0;
   pnlAtSL = 0;
   double sl = PositionGetDouble(POSITION_SL);
   string sym = PositionGetString(POSITION_SYMBOL);
   double volume = PositionGetDouble(POSITION_VOLUME);
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   if(sl <= 0 || sym == "" || volume <= 0 || openPrice <= 0) return false;

   ENUM_ORDER_TYPE ot = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double p = 0;
   ResetLastError();
   if(!OrderCalcProfit(ot, sym, volume, openPrice, sl, p) || !MathIsValidNumber(p)) return false;

   // OrderCalcProfit excludes carrying costs; include the currently accrued swap.
   pnlAtSL = p + PositionGetDouble(POSITION_SWAP);
   if(!MathIsValidNumber(pnlAtSL)) return false;
   risk = MathMax(0.0, -pnlAtSL);
   return true;
}

bool OrderRisk(double &risk, double &pnlAtSL)
{
   risk = 0;
   pnlAtSL = 0;
   // Caller must select the order with OrderGetTicket(index) before calling this helper.
   ENUM_ORDER_TYPE orderType = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   ENUM_ORDER_TYPE calcType;
   if(orderType == ORDER_TYPE_BUY_LIMIT || orderType == ORDER_TYPE_BUY_STOP || orderType == ORDER_TYPE_BUY_STOP_LIMIT)
      calcType = ORDER_TYPE_BUY;
   else if(orderType == ORDER_TYPE_SELL_LIMIT || orderType == ORDER_TYPE_SELL_STOP || orderType == ORDER_TYPE_SELL_STOP_LIMIT)
      calcType = ORDER_TYPE_SELL;
   else return false;

   string sym = OrderGetString(ORDER_SYMBOL);
   double sl = OrderGetDouble(ORDER_SL);
   double volume = OrderGetDouble(ORDER_VOLUME_CURRENT);
   double entry = OrderGetDouble(ORDER_PRICE_OPEN);
   if(orderType == ORDER_TYPE_BUY_STOP_LIMIT || orderType == ORDER_TYPE_SELL_STOP_LIMIT)
   {
      double stopLimit = OrderGetDouble(ORDER_PRICE_STOPLIMIT);
      if(stopLimit > 0) entry = stopLimit;
   }
   if(sym == "" || sl <= 0 || volume <= 0 || entry <= 0) return false;

   double p = 0;
   ResetLastError();
   if(!OrderCalcProfit(calcType, sym, volume, entry, sl, p) || !MathIsValidNumber(p)) return false;
   pnlAtSL = p;
   risk = MathMax(0.0, -pnlAtSL);
   return true;
}

void CalcRisk()
{
   c_totalRisk = 0; c_slPnl = 0; c_maxTradeRisk = 0; c_noSL = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      double risk = 0, pnlAtSL = 0;
      if(!PosRisk(risk, pnlAtSL))
      {
         // Missing SL and failed risk calculations are both unknown exposure, never zero risk.
         c_noSL++;
         c_slPnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         continue;
      }
      c_totalRisk += risk;
      c_maxTradeRisk = MathMax(c_maxTradeRisk, risk);
      c_slPnl += pnlAtSL;
   }

   // Pending orders are contingent exposure too; include their SL risk before allowing another entry.
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      double risk = 0, pnlAtSL = 0;
      if(!OrderRisk(risk, pnlAtSL))
      {
         c_noSL++;
         continue;
      }
      c_totalRisk += risk;
      c_maxTradeRisk = MathMax(c_maxTradeRisk, risk);
      c_slPnl += pnlAtSL;
   }
}

void EnforceRisk()
{
   // Auto Close controls liquidation only. RuleCheck still blocks unsafe new entries when it is off.
   if(!s_auto) return;

   // Reconcile contingent exposure before checking the configured risk caps.
   CalcRisk();

   // Unprotected/uncalculable positions and pending orders are not safe under active account drawdown limits.
   if(s_daily > 0 || s_max > 0)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t)) continue;
         double risk = 0, pnlAtSL = 0;
         if(!PosRisk(risk, pnlAtSL))
         {
            string sym = PositionGetString(POSITION_SYMBOL);
            if(!SetFillingFor(sym)) continue;
            bool closed = trade.PositionClose(t);
            uint rc = trade.ResultRetcode();
            if(!closed || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_DONE_PARTIAL))
               Print("PropFirmGuard: failed to close position with unknown risk ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
            else if(s_alerts)
               Alert("PropFirmGuard: پوزیشن بدون ریسک قابل محاسبه بسته شد.");
         }
      }

      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong t = OrderGetTicket(i);
         if(t == 0) continue;
         double risk = 0, pnlAtSL = 0;
         if(!OrderRisk(risk, pnlAtSL))
         {
            bool deleted = trade.OrderDelete(t);
            uint rc = trade.ResultRetcode();
            if(!deleted || rc != TRADE_RETCODE_DONE)
               Print("PropFirmGuard: failed to delete pending order without computable risk ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
            else if(s_alerts)
               Alert("PropFirmGuard: سفارش معلق بدون ریسک قابل محاسبه حذف شد.");
         }
      }
      CalcRisk();

      double projectedEquity = c_bal + c_slPnl;
      bool totalProjectedBreach = (s_max > 0 && projectedEquity <= c_floor);
      bool dailyProjectedBreach = (s_daily > 0 && g_dayRef - projectedEquity >= c_dailyLimit);
      if(totalProjectedBreach || dailyProjectedBreach)
      {
         g_blocked = totalProjectedBreach ? 2 : 1;
         SaveState();
         if(s_alerts)
            Alert(totalProjectedBreach
                  ? "PropFirmGuard: ریسک تا حد ضررهای فعلی از حد افت کل عبور می‌کند؛ همه معاملات بسته می‌شوند."
                  : "PropFirmGuard: ریسک تا حد ضررهای فعلی از حد زیان روزانه عبور می‌کند؛ همه معاملات بسته می‌شوند.");
         CloseEverything();
         return;
      }
   }

   //--- حداکثر ریسک هر پوزیشن/سفارش
   if(s_mtrade > 0)
   {
      double lim = s_account * s_mtrade / 100.0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0 || !PositionSelectByTicket(t)) continue;
         double risk = 0, pnlAtSL = 0;
         bool riskKnown = PosRisk(risk, pnlAtSL);
         if(!riskKnown || risk > lim + 0.01)
         {
            string sym = PositionGetString(POSITION_SYMBOL);
            if(!SetFillingFor(sym)) continue;
            bool closed = trade.PositionClose(t);
            uint rc = trade.ResultRetcode();
            if(!closed || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_DONE_PARTIAL))
               Print("PropFirmGuard: failed to close position ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
            else if(s_alerts)
               Alert("PropFirmGuard: پوزیشن با ریسک نامشخص/بیش از حد مجاز بسته شد.");
         }
      }

      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong t = OrderGetTicket(i);
         if(t == 0) continue;
         double risk = 0, pnlAtSL = 0;
         bool riskKnown = OrderRisk(risk, pnlAtSL);
         if(!riskKnown || risk > lim + 0.01)
         {
            bool deleted = trade.OrderDelete(t);
            uint rc = trade.ResultRetcode();
            if(!deleted || rc != TRADE_RETCODE_DONE)
               Print("PropFirmGuard: failed to delete pending order ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
            else if(s_alerts)
               Alert("PropFirmGuard: سفارش معلق با ریسک نامشخص/بیش از حد مجاز حذف شد.");
         }
      }
   }

   //--- حداکثر ریسک کل پوزیشن‌ها و سفارش‌های معلق؛ جدیدترین تعهد ابتدا حذف/بسته می‌شود.
   if(s_mfloat > 0)
   {
      CalcRisk();
      double lim = s_account * s_mfloat / 100.0;
      int guard = 0;
      while((c_totalRisk > lim + 0.01 || c_noSL > 0) && guard++ < 100)
      {
         ulong bestPos = 0, bestOrder = 0;
         datetime newest = 0;
         for(int i = 0; i < PositionsTotal(); i++)
         {
            ulong t = PositionGetTicket(i);
            if(t == 0 || !PositionSelectByTicket(t)) continue;
            double risk = 0, pnlAtSL = 0;
            bool known = PosRisk(risk, pnlAtSL);
            datetime tm = (datetime)PositionGetInteger(POSITION_TIME);
            if((!known || risk > 0) && tm >= newest){ bestPos = t; bestOrder = 0; newest = tm; }
         }
         for(int i = 0; i < OrdersTotal(); i++)
         {
            ulong t = OrderGetTicket(i);
            if(t == 0) continue;
            double risk = 0, pnlAtSL = 0;
            bool known = OrderRisk(risk, pnlAtSL);
            datetime tm = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
            if((!known || risk > 0) && tm >= newest){ bestOrder = t; bestPos = 0; newest = tm; }
         }

         bool actionOk = false;
         if(bestPos > 0 && PositionSelectByTicket(bestPos))
         {
            string sym = PositionGetString(POSITION_SYMBOL);
            if(!SetFillingFor(sym)) break;
            bool sent = trade.PositionClose(bestPos);
            uint rc = trade.ResultRetcode();
            actionOk = sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL);
            if(!actionOk) Print("PropFirmGuard: failed to close risk position ", bestPos, " (", rc, "): ", trade.ResultRetcodeDescription());
         }
         else if(bestOrder > 0)
         {
            bool sent = trade.OrderDelete(bestOrder);
            uint rc = trade.ResultRetcode();
            actionOk = sent && rc == TRADE_RETCODE_DONE;
            if(!actionOk) Print("PropFirmGuard: failed to delete risk order ", bestOrder, " (", rc, "): ", trade.ResultRetcodeDescription());
         }
         else break;

         if(!actionOk) break; // Avoid hammering the trade server when the broker rejects the request.
         CalcRisk();
      }
   }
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
   Rect(id + "c", 12, ry, PW - 24, 54, COL_CARD, COL_CBORD);
   Rect(id + "s", PW - 16, ry + 1, 4, 52, cc, cc);
   Lbl(id + "l", label, PW - 26, ry + 7, COL_MUTED, 9, ANCHOR_RIGHT_UPPER);
   Lbl(id + "v", value, PW - 26, ry + 22, COL_TXT, 10, ANCHOR_RIGHT_UPPER, true);
   Lbl(id + "p", pct, 24, ry + 7, cc, 12, ANCHOR_LEFT_UPPER, true);
   double r = off ? 0 : ratio;
   if(r < 0) r = 0;
   if(r > 1) r = 1;
   int bw = PW - 24 - 12 - 12 - 6;   // عرض ثابت نوار
   Rect(id + "bb", 24, ry + 42, bw, 6, COL_TRACK, COL_TRACK);
   Rect(id + "bf", 24, ry + 42, (int)MathMax(1, bw * r), 6, cc, cc);
   if(tick && !off)
      Rect(id + "tk", 24 + (int)(bw * s_warn / 100.0), ry + 39, 2, 12, COL_TICK, COL_TICK);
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
      case 1:  st = "نقض زیان روزانه - معامله مسدود"; sh = "نقض روزانه";    sc = cDown; return;
      case 2:  st = "نقض افت کل - چالش شکست خورد";    sh = "شکست";         sc = cDown; return;
      case 3:  st = "تبریک! چالش موفق شد";            sh = "موفق";         sc = cInfo; return;
      case 4:  st = "مهلت چالش تمام شد";              sh = "پایان مهلت";   sc = cDown; return;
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
   Rect("hd", 1, 1, PW - 2, HDR_H - 4, COL_HDR, COL_HDR);
   Rect("acc", 1, HDR_H - 3, PW - 2, 2, sc, sc);
   Lbl("title", title, PW - 14, 9, COL_TXT, 11, ANCHOR_RIGHT_UPPER, true);
   Lbl("sub", (PW < 300 ? "" : "بالانس " + Money(c_bal, 2) + "   ") + "اکوییتی " + Money(c_eq, 2), PW - 14, 29, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   Btn("btn_min",   g_min ? "+" : "-", 10, 13, 26, 24, COL_BTN2, g_min ? "بازکردن پنل" : "مینیمایز", COL_TXT);
   Btn("btn_scale", "Aa", 40, 13, 32, 24, COL_BTN2, "تغییر اندازه پنل", COL_TXT);
   Lbl("shs", sh, 82, 18, sc, 9, ANCHOR_LEFT_UPPER, true);
}

//+------------------------------------------------------------------+
//| صفحه تنظیمات (سه تب)                                              |
//+------------------------------------------------------------------+
//--- تب‌های اصلی: معامله / وضعیت پراپ / تنظیمات
void MainTabs()
{
   int tw = (PW - 24 - 8) / 3;
   string lb[3];
   lb[0] = "معامله"; lb[1] = (PW < 300) ? "پراپ" : "وضعیت پراپ"; lb[2] = "تنظیمات";
   int pg[3]    = {2, 0, 1};
   for(int t = 0; t < 3; t++)
   {
      int rx = 12 + (2 - t) * (tw + 4);
      bool on = (g_page == pg[t]);
      if(g_light)
         Btn("mt" + IntegerToString(t), lb[t], rx, HDR_H + 4, tw, 24, on ? COL_BTN : COL_BTN2, "", on ? clrWhite : COL_TXT);
      else
      {
         Btn("mt" + IntegerToString(t), lb[t], rx, HDR_H + 4, tw, 24, COL_CARD, "", on ? clrWhite : COL_MUTED);
         if(on) Rect("ul" + IntegerToString(t), rx + 8, HDR_H + 4 + 21, tw - 16, 2, clrWhite, clrWhite);
      }
   }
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
   if(g_tab == 1)
   {
      Lbl("n1", "ریسک هر معامله = زیان تا حد ضرر، از قیمت ورود", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "ریسک شناور = جمع ریسک همه معاملات باز دارای SL", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n3", "مقدار 0 یعنی آن قانون خاموش است", PW - 22, y + 42, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   }
   if(g_tab == 2)
      Lbl("n1", "بستن خودکار: پس از نقض هر قانون، معاملات بسته می‌شوند", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   if(g_tab == 3)
      Lbl("n1", "تم روی خود چارت اعمال می‌شود. پیش‌فرض متاتریدر رنگ‌های اولیه را برمی‌گرداند.", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   if(g_tab == 4)
   {
      Lbl("n1", "حجم از روی فاصله ورود تا SL و ارزش واقعی پوینت محاسبه می‌شود", PW - 22, y + 6, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
      Lbl("n2", "SL پیش‌فرض = ATR × ضریب، و TP = R/R × فاصله SL (روی چارت قابل کشیدن)", PW - 22, y + 24, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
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
void DrawStatus()
{
   PW = PWM; g_bfs = 9;
   bool dEn = s_daily > 0, tEn = s_max > 0;
   double riskLimit = s_mfloat > 0 ? s_account * s_mfloat / 100.0 : 0;

   int H = g_min ? HDR_H : 528 + MT;
   DrawFrame(H, "شبیه‌ساز قوانین پراپ فرم");
   if(g_min){ ChartRedraw(); return; }
   MainTabs();
   g_yoff = MT;

   string st, sh; color sc;
   GetStatus(st, sc, sh);

   //--- کارت اصلی: وضعیت و سود/زیان چالش
   double pl = c_eq - s_account;
   double plPct = s_account > 0 ? pl / s_account * 100.0 : 0;
   color plc = pl >= 0 ? cUp : cDown;
   Rect("hero", 12, 60, PW - 24, 64, Tint(sc), sc);
   Rect("heros", PW - 16, 61, 4, 62, sc, sc);
   Lbl("h_l1", "وضعیت چالش", PW - 26, 68, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);
   Lbl("h_v1", st, PW - 26, 86, sc, 10, ANCHOR_RIGHT_UPPER, true);
   Lbl("h_l2", "سود و زیان چالش", 24, 68, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
   Lbl("h_v2", (pl >= 0 ? "+" : "") + Money(pl, 2), 24, 82, plc, 15, ANCHOR_LEFT_UPPER, true);
   Lbl("h_p2", (pl >= 0 ? "+" : "") + DoubleToString(plPct, 2) + "%   " + c_cur, 24, 106, COL_MUTED, 8, ANCHOR_LEFT_UPPER);

   //--- کارت‌های قوانین
   double dRatio = dEn ? c_dailyLoss / c_dailyLimit : -1;
   Card("cd", 132, "زیان روزانه",
        dEn ? Money(c_dailyLoss, 2) + " / " + Money(c_dailyLimit, 2) : "خاموش",
        dEn ? DoubleToString(dRatio * 100, 0) + "%" : "-", dRatio, dEn ? RatioColor(dRatio) : COL_MUTED, true);

   double tRatio = tEn ? c_ddRatio : -1;
   Card("ct", 192, "افت کل" + string(s_trailing ? " (شناور)" : " (ثابت)"),
        tEn ? Money(c_ddUsed, 2) + " / " + Money(c_ddLimit, 2) : "خاموش",
        tEn ? DoubleToString(c_ddRatio * 100, 0) + "%" : "-", tRatio, tEn ? RatioColor(c_ddRatio) : COL_MUTED, true);

   double pr = c_target > 0 ? MathMax(0.0, c_pRatio) : -1;
   Card("cp", 252, "پیشرفت تارگت",
        c_target > 0 ? Money(c_profit, 2) + " / " + Money(c_target, 2) : Money(c_profit, 2),
        c_target > 0 ? DoubleToString(MathMax(0.0, c_pRatio) * 100, 0) + "%" : "-", pr,
        (c_target > 0 && c_profit >= c_target) ? cInfo : cTgt, false);

   double rRatio = 0; bool rOn = true;
   if(riskLimit > 0) rRatio = c_totalRisk / riskLimit;
   else if(dEn && c_dailyLeft > 0) rRatio = c_totalRisk / c_dailyLeft;
   else if(dEn) rRatio = 1;
   else rOn = false;
   string rtxt = Money(c_totalRisk, 2) + (riskLimit > 0 ? " / " + Money(riskLimit, 2) : " (" + DoubleToString(c_totalRisk / s_account * 100.0, 2) + "%)");
   if(c_noSL > 0) rtxt += "   بدون SL/ریسک نامشخص: " + IntegerToString(c_noSL);
   Card("cr", 312, "ریسک باز (پوزیشن + سفارش)", rtxt,
        (PositionsTotal() > 0 || OrdersTotal() > 0) ? DoubleToString(rRatio * 100, 0) + "%" : "-",
        rOn ? rRatio : -1, c_noSL > 0 ? cWarn : RatioColor(rRatio), riskLimit > 0);

   //--- کاشی‌های زمان
   int t3 = (PW - 24 - 16) / 3;
   Tile("d1", 12 + 2 * (t3 + 8), 374, t3, 44, "روز معاملاتی", IntegerToString(c_tdays) + " / " + IntegerToString((int)s_mindays),
        c_tdays >= (int)s_mindays ? cUp : COL_TXT);
   Tile("d2", 12 + (t3 + 8),     374, t3, 44, "روزهای سپری‌شده", IntegerToString(c_elapsed) + (s_maxdays > 0 ? " / " + IntegerToString((int)s_maxdays) : ""),
        (s_maxdays > 0 && c_elapsed >= (int)s_maxdays - 3) ? cWarn : COL_TXT);
   Tile("d3", 12,                374, t3, 44, "ریست روز بعد", HMS((long)(g_dayKey + 86400 - TimeCurrent())), COL_MUTED);

   //--- کاشی‌های حد: باقی‌مانده امروز، حداقل اکوییتی، بدترین حالت
   string wtxt = "-"; color wc = COL_MUTED;
   if(PositionsTotal() > 0 || OrdersTotal() > 0)
   {
      if(c_noSL > 0){ wtxt = "نامشخص"; wc = cWarn; }
      else
      {
         double worstEq = c_bal + c_slPnl;
         double worstLoss = MathMax(0.0, g_dayRef - worstEq);
         wtxt = Money(worstLoss, 2);
         wc = (dEn && worstLoss >= c_dailyLimit) ? cDown : ((dEn && worstLoss / c_dailyLimit >= s_warn / 100.0) ? cWarn : cUp);
      }
   }
   Tile("e1", 12 + 2 * (t3 + 8), 426, t3, 44, "باقی‌مانده امروز", dEn ? Money(MathMax(0.0, c_dailyLeft), 2) : "-",
        (dEn && c_dailyLeft <= 0) ? cDown : COL_TXT);
   Tile("e2", 12 + (t3 + 8),     426, t3, 44, "حداقل اکوییتی", tEn ? Money(c_floor, 2) : "-", COL_TXT);
   Tile("e3", 12,                426, t3, 44, "بدترین حالت SL", wtxt, wc);

   //--- دکمه‌ها
   Btn("btn_reset", "شروع چالش جدید", 12, 482, PW - 24, 34, COL_BTN2, "", COL_TXT);
   g_yoff = 0;
   ChartRedraw();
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
   if(value <= 0 || !MathIsValidNumber(value))
   {
      double point = SymbolInfoDouble(sym, SYMBOL_POINT);
      double price = SymbolInfoDouble(sym, SYMBOL_BID);
      // A points-based fallback avoids an excessively wide 0.3%-of-price trail on CFDs/crypto.
      if(point > 0) value = point * 100.0;
      else if(price > 0) value = price * 0.0005;
   }
   return value;
}
double GetATR(){ return GetATRForSymbol(_Symbol); }

double MinStopDist(string sym)
{
   double pt = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(pt <= 0) return 0;
   double stops = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   double freeze = (double)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
   return (MathMax(MathMax(stops, freeze), 2.0) + 1.0) * pt;
}

bool SetFillingFor(string sym)
{
   if(sym == "" || !SymbolSelect(sym, true))
   {
      Print("PropFirmGuard: cannot select symbol for trade management: ", sym);
      return false;
   }
   // Let the standard library choose a mode supported by this symbol/execution type.
   if(!trade.SetTypeFillingBySymbol(sym))
   {
      Print("PropFirmGuard: cannot determine a supported filling mode for ", sym);
      return false;
   }
   return true;
}

//--- بررسی قوانین پراپ برای یک ریسک جدید (رشته خالی = مشکلی نیست)
string RuleCheck(double risk)
{
   if(g_blocked != 0 && !(g_blocked == 3 && !s_stop)) return "معامله مسدود است";
   if(s_mtrade > 0)
   {
      double tradeLimit = s_account * s_mtrade / 100.0;
      if(risk > tradeLimit + 0.01 || c_maxTradeRisk > tradeLimit + 0.01)
         return "ریسک یکی از معاملات یا سفارش‌های موجود از حد هر معامله بیشتر است";
   }
   if((s_mfloat > 0 || s_mtrade > 0 || s_daily > 0 || s_max > 0) && c_noSL > 0)
      return "ریسک حداقل یک معامله نامشخص است؛ SL را بررسی کن یا معامله را ببند";
   if(s_mfloat > 0 && c_totalRisk + risk > s_account * s_mfloat / 100.0 + 0.01) return "ریسک شناور از حد مجاز می‌گذرد";
   if(s_daily > 0)
   {
      double worst = g_dayRef - (c_bal + c_slPnl - risk);
      if(worst >= c_dailyLimit) return "با خوردن SL حد روزانه نقض می‌شود";
   }
   if(s_max > 0)
   {
      double worstEq = c_bal + c_slPnl - risk;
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
   bool ok1 = OrderCalcProfit(ot, _Symbol, 1.0, g_pl_entry, g_pl_sl, p1) && MathIsValidNumber(p1);
   bool ok2 = OrderCalcProfit(ot, _Symbol, 1.0, g_pl_entry, g_pl_tp, p2) && MathIsValidNumber(p2);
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

   //--- سطوح TP1 و TP2 (۱R و ۲R)
   double dist = MathAbs(g_pl_entry - g_pl_sl);
   for(int k = 1; k <= 2; k++)
   {
      string lid = PL + "l" + IntegerToString(k), xid = PL + "x" + IntegerToString(k);
      if(g_pl_rr > k + 0.05 && dist > 0 && g_pl_lots > 0)
      {
         double pr = NormalizeDouble(g_pl_dir > 0 ? g_pl_entry + k * dist : g_pl_entry - k * dist, _Digits);
         if(ObjectFind(0, lid) < 0)
         {
            ObjectCreate(0, lid, OBJ_TREND, 0, g_pl_t1, pr, g_pl_t2, pr);
            PObjBase(lid);
            ObjectSetInteger(0, lid, OBJPROP_RAY_RIGHT, false);
            ObjectSetInteger(0, lid, OBJPROP_STYLE, STYLE_DASH);
            ObjectSetInteger(0, lid, OBJPROP_WIDTH, 1);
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
         ObjectSetString(0, xid, OBJPROP_TEXT, StringFormat("TP%d  %dR  +%.2f $", k, k, g_pl_risk * k));
      }
      else { ObjectDelete(0, lid); ObjectDelete(0, xid); }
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
   string tTP = StringFormat("TP %s | +%.2f $ | +%.2f %% | %.0f pts | %.2fR",
                             DoubleToString(g_pl_tp, _Digits), g_pl_profit, g_pl_profit / bse * 100.0, g_pl_ptsTP, g_pl_rr);
   string tSL = StringFormat("SL %s | -%.2f $ | -%.2f %% | %.0f pts | -1R",
                             DoubleToString(g_pl_sl, _Digits), g_pl_risk, g_pl_risk / bse * 100.0, g_pl_ptsSL);
   string tEN = StringFormat("%s %s | Risk %.2f $ (%.2f %%)", side, DoubleToString(g_pl_lots, LotDigits()), g_pl_risk, g_pl_risk / bse * 100.0);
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
   int vx = MathMax(xl - 5, 0);
   int hT = MathMax(2, MathAbs(yT - yE)), hS = MathMax(2, MathAbs(yS - yE));
   PxRect("vt", vx, MathMin(yT, yE), 4, hT);
   PxRect("vs", vx, MathMin(yS, yE), 4, hS);
   ObjectSetInteger(0, PL + "vt", OBJPROP_BGCOLOR, up);
   ObjectSetInteger(0, PL + "vt", OBJPROP_COLOR, up);
   ObjectSetInteger(0, PL + "vs", OBJPROP_BGCOLOR, dn);
   ObjectSetInteger(0, PL + "vs", OBJPROP_COLOR, dn);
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
   CalcRisk();
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol, tick) || tick.ask <= 0 || tick.bid <= 0)
   { Msg("قیمت لحظه‌ای نماد در دسترس نیست"); return; }
   double ask = tick.ask, bid = tick.bid;
   if(!g_pl_pend)
   {
      double liveEntry = g_pl_dir > 0 ? ask : bid;
      if(liveEntry <= 0){ Msg("قیمت لحظه‌ای نماد در دسترس نیست"); return; }
      g_pl_entry = NormalizeDouble(liveEntry, _Digits);
   }
   PlanCalc();
   if(g_pl_bad != ""){ Msg(g_pl_bad); return; }
   if(g_pl_rule != ""){ Msg("رد شد: " + g_pl_rule); return; }
   if(!SetFillingFor(_Symbol)){ Msg("نوع اجرای سفارش برای این نماد قابل تشخیص نیست"); return; }
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(30);
   double sl = g_pl_sl, tp = g_pl_tp, lots = g_pl_lots, e = g_pl_entry;
   bool ok = false;
   double minD = MinStopDist(_Symbol);
   if(minD <= 0 || bid <= 0 || ask <= 0){ Msg("اطلاعات قیمت/محدودیت نماد در دسترس نیست"); return; }
   sl = NormalizeDouble(sl, _Digits);
   tp = NormalizeDouble(tp, _Digits);
   e  = NormalizeDouble(e, _Digits);
   if(!g_pl_pend)
   {
      // Re-check stop distances against the live quote, not the quote used when the plan was drawn.
      if(g_pl_dir > 0)
      {
         if(sl >= bid || bid - sl < minD){ Msg("حد ضرر Buy با فاصله مجاز بروکر هماهنگ نیست"); return; }
         if(tp <= bid || tp - bid < minD){ Msg("حد سود Buy با فاصله مجاز بروکر هماهنگ نیست"); return; }
         ok = trade.Buy(lots, _Symbol, 0, sl, tp, "PFG");
      }
      else
      {
         if(sl <= ask || sl - ask < minD){ Msg("حد ضرر Sell با فاصله مجاز بروکر هماهنگ نیست"); return; }
         if(tp >= ask || ask - tp < minD){ Msg("حد سود Sell با فاصله مجاز بروکر هماهنگ نیست"); return; }
         ok = trade.Sell(lots, _Symbol, 0, sl, tp, "PFG");
      }
   }
   else
   {
      if(g_pl_dir > 0)
      {
         if(MathAbs(e - ask) < minD){ Msg("قیمت ورود خیلی نزدیک قیمت بازار است"); return; }
         if(sl >= e || e - sl < minD || tp <= e || tp - e < minD){ Msg("فاصله SL/TP سفارش Buy معتبر نیست"); return; }
         ok = (e < ask) ? trade.BuyLimit(lots, e, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "PFG")
                        : trade.BuyStop(lots, e, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "PFG");
      }
      else
      {
         if(MathAbs(e - bid) < minD){ Msg("قیمت ورود خیلی نزدیک قیمت بازار است"); return; }
         if(sl <= e || sl - e < minD || tp >= e || e - tp < minD){ Msg("فاصله SL/TP سفارش Sell معتبر نیست"); return; }
         ok = (e > bid) ? trade.SellLimit(lots, e, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "PFG")
                        : trade.SellStop(lots, e, _Symbol, sl, tp, ORDER_TIME_GTC, 0, "PFG");
      }
   }
   uint rc = trade.ResultRetcode();
   if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL))
   {
      Msg(g_pl_pend ? "سفارش پندینگ ثبت شد" : "معامله باز شد");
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
string TrKey(ulong t){ return "tr_" + IntegerToString((long)t); }
bool TrOn(ulong t){ return GlobalVariableCheck(P + TrKey(t)); }

bool ClosePct(ulong ticket, double pct)
{
   if(!PositionSelectByTicket(ticket)) return false;
   pct = MathMax(0.0, MathMin(100.0, pct));
   if(pct <= 0) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   double vol = PositionGetDouble(POSITION_VOLUME);
   if(pct >= 100.0 - 1e-8)
   {
      if(!SetFillingFor(sym)) return false;
      bool sentFull = trade.PositionClose(ticket);
      uint fullCode = trade.ResultRetcode();
      if(sentFull && (fullCode == TRADE_RETCODE_DONE || fullCode == TRADE_RETCODE_DONE_PARTIAL)) return true;
      Msg("خطا: " + trade.ResultRetcodeDescription());
      return false;
   }
   double st = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP), mn = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   if(st <= 0) st = 0.01;
   if(mn <= 0) mn = st;
   int digits = 0;
   for(; digits <= 8; digits++) if(MathAbs(st - NormalizeDouble(st, digits)) <= 1e-10) break;
   double cv = NormalizeDouble(MathFloor(vol * pct / 100.0 / st + 1e-9) * st, MathMin(digits, 8));
   if(cv < mn - 1e-12 || vol - cv < mn - 1e-12){ Msg("حجم برای بستن بخشی کافی نیست"); return false; }
   if(!SetFillingFor(sym)) return false;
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
   if(!PositionSelectByTicket(ticket)) return false;
   string sym = PositionGetString(POSITION_SYMBOL);
   bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
   double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   int dg = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double minD = MinStopDist(sym);
   if(bid <= 0 || ask <= 0 || minD <= 0)
   {
      Msg("قیمت یا محدودیت معاملاتی نماد در دسترس نیست");
      return false;
   }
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

void ActPartial(){ if(!SelPos()) return; if(ClosePct(g_sel, s_part)) Msg("حجم انتخابی از معامله بسته شد"); }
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
   if(TrOn(g_sel)){ GlobalVariableDel(P + TrKey(g_sel)); Msg("تریلینگ خاموش شد"); return; }
   double open = PositionGetDouble(POSITION_PRICE_OPEN), sl = PositionGetDouble(POSITION_SL);
   double d = sl > 0 ? MathAbs(open - sl) : GetATRForSymbol(PositionGetString(POSITION_SYMBOL));
   if(d <= 0 || !MathIsValidNumber(d))
   {
      Msg("ATR برای این نماد آماده نیست؛ چند لحظه بعد دوباره تلاش کن");
      return;
   }
   double minTrail = MinStopDist(PositionGetString(POSITION_SYMBOL));
   if(minTrail > 0) d = MathMax(d, minTrail * 1.5);
   GVSet(TrKey(g_sel), d);
   Msg("تریلینگ روشن شد");
}
void ActClose(ulong t)
{
   if(!PositionSelectByTicket(t)) return;
   if(!SetFillingFor(PositionGetString(POSITION_SYMBOL))){ Msg("نوع اجرای سفارش برای این نماد قابل تشخیص نیست"); return; }
   bool sent = trade.PositionClose(t);
   uint rc = trade.ResultRetcode();
   if(sent && rc == TRADE_RETCODE_DONE) Msg("معامله بسته شد");
   else if(sent && rc == TRADE_RETCODE_DONE_PARTIAL) Msg("بخشی از معامله بسته شد؛ وضعیت پوزیشن را بررسی کن");
   else Msg("خطا: " + trade.ResultRetcodeDescription());
}

//--- تریلینگ: فاصله ثابت از قیمت، فقط در جهت سود
void TrailTick()
{
   static datetime lastErrorLog = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !TrOn(t) || !PositionSelectByTicket(t)) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double d = GVGet(TrKey(t), 0);
      if(d <= 0 || !MathIsValidNumber(d)) continue;
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double bid = SymbolInfoDouble(sym, SYMBOL_BID), ask = SymbolInfoDouble(sym, SYMBOL_ASK);
      if(bid <= 0 || ask <= 0) continue;
      int dg = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
      double minD = MinStopDist(sym), step = d * 0.1;
      if(minD <= 0) continue;
      double nextSL = 0;
      bool shouldModify = false;
      if(buy)
      {
         nextSL = NormalizeDouble(bid - d, dg);
         shouldModify = (nextSL > sl + step && bid - nextSL >= minD);
      }
      else
      {
         nextSL = NormalizeDouble(ask + d, dg);
         shouldModify = ((sl <= 0 || nextSL < sl - step) && nextSL - ask >= minD);
      }
      if(!shouldModify) continue;

      bool sent = trade.PositionModify(t, nextSL, tp);
      uint rc = trade.ResultRetcode();
      if(!sent || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_NO_CHANGES))
      {
         datetime now = TimeCurrent();
         if(now - lastErrorLog >= 60)
         {
            Print("PropFirmGuard: trailing modify failed for position ", t, " (", rc, "): ", trade.ResultRetcodeDescription());
            lastErrorLog = now;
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
   int H = HDR_H + MT + 6 + 34 + 32 + 34 + 30 + 26 + rows * 28 + (total > rows ? 14 : 0)
           + (total > 0 ? 30 : 0) + 34 + (g_msg != "" ? 16 : 0) + 8;
   if(g_min) H = HDR_H;
   DrawFrame(H, "معامله و ریسک");
   if(g_min){ ChartRedraw(); return; }
   MainTabs();
   g_yoff = MT;
   g_bfs = 8;
   int W = PW;
   int y = HDR_H + 6;
   Rect("sec1", 4, y - 3, W - 8, 100, COL_CARD, COL_CARD);

   //--- ردیف مقدار: - مقدار + حالت CL
   Btn("tr_minus", "-", 8, y, 26, 28, COL_BTN2, "", COL_TXT);
   EditKeep("e_tv", s_rmode ? Fmt(s_riskpct) : DoubleToString(s_lot, LotDigits()), 38, y, 78, 28);
   Btn("tr_plus", "+", 120, y, 26, 28, COL_BTN2, "", COL_TXT);
   Btn("tr_mode", s_rmode ? "%" : "Lot", 150, y, 44, 28, COL_BTN2, s_rmode ? "حالت ریسک درصدی" : "حالت لات ثابت", COL_TXT);
   Btn("tr_cl", "CL", 198, y, W - 8 - 198, 28, COL_BTN2, "پاک کردن پلن از چارت", COL_TXT);

   //--- Buy / Sell / Set
   y += 34;
   color bBuy  = g_light ? Mix(COL_CARD, cUp, 0.40)   : C'30,54,60';
   color bSell = g_light ? Mix(COL_CARD, cDown, 0.40) : C'80,37,58';
   color tcB = g_light ? COL_TXT : C'176,205,200', tcS = g_light ? COL_TXT : C'214,178,194';
   Btn("tr_buy",  "Buy",  8, y, 60, 28, bBuy, "", tcB);
   Btn("tr_sell", "Sell", 72, y, 60, 28, bSell, "", tcS);
   Rect("trsep", 137, y, 1, 60, COL_CBORD, COL_CBORD);
   Btn("tr_set", "Set >", 143, y, W - 8 - 143, 28, g_pl_on ? clrWhite : COL_BTN2, "", g_pl_on ? clrBlack : COL_TXT);
   y += 32;
   Btn("tr_pbuy",  "Pend. Buy",  8, y, 60, 28, bBuy, "", tcB);
   Btn("tr_psell", "Pend. Sell", 72, y, 60, 28, bSell, "", tcS);
   Btn("tr_cancel", "Cancel", 143, y, W - 8 - 143, 28, COL_BTN2, "", COL_TXT);

   //--- خلاصه پلن
   y += 34;
   if(g_pl_on)
   {
      double b = g_pl_base > 0 ? g_pl_base : 1.0;
      string vio = g_pl_bad != "" ? g_pl_bad : g_pl_rule;
      Lbl("trsum", StringFormat("Lot %s  |  Risk %.2f $ (%.2f%%)", DoubleToString(g_pl_lots, LotDigits()), g_pl_risk, g_pl_risk / b * 100.0),
          10, y, COL_TXT, 8, ANCHOR_LEFT_UPPER);
      if(vio != "") Lbl("trvio", vio, 10, y + 14, cDown, 8, ANCHOR_LEFT_UPPER, true);
      else Lbl("trvio", StringFormat("R/R 1:%.2f  |  Spread %d", g_pl_rr, (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)),
               10, y + 14, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
   }
   else Lbl("trsum", "Buy یا Sell را بزن تا پلن روی چارت بیاید", W - 10, y + 4, COL_MUTED, 8, ANCHOR_RIGHT_UPPER);

   //--- پوزیشن‌های باز
   y += 30;
   int secH = 26 + rows * 28 + (total > rows ? 14 : 0) + (total > 0 ? 30 : 0) + 28 + 6;
   Rect("sec2", 4, y - 3, W - 8, secH, COL_CARD, COL_CARD);
   Rect("tph", 8, y, W - 16, 22, COL_CARD, COL_CARD);
   Lbl("tph_l", "Open Positions", 16, y + 5, COL_MUTED, 9, ANCHOR_LEFT_UPPER, true);
   Lbl("tph_n", IntegerToString(total), 112, y + 5, COL_TXT, 9, ANCHOR_LEFT_UPPER, true);
   y += 26;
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
      Btn("pr_" + rid, "", 8, y, W - 16, 26, sel ? Mix(COL_CARD2, COL_BTN, 0.35) : COL_CARD2);
      Lbl("pr_" + rid + "_a", PositionGetString(POSITION_SYMBOL), 14, y + 6, COL_TXT, 9, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_b", buy ? "B" : "S", 72, y + 6, buy ? cUp : cDown, 9, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_c", DoubleToString(PositionGetDouble(POSITION_VOLUME), LotDigits()), 86, y + 7, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
      Lbl("pr_" + rid + "_d", (pr >= 0 ? "+" : "") + DoubleToString(pr, 2), 122, y + 6, pr >= 0 ? cUp : cDown, 9, ANCHOR_LEFT_UPPER, true);
      Lbl("pr_" + rid + "_e", StringFormat("%s%.2f%%", pr >= 0 ? "+" : "", pr / bal * 100.0), 172, y + 7, COL_MUTED, 8, ANCHOR_LEFT_UPPER);
      if(TrOn(t)) Lbl("pr_" + rid + "_f", "TR", 212, y + 7, cInfo, 8, ANCHOR_LEFT_UPPER, true);
      Btn("px_" + rid, "x", W - 8 - 24, y + 2, 22, 22, COL_BTN2, "بستن معامله", COL_TXT);
      y += 28;
   }
   if(total > rows){ Lbl("pmore", "+" + IntegerToString(total - rows) + " معامله دیگر", W - 12, y, COL_MUTED, 8, ANCHOR_RIGHT_UPPER); y += 14; }

   //--- دکمه‌های عملیات روی پوزیشن انتخابی
   if(total > 0)
   {
      bool tron = (g_sel != 0 && TrOn(g_sel));
      int bw = (W - 16 - 12) / 4;
      Btn("ac_part", DoubleToString(s_part, 0) + "%", 8, y, bw, 24, g_light ? Mix(COL_CARD, COL_BTN, 0.45) : C'31,52,88', "بستن بخشی از حجم", COL_TXT);
      Btn("ac_tr", tron ? "TR ✓" : "TR", 8 + bw + 4, y, bw, 24, COL_BTN2, "تریلینگ استاپ", tron ? cUp : COL_TXT);
      Btn("ac_be", "BE", 8 + 2 * (bw + 4), y, bw, 24, COL_BTN2, "SL روی نقطه ورود", COL_TXT);
      Btn("ac_rf", "RF", 8 + 3 * (bw + 4), y, bw, 24, COL_BTN2, "ریسک‌فری: نیمی از حجم بسته و SL روی ورود", COL_TXT);
      y += 30;
   }

   //--- Total Profit
   color pc = sumP >= 0 ? cUp : cDown;
   Rect("tpr", 8, y, W - 16, 28, COL_CARD, COL_CARD);
   Lbl("tpr_l", "Total Profit", 16, y + 8, COL_TXT, 9, ANCHOR_LEFT_UPPER, true);
   Rect("tpr_b", 100, y + 3, W - 112, 22, g_light ? Tint(pc) : C'19,26,40', g_light ? pc : C'30,40,53');
   Lbl("tpr_v", StringFormat("%s%.2f $  (%s%.2f %%)", sumP >= 0 ? "+" : "", sumP, sumP >= 0 ? "+" : "", sumP / bal * 100.0),
       100 + (W - 112) / 2, y + 14, pc, 9, ANCHOR_CENTER, true);
   y += 34;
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

void Update()
{
   datetime now = TimeCurrent();
   c_bal = AccountInfoDouble(ACCOUNT_BALANCE);
   c_eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   c_cur = AccountInfoString(ACCOUNT_CURRENCY);

   //--- ریست روزانه
   datetime ds = DayStart(now);
   bool baselineFailed = false;
   if(ds != g_dayKey)
   {
      bool running = (g_dayKey != 0 && ds > g_dayKey);
      double base;
      if(running && g_recovering)
      {
         // EA was offline across reset: reconstruct balance baseline from deal history.
         if(!BalAtDayStart(ds, base))
         {
            baselineFailed = true;
            base = (s_daily > 0) ? c_eq + s_account * s_daily / 100.0 : c_bal;
            if(s_daily > 0 && g_blocked == 0) g_blocked = 1; // Fail closed: do not erase today's loss on history errors.
            if(s_alerts) Alert("PropFirmGuard: تاریخچه معاملات برای محاسبه مبنای روز در دسترس نیست؛ معاملات تا ریست بعدی مسدود شدند.");
         }
         if(s_higher && (datetime)GVGet("dayEqKey", 0) == ds)
            base = MathMax(base, GVGet("dayEq", base));
      }
      else if(running || g_fresh)
      {
         base = s_higher ? MathMax(c_bal, c_eq) : c_bal;
         GVSet("dayEq", MathMax(c_bal, c_eq)); GVSet("dayEqKey", (double)ds);
      }
      else
      {
         if(!BalAtDayStart(ds, base))
         {
            baselineFailed = true;
            base = (s_daily > 0) ? c_eq + s_account * s_daily / 100.0 : c_bal;
            if(s_daily > 0 && g_blocked == 0) g_blocked = 1;
            if(s_alerts) Alert("PropFirmGuard: تاریخچه معاملات برای محاسبه مبنای روز در دسترس نیست؛ معاملات تا ریست بعدی مسدود شدند.");
         }
         if(s_higher && (datetime)GVGet("dayEqKey", 0) == ds) base = MathMax(base, GVGet("dayEq", base));
      }
      g_fresh = false;
      g_dayKey = ds;
      g_dayRef = base;
      g_warnDaily = false;
      if(running && g_blocked == 1 && s_unblock && !baselineFailed) g_blocked = 0;
      SaveState();
   }
   g_recovering = false;
   if(c_eq > g_peak){ g_peak = c_eq; GVSet("peak", g_peak); }

   bool dEn = s_daily > 0, tEn = s_max > 0;

   //--- زیان روزانه
   c_dailyLimit = s_account * s_daily / 100.0;
   c_dailyLoss  = MathMax(0.0, g_dayRef - c_eq);
   c_dailyLeft  = dEn ? c_dailyLimit - c_dailyLoss : 1e12;

   //--- افت کل
   double top = s_trailing ? g_peak : s_account;
   c_floor = s_account * (1.0 - s_max / 100.0);
   if(s_trailing)
   {
      double initialFloor = s_account * (1.0 - s_max / 100.0);
      // A trailing floor may ratchet upward, but must never move downward below the initial floor.
      c_floor = MathMax(initialFloor, MathMin(s_account, g_peak - s_account * s_max / 100.0));
   }
   double totalLeft = tEn ? c_eq - c_floor : 1e12;
   c_ddUsed  = MathMax(0.0, top - c_eq);
   c_ddLimit = top - c_floor;
   c_ddRatio = (tEn && c_ddLimit > 0) ? c_ddUsed / c_ddLimit : 0;

   //--- تارگت
   c_target = s_account * s_target / 100.0;
   c_profit = c_bal - s_account;
   c_pRatio = c_target > 0 ? c_profit / c_target : 0;

   c_tdays   = CountTradingDays();
   c_elapsed = (int)((now - g_start) / 86400);

   //--- نقض و موفقیت
   if(g_blocked == 0 || g_blocked == 3)
   {
      if(tEn && totalLeft <= 0 && g_blocked != 2)
      {
         g_blocked = 2; SaveState();
         if(s_auto) CloseEverything();
         if(s_alerts) Alert("PropFirmGuard: حد افت کل نقض شد! چالش شکست خورد.");
      }
      else if(dEn && c_dailyLeft <= 0 && g_blocked == 0)
      {
         g_blocked = 1; SaveState();
         if(s_auto) CloseEverything();
         if(s_alerts) Alert("PropFirmGuard: حد زیان روزانه نقض شد!");
      }
   }
   if(g_blocked == 0 && c_target > 0 && c_profit >= c_target && c_tdays >= (int)s_mindays && PositionsTotal() == 0 && OrdersTotal() == 0)
   {
      g_blocked = 3; SaveState();
      if(s_alerts) Alert("PropFirmGuard: تبریک! تارگت سود و حداقل روز معاملاتی کامل شد.");
   }
   if(g_blocked == 0 && s_maxdays > 0 && c_elapsed >= (int)s_maxdays)
   {
      g_blocked = 4; SaveState();
      if(s_alerts) Alert("PropFirmGuard: مهلت چالش تمام شد.");
   }

   //--- مسدودی
   if(s_auto && (g_blocked == 1 || g_blocked == 2 || g_blocked == 4 || (g_blocked == 3 && s_stop)))
      if(PositionsTotal() > 0 || OrdersTotal() > 0) CloseEverything();

   //--- ریسک شناور
   if(g_blocked == 0 || (g_blocked == 3 && !s_stop)) EnforceRisk();
   CalcRisk();

   //--- هشدارها
   if(s_alerts && g_blocked == 0)
   {
      if(!g_warnDaily && dEn && c_dailyLoss / c_dailyLimit >= s_warn / 100.0)
      { g_warnDaily = true; Alert("PropFirmGuard: به ", DoubleToString(s_warn, 0), "% حد زیان روزانه رسیدی!"); }
      if(!g_warnTotal && tEn && c_ddRatio >= s_warn / 100.0)
      { g_warnTotal = true; Alert("PropFirmGuard: به ", DoubleToString(s_warn, 0), "% حد افت کل رسیدی!"); }
      if(!g_warnRisk && dEn && (PositionsTotal() > 0 || OrdersTotal() > 0) && c_dailyLeft > 0 && c_totalRisk >= c_dailyLeft)
      { g_warnRisk = true; Alert("PropFirmGuard: ریسک شناور از زیان روزانه باقی‌مانده بیشتر است!"); }
      if(PositionsTotal() == 0 && OrdersTotal() == 0) g_warnRisk = false;
   }

   //--- مدیریت سرمایه: تریلینگ، پلن روی چارت
   if(g_msg != "" && TimeLocal() - g_msgT > 12) g_msg = "";
   TrailTick();
   PlanTick();

   if(!g_drag && g_pl_drag == 0)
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
   P  = "PG_"  + (string)AccountInfoInteger(ACCOUNT_LOGIN) + "_";
   PL = "PGP_" + (string)AccountInfoInteger(ACCOUNT_LOGIN) + "_";
   g_atr = iATR(_Symbol, _Period, 14);
   LoadSettings();
   if(!GlobalVariableCheck(P + "start"))
   {
      ResetChallenge();
      // اولین اتصال: مبنا = بالانس ابتدای امروز تا معاملات امروز هم حساب شوند
      double firstDayBase = 0;
      if(BalAtDayStart(DayStart(TimeCurrent()), firstDayBase)) g_startBalance = firstDayBase;
      s_account = g_startBalance;
      g_fresh = false;
      SaveState();
   }
   else LoadState();
   // Keep persisted day key so daily-unblock logic survives terminal restarts.
   g_recovering = true;
   LoadLayout();
   g_theme = (int)GVGet("theme", 0);
   if(g_theme < 0 || g_theme > 5) g_theme = 0;
   SetPanelPalette();
   if(g_theme > 0) ApplyChart();
   g_page = 0;
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   trade.SetAsyncMode(false);
   trade.SetDeviationInPoints(30);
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
   ChartRedraw();
}
void OnTick()  { Update(); }
void OnTimer() { Update(); }
void OnTrade() { Update(); }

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
         if(mx >= g_px + S(120) && mx <= g_px + S(PW) && my >= g_py && my <= g_py + S(HDR_H - 3))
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

      if(k == "btn_min"){ g_min = !g_min; ClampPanel(); SaveLayout(); Redraw(); }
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
      else if(k == "btn_reset")
      {
         if(MessageBox("چالش جدید شروع شود؟ همه آمارها ریست می‌شود و بالانس فعلی مبنای چالش می‌شود.", "PropFirmGuard", MB_YESNO | MB_ICONQUESTION) == IDYES)
         { ResetChallenge(); Update(); Redraw(); }
      }
      else if(k == "btn_def")
      {
         double fixedStartBalance = g_startBalance;
         LoadDefaults(); s_account = fixedStartBalance; SaveSettings(); g_dayKey = 0; Redraw();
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
               SaveSettings();
               if(key == "higher") g_dayKey = 0;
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
      if(key == "account" || key == "back")
      {
         string tx2 = NormNum(ObjectGetString(0, sp, OBJPROP_TEXT));
         double v2 = StringToDouble(tx2);
         if(StringLen(tx2) > 0 && v2 >= (key == "account" ? 1.0 : 0.0))
         {
            if(key == "account")
            {
               g_startBalance = v2; s_account = v2;
               g_peak = MathMax(c_eq, v2);
               SaveSettings(); GVSet("peak", g_peak);
            }
            else g_start = TimeCurrent() - (datetime)((long)MathRound(v2) * 86400);
            SaveState();
         }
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
            if(key == "reset") g_dayKey = 0;
            if(key == "warn") { g_warnDaily = g_warnTotal = false; }
         }
         else Print("PropFirmGuard: مقدار نامعتبر برای ", key);
         Update();
         Redraw();   // نمایش مقدار نهایی (یا برگرداندن مقدار قبلی)
         break;
      }
   }
}
//+------------------------------------------------------------------+
