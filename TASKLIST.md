# Tasklist اپلیکیشن موبایل LIMS (Flutter WebView)

تاریخ بررسی اولیه: 2026-12-19. موارد بعدی با تاریخ خودشان به‌روز شده‌اند.

مبنا: `Architecture_Review_Report.md` (SRS نسخه ۳.۰) و `MIGRATION_SPEC.md` در مقابل کد واقعی `lib/`، `android/`، `build_system/`، `.github/`.
علامت‌ها: `[x]` انجام شده و در کد دیده شد · `[ ]` انجام نشده · `[~]` ناقص یا متفاوت با SRS (توضیح کنارش هست).
**بررسی اولیه فقط با خواندن کد بود و هیچ موردی روی گوشی واقعی تست نشده است.** پس «انجام شده» یعنی کد موجود است، نه اینکه کارکردش روی گوشی تأیید شده باشد.

## خلاصه وضعیت

- **انجام‌شده:** اسکلت multi-tenant، سیستم build و CI، Splash، کشف آموزشگاه (UI)، WebView و JS Bridge، پرداخت با deep link، آفلاین، دسترسی دوربین و میکروفون، FCM (دریافت توکن).
- **مانده (مهم‌ترین‌ها، 2026-12-26):** ثبت دستگاه در پورتال، تست روی گوشی، نوار وضعیت، اتصال به API واقعی کشف آموزشگاه.
- **تغییر نسبت به SRS:** `url_launcher` به‌جای Custom Tab، و `lims://` به‌جای `enz-app://`. اینها را تصمیم بگیرید که SRS اصلاح شود یا کد.

---

## ۱. زیرساخت پروژه و Build

- [x] ساختار multi-tenant: پوشه `tenants/<applicationId>/` با `tenant_config.json`، آیکون و برندینگ
- [x] schema برای کانفیگ tenant (`tenants/tenant_config.schema.json`) و اعتبارسنجی آن
- [x] دو حالت `dedicated` و `public` (`app_mode`)
- [x] ۱۳۸ tenant ثبت‌شده: `ir.nscom.lims.student` (public) و ۱۳۷ اپ دانش‌آموزی dedicated
- [x] اسکریپت `build_system/build_tenant.py` (validate، stage، build، run، خروجی در `out/<id>/`) و تست‌های پایتون
- [x] `--validate-only` مستقل از Firebase
- [x] Firebase مشترک برای همه tenantها با `FirebaseOptions` صریح و `--dart-define-from-file`
- [x] GitHub Actions: build با tenant انتخابی، APK/AAB، split ABI، ارسال به Telegram
- [x] کاهش حجم APK release
- [x] مستندات: `CLAUDE.md`، `AGENTS.md`، `build_system/README.md`، `.github/CICD.md`، `Deploy-Local.md` (فارسی)
- [x] override محلی فقط برای debug (`DEV_PORTAL_URL`، قبول گواهی self-signed فقط در debug)
- [~] CI در SRS GitLab بود، پیاده‌سازی با **GitHub Actions** است. SRS اصلاح شود یا CI منتقل شود.
- [ ] آپلود خروجی به MinIO/S3
- [ ] فراخوانی `POST /api/v1/ci/register-release` با هدر `X-CI-Api-Key` بعد از build
- [ ] trigger پارامتریک با `TARGET_TENANTS` (فعلاً `workflow_dispatch` ورودی tenants دارد، که احتمالاً کافی است؛ تأیید شود)
- [~] ثبت tenant برای بقیه آموزشگاه‌ها: همهٔ اپ‌های دانش‌آموزی اندروید انجام شد (2026-12-26)؛ اپ‌های والدین و معلم مانده
- [~] keystore و package name برابر نسخه Xamarin برای آپدیت بدون خطا: برای `ir.nscom.lims.student` با APK کافه‌بازار تأیید شد (2026-12-26)؛ یک اپ اختصاصی هم بررسی شود
- [ ] تأیید محدودیت API key فایربیس برای هر package و گواهی امضا
- [x] اجرای `flutter analyze` و `flutter test` (2026-12-20، branch `feat/mobile-application-version-check`: هر دو سبز)

## ۲. Splash و Startup (SRS §3.1، Spec §3.1)

- [x] `SplashScreen` با لوگوی tenant، عنوان فارسی و loading
- [x] حداقل ۱.۵ ثانیه نمایش
- [x] بارگذاری کانفیگ، گرفتن توکن FCM (حداکثر ۳ ثانیه صبر)، خواندن آموزشگاه ذخیره‌شده و بررسی اتصال به‌صورت موازی
- [x] مسیریابی: dedicated مستقیم به WebView، public با آموزشگاه ذخیره‌شده به WebView، بدون آموزشگاه به Discovery (`resolveStartupRoute`)
- [x] برچسب نسخه
- [~] چک نسخه با `GET /api/v1/mobile-application/version-check` (SRS §3.2، §7.1): کد و تست با `MockClient` روی branch `feat/mobile-application-version-check` (2026-12-20)؛ به API واقعی وصل نشده و روی دستگاه تست نشده
- [~] صفحهٔ آپدیت اجباری، دیالوگ اختیاری و لینک `downloadUrl` → `bazaar://details?id=...` → `https://cafebazaar.ir/app/...`: کد و تست ویجت؛ روی دستگاه تست نشده
- [~] آدرس پورتال اپ اختصاصی از سرور (`mobile-application/portal-url`) با ذخیرهٔ آخرین آدرس: کد و تست؛ روی دستگاه تست نشده
- [x] پاک‌سازی کش و دیتابیس قدیمی Xamarin (SRS §3.1): `LegacyAppCleaner.kt`. به‌جای فلگ `first_run_v_flutter` در هر اجرا فقط فایل‌های شناخته‌شدهٔ اپ قدیمی را حذف می‌کند، تا پاک‌سازی نیمه‌کاره و دادهٔ برگشته از backup هم پوشش داده شود. با آپدیت واقعی از نسخهٔ 2.8.7 روی emulator (Android 15) تست شد (2026-12-26)

## ۳. کشف آموزشگاه، فقط اپ عمومی (SRS §1، §7.2)

- [x] `AcademyDiscoveryScreen` با دو حالت کدملی و QR (`SegmentedButton`)
- [x] اعتبارسنجی کدملی ایرانی (`national_code.dart`)
- [x] انتخاب از لیست وقتی چند آموزشگاه برگردد (`academy_picker_sheet`)
- [x] اسکنر QR با `mobile_scanner`، آزاد شدن دوربین هنگام خروج از تب
- [x] `AcademyQrParser`: URL یا JSON، فقط https و فقط زیر `allowedDomains`
- [x] ذخیره آموزشگاه در secure storage (`academy_store`)
- [x] تغییر آموزشگاه از وب (`academy.switch`، `FlutterBridge.postMessage('switch_academy')`) و از صفحه آفلاین
- [x] متن فارسی اسکن QR اصلاح شد (کامیت `c74e5fa`)
- [~] جستجو با کدملی: کلاینت با قرارداد **فرضی** `GET {lookupUrl}?nationalCode=` نوشته شده. در release بدون `lookupUrl` همیشه خطا می‌دهد، و در debug داده Mock برمی‌گردد. SRS می‌گوید `POST /api/v1/public-app/discover-by-national-code`.
- [ ] پیاده‌سازی endpoint بک‌اند `discover-by-national-code` (در `next/services` پیدا نشد) و تنظیم `lookupUrl` در tenant عمومی
- [ ] endpoint `GET /api/v1/public-app/resolve-qr` در بک‌اند و استفاده از آن در کلاینت (الان QR فقط محلی parse می‌شود)
- [ ] تصمیم: پایدار کردن قالب محتوای QR (URL یا JSON یا `qrPayload`)
- [ ] تست روی دستگاه واقعی: دوربین، QR، رد دائم مجوز دوربین در صفحه اسکن

## ۴. WebView و ناوبری (SRS §3.4، §3.5، Spec §3.3)

- [x] `flutter_inappwebview` با تنظیمات امن (بدون دسترسی به فایل، mixed content ممنوع)
- [x] دکمه Back: اول تاریخچه WebView، بعد خروج با دوبار فشردن (`PopScope`)
- [x] Offline Overlay با دکمه «تلاش مجدد» و رصد `connectivity_plus` و `onReceivedError`
- [x] تلاش خودکار بعد از برگشت اینترنت
- [x] لینک‌های خارج از دامنه مجاز (tel، mailto، سایت خارجی، درگاه) به سیستم‌عامل سپرده می‌شوند و در WebView اعتماد‌شده اجرا نمی‌شوند
- [x] پاک کردن تاریخچه بعد از logout (`navigation.resetHistory`)
- [x] تم و فونت هماهنگ با React (Vazirmatn، رنگ‌ها، RTL اجباری، فقط Light)
- [~] خروج از برنامه: SRS دیالوگ تأیید می‌خواهد؛ کد **SnackBar با دوبار فشردن** دارد. تصمیم بگیرید کدام بماند.
- [~] فونت: SRS «IranYekan با FaNum» می‌گوید، کد و `MIGRATION_SPEC` از **Vazirmatn** استفاده می‌کنند. SRS اصلاح شود.
- [x] اولویت اول Back: بستن مودال، باتم‌شیت یا منوی باز پورتال قبل از تاریخچه WebView (`web_dialogs.dart`)
- [x] Pull-to-refresh (`MIGRATION_SPEC` §3.3): فقط در صفحه‌هایی که کاربر در آن‌ها چیزی وارد یا انتخاب نمی‌کند (`pull_to_refresh_policy.dart`). با صفحهٔ آزمایشی تست شد (2026-12-26)؛ با صفحه‌های بعد از ورود پورتال تست نشده است
- [x] رنگ `StatusBar` و `SystemNavigationBar` (سفید با آیکون تیره، SRS §6): `AppTheme.systemBars`. روی Android 16 تست شد، با گوشی در حالت تاریک هم (2026-12-26). Android 14 و پایین‌تر تست نشده است
- [ ] شعاع 20 برای دیالوگ و کارت و 32 برای باتم‌شیت (SRS §6) در `app_theme.dart` تطبیق داده شود (بررسی نشد)

## ۵. JS Bridge (SRS §4.1، §4.2)

- [x] قرارداد نسخه ۳ با `window.NativeShell` و `window.FlutterBridge`
- [x] هندلرها: `auth.setToken`، `auth.clearToken`، `auth.getToken`، `app.getInfo`، `push.getToken`، `academy.switch`، `payment.getPendingResult`، `navigation.resetHistory`
- [x] هر هندلر درخواست از دامنه غیرمجاز را رد می‌کند
- [x] تزریق توکن ذخیره‌شده قبل از رندر صفحه (user script در document start)
- [x] ذخیره توکن در `flutter_secure_storage` و پاک‌سازی هنگام logout
- [x] تست‌های قرارداد و origin (`js_bridge_contract_test`، `js_bridge_origin_test`)
- [x] پورتال‌های با پورت غیر پیش‌فرض
- [~] نام دستورها با SRS فرق دارد. SRS `START_RECORDING`، `STOP_RECORDING`، `OPEN_BBB_CLASS`، `OPEN_PAYMENT`، `CHANGE_INSTITUTE` می‌گوید؛ کد اسم‌های `namespace.method` دارد. معادل `CHANGE_INSTITUTE` هست (`academy.switch`). بقیه یا لازم نیستند یا پیاده نشده‌اند (پایین‌تر).
- [ ] ضبط صدا با پکیج `record` و Custom Scheme Handler (`app-local://`): **لازم نیست؟** ضبط الان با `getUserMedia` در خود WebView انجام می‌شود (کامیت `71c5a9e`). تصمیم: SRS را به این روش تغییر بدهید یا نیتیو بسازید.
- [~] `OPEN_BBB_CLASS`: لینک کلاس خارج از دامنه به مرورگر بیرونی می‌رود (رفتار ضمنی). دستور جداگانه نیست؛ اگر کلاس روی دامنه پورتال باشد، داخل WebView می‌ماند. تست شود.
- [ ] تست دستی در پورتال واقعی: ضبط صدا، آپلود، پرداخت (React تا چه حد از bridge استفاده می‌کند؟ `native-payment.ts` و `get-app-client.ts` در پورتال هست)

## ۶. پرداخت (SRS §4.3، §7.4)

- [x] deep link `lims://<applicationId>/payment?status=&tracking=&session=&synced=`
- [x] `intent-filter` برای هر tenant با host جدا (`deepLinkHost` در Gradle)
- [x] `PaymentLinkService` و `PaymentResultDispatcher`: رویداد `nativepaymentresult` یا `payment.getPendingResult`، فقط یک‌بار تحویل
- [x] `paymentCallbackUrl` در `app.getInfo`
- [x] تست `payment_deep_link_test`
- [~] SRS از `enz-app://` و `intent://` و Custom Tab (`ChromeSafariBrowser`) می‌گوید. کد: scheme `lims://` و باز کردن درگاه در **مرورگر بیرونی** با `url_launcher`. تصمیم بگیرید.
- [ ] تست کامل روی دستگاه: درگاه، برگشت به اپ، نمایش رسید
- [~] `App=<applicationId>` در آدرس برگشت: Finance آن را از claim مربوط به `AppPackage` در توکن می‌سازد و صفحهٔ رسید پورتال به deep link می‌فرستد (کد در `origin/stage` خوانده شد، 2026-12-26). با پرداخت واقعی تست نشده است

## ۷. فایل (SRS §4.4)

- [x] آپلود (`<input type=file>`): گالری، دوربین (عکس و ویدیو)، PDF و فایل ۲۵ مگابایتی، و ضبط صدا روی emulator (Android 15) با صفحهٔ آزمایشی که کد چت و پروفایل را تکرار می‌کند تست شد؛ checksum یکسان (2026-12-26). دوربین قبلاً کار نمی‌کرد: `CameraChooser.kt`. با چت واقعی، گوشی واقعی و Android 14 و پایین‌تر تست نشده است
- [x] دانلود فایل چت (`blob:`): ذخیره در پوشهٔ Download با نام اصلی و دکمهٔ «باز کردن». روی emulator (Android 16) با صفحهٔ آزمایشی که کد دانلود چت را تکرار می‌کند تست شد: ۱، ۵ و ۲۵ مگابایت با checksum یکسان (2026-12-26). با چت واقعی تست نشده است
- [x] دانلود با لینک معمولی: در مرورگر گوشی باز می‌شود. فایل‌های آموزشی از این نوع‌اند (آدرس آن‌ها از تنظیم `DownloadBaseUrl` آموزشگاه ساخته می‌شود)
- [~] مجوزها: Android 10 به بالا مجوز لازم ندارد. مسیر Android 9 و پایین‌تر (`WRITE_EXTERNAL_STORAGE`) نوشته شده ولی روی دستگاه تست نشده است

## ۸. Push Notification (SRS §5)

- [x] راه‌اندازی Firebase پیش از `runApp` و handler پس‌زمینه با همان helper
- [x] درخواست `POST_NOTIFICATIONS` (اندروید ۱۳+) و گرفتن توکن FCM
- [x] دریافت توکن جدید (`onTokenRefresh`) و نگهداری در `PushService.token`
- [x] کانال `lims_updates`
- [x] `push.getToken` برای پورتال
- [x] **پروژهٔ Firebase:** `firebase.local.json` با `google-services.json` آقای غفار ساخته شد؛ همان پروژهٔ پورتال stage است و emulator با آن توکن گرفت (2026-12-26)
- [~] ثبت دستگاه بعد از لاگین با `POST /api/v1/notification/devices` در `studentpanel` (موجود روی stage). پورتال انجام می‌دهد، چون فقط آن توکن دانش‌آموز را دارد: `docs/frontend-requests/02-push-notifications.md`
- [x] خبر دادن توکن جدید به پورتال (رویداد `nativepushtoken`)
- [x] عوض کردن توکن هنگام logout و تغییر آموزشگاه، به‌جای `unregister`: سرویس Messaging صاحب اول هر توکن را نگه می‌دارد
- [x] نمایش پیام وقتی اپ باز است: نوار داخل اپ با دکمهٔ «مشاهده». اعلان سیستمی (`flutter_local_notifications`) پیاده نشده است
- [x] کلیک روی اعلان: باز شدن `data.callbackUrl` (فقط https؛ دامنهٔ پورتال در WebView، بقیه در مرورگر)
- [ ] تست روی دستگاه با GMS: حالت‌های Foreground، Background، Terminated
- [ ] محدودیت دسترسی دستگاه بدون Google Play services (فقط خطا ثبت می‌شود)

## ۹. مجوزها (SRS §3.3)

- [x] دوربین و میکروفون به‌صورت lazy برای `getUserMedia`، فقط برای دامنه پورتال (`WebMediaPermissions`)
- [x] رد دائم: SnackBar با دکمه «تنظیمات» که `openAppSettings` را باز می‌کند
- [x] `uses-feature` اختیاری برای دوربین و میکروفون
- [~] SRS «دیالوگ نیتیو راهنما» می‌خواهد؛ کد SnackBar دارد.
- [~] `POST_NOTIFICATIONS` در شروع برنامه درخواست می‌شود (مطابق SRS).

## ۱۰. بک‌اند و یکپارچگی (SRS §7)

SRS ۷ وب‌سرویس تعریف کرده. در `next/services` هیچ‌کدام از این مسیرها پیدا نشد (جستجوی `mobile-app`، `version-check`، `register-device`، `public-app`، `discover-by-national`):

- [x] `GET /api/v1/mobile-application/version-check` (در `stage` سرویس‌های `customer` و `studentpanel`)
- [~] `GET /api/v1/mobile-application/portal-url` (branch `feat/mobile-application-portal-url` در `studentpanel`؛ در SRS نیست)
- [ ] `POST /api/v1/ci/register-release`
- [ ] `POST /api/v1/public-app/discover-by-national-code`
- [ ] `GET /api/v1/public-app/resolve-qr`
- [x] ثبت دستگاه: `POST /api/v1/notification/devices` در `studentpanel` (در SRS با نام `register-device`)
- [ ] لغو ثبت دستگاه در `studentpanel` نیست؛ اپ به آن نیاز ندارد (توکن عوض می‌شود)
- [ ] `POST /api/v1/payments/callback` با ریدایرکت به اپ
- [x] چیزی که **هست و در SRS نیست:** `Identity` مسیر `mobile-application-login/*` (login، otp، refresh-token) دارد. در Flutter استفاده نمی‌شود (لاگین در React است)، ولی بررسی کنید با SRS §4.1 هماهنگ است.

> این بخش فقط با grep روی کد بررسی شد. ممکن است endpoint در repo دیگری یا با اسم دیگری باشد. قبل از شروع کار، با تیم بک‌اند تأیید کنید.

## ۱۱. تست و کیفیت

- [x] تست‌های واحد: academy، dev_overrides، firebase_bootstrap، js_bridge (contract و origin)، payment_deep_link، tenant_manager، web_media_permissions
- [x] تست‌های پایتون برای build system
- [x] اجرای همه تست‌ها و `flutter analyze` (2026-12-26، Flutter 3.44.8: ۱۴۳ تست Flutter سبز؛ ۳۰ تست پایتون پیش از دانلود فایل سبز بود)
- [x] تست برای `app_startup` و `web_shell_screen` (با `test/support/fake_web_view.dart`)
- [ ] تست برای `session_store` و `academy_qr_parser`
- [ ] تست روی دستگاه واقعی (چند نسخه اندروید، دستگاه بدون GMS)
- [ ] مهاجرت از Xamarin: آزمایش آپدیت روی گوشی که نسخه Xamarin دارد
- [ ] iOS: پروژه فقط Android است (SRS هم فقط Android و کافه بازار را می‌گوید؛ تأیید شود که iOS لازم نیست)

---

## پیشنهاد ترتیب کار

1. **اجرای `flutter analyze && flutter test`** و برگرداندن `assets/tenant/tenant_config.json` (۵ دقیقه، برای دانستن نقطه شروع).
2. **تصمیم درباره موارد `[~]`** (خروج، Custom Tab، `lims://`، ضبط صدا، GitHub به‌جای GitLab) تا SRS و کد یکی شوند.
3. **تأیید بک‌اند:** کدام endpointهای §۱۰ وجود دارند. بدون آن، کشف آموزشگاه و ثبت دستگاه قابل اتمام نیست.
4. **ثبت دستگاه FCM** و باز شدن صفحه از اعلان (بیشترین ارزش برای کاربر).
5. **چک نسخه و آپدیت اجباری** و پاک‌سازی Xamarin (لازم برای انتشار روی کافه بازار).
6. تست آپلود، **StatusBar**، pull-to-refresh.
7. **تست دستگاه واقعی** قبل از انتشار.
