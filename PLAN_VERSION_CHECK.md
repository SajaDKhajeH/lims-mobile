# پلن: چک نسخه و آپدیت اجباری/اختیاری

نسخه‌ی ۲.۶ · تاریخ: 2026-12-20 (بازبینی با `customer` شاخه‌ی `stage`، کامیت `7c65a48`) · وضعیت: **بخش `customer` پیاده، merge و پکیج آن منتشر شده؛ `studentpanel` پیاده و push شده و در حال merge است؛ Flutter پیاده و commit شده (push نشده)؛ تست روی دستگاه مانده است (جدول زیر).**
مبنا: تسک 883، SRS §3.2 و §7.1، کد Flutter، `services/customer`، `services/studentpanel`، `services/identity`، `libraries/fusion`.
نشانه‌ها: **[V]** در کد دیده شد، **[I]** استنباط، **[U]** نامعلوم.

## ۰. وضعیت اجرا (2026-12-26)

پرامپت‌های آماده برای هر مرحله: [NEXT_SESSION.md](NEXT_SESSION.md)

| بخش | وضعیت |
|---|---|
| `customer` (§۴) | انجام شد: در `stage` merge شده (`67f2be0`) و `Novin.Customer.Client` 1.0.100 منتشر شده [V]. ۷۵ تست واحد و ۳۹ بررسی روی PostgreSQL موقت سبز بود؛ Redis واقعی تست نشده. روی محیط stage deploy شده است (گفتهٔ توسعه‌دهنده، 2026-12-20) |
| `studentpanel` (§۵) | پیاده و در `stage` merge شد (`da1e85d`، commit `60029af`) [V]. build بدون خطا و هشدار جدید؛ با یک `customer` ساختگی محلی تست شد (اجباری، اختیاری، بدون آپدیت، package ناشناخته، پارامتر ناقص) [V]. `next-checking-conventions` کامل (۱۰ agent) اجرا شد: مورد واقعی CRITICAL یا WARNING پیدا نشد؛ دو قاعده‌ی «Vm در پروژه‌ی Client» و «کنترلر، proxy خودش را پیاده کند» در این سرویس موضوعیت ندارند، چون BFF پروژه‌ی Client ندارد. روی stage deploy شده و جواب می‌دهد (2026-12-26). **مانده:** production |
| Flutter (§۶) | پیاده و در `dev` merge شد (2026-12-26): branch `feat/mobile-application-version-check` در repo فلاتر از `dev` محلی (`54eb6b4`، یک commit جلوتر از `origin/dev`). commitها: `796b545` (اسناد و `tools/`) و `0089625` (کد). `flutter analyze` بدون مورد، `flutter test` (۱۰۰ تست) و تست‌های پایتون `build_system` (۲۶ تست) سبز [V]. به API واقعی وصل نشده؛ HTTP با `MockClient` و UI با تست ویجت تست شد. نسخهٔ شروع 3.0.0 (`pubspec.yaml` و پیش‌فرض `build_tenant.py`). جزئیات و تصمیم‌ها در §۶.۱. روی emulator به stage واقعی وصل شد (2026-12-26). **مانده:** تست روی گوشی (§۸ مرحلهٔ ۴) |
| انتقال برنامه‌ها | اسکریپت‌ها آماده‌اند: [PLAN_APPS_MIGRATION_AND_BUILD.md](PLAN_APPS_MIGRATION_AND_BUILD.md) |

## ۱. هدف

هنگام Splash، build نصب‌شده با آخرین release منتشرشده مقایسه می‌شود:

- **اجباری:** صفحه‌ی غیرقابل‌بستن با دکمه‌ی به‌روزرسانی. پورتال باز نمی‌شود.
- **اختیاری:** پورتال باز می‌شود و دیالوگ «بعداً / به‌روزرسانی» نمایش داده می‌شود.
- **بدون آپدیت یا هر خطا:** اپ مثل قبل باز می‌شود (fail-open).

## ۲. تصمیم‌های معماری

### ۲.۱ داده در `customer`، endpoint عمومی در `studentpanel`

```
Flutter ──HTTPS──► studentpanel (BFF، AllowAnonymous) ──Customer.Client──► customer (داخلی) ──► PostgreSQL + cache
```

- `customer` سرویس داخلی است: هیچ کنترلری `[Authorize]` یا `[AllowAnonymous]` ندارد و `UseCommon` بدون `useAuth` صدا زده می‌شود [V]. **اپ نباید مستقیم به آن وصل شود**؛ باز کردنش به اینترنت، CRUD بدون احراز هویت را هم باز می‌کند.
- لبه‌ی عمومی دانش‌آموز `studentpanel` است. الگوی دقیق همین کار آنجا هست: `AutoLoginLinkController` با `[AllowAnonymous]` درخواست را به proxy سرویس مالک می‌دهد [V].
- `customer` مالک داده است، چون دامنه‌ی release و رجیستری مشتری آنجاست.

### ۲.۲ موجودیت جدید، نه توسعه‌ی `release-note`

`Release` فعلی یادداشت انتشار محصول است: به segment مشتری وصل می‌شود، `Version` رشته‌ای دارد و popup آن تاریخ انقضا دارد [V]. نسخه‌ی اپ به **package** وصل است و build عددی و پرچم اجبار دارد. ترکیب این دو، معنای هر دو را خراب می‌کند.

### ۲.۳ نام‌گذاری از واژگان موجود Next

- `MobileApplication`: مثل `mobile-application-login` در identity [V].
- `AppPackage` (نه `packageName`): مثل claim و validator در identity. حداکثر ۱۵۰ کاراکتر، با همان الگوی regex برای Android [V]. برای iOS خط تیره هم مجاز است و underscore مجاز نیست.
- **شناسه‌ی برنامه = `AppPackage` + `Platform`.** یک package می‌تواند هم در Android و هم در iOS ثبت شود (در داده‌ی فعلی ۵۳ مورد [V]). هیچ‌کدام بعد از ثبت تغییر نمی‌کند.
- package **به حروف حساس است**؛ در tenantها شناسه‌ای مثل `Ir.shimamehr.parent` هم وجود دارد [V].

### ۲.۴ انحراف‌های آگاهانه از متن تسک

| تسک | این پلن | دلیل |
|---|---|---|
| JSON خام | داخل `data` پاکت `ApiResult` | `ApiResultFilter` همه‌ی پاسخ‌ها را می‌پیچد [V] |
| 204 برای نسخه‌ی به‌روز | 200 با `data: null` | الگوی موجود `GetByCustomerIdAsync`؛ serializer کلاینت 204 را فقط برای `ApiResult` بدون داده پشتیبانی می‌کند [V] |
| 404 برای package ناشناخته | 200 با `data: null` و `LogWarning` | proxy برای پاسخ ناموفق exception می‌دهد و BFF همان status سرویس `customer` را برمی‌گرداند [V]، پس این حالت عادی به شکل خطا دیده و لاگ می‌شود. برای اپ هم هر دو حالت یعنی «آپدیتی نیست» |
| `IMemoryCache` | `IHybridCache` فیوژن | استاندارد cache در customer؛ ابطال بین instanceها را هم دارد [V] |
| `packageName` و `/mobile/` | `appPackage` و `/mobile-application/` | §۲.۳ |

### ۲.۵ مقایسه با build پایه، نه `versionCode` نصب‌شده

CI پیش‌فرض APK را per-ABI می‌سازد و Flutter به `versionCode` مقدار اضافه می‌کند: `1000+N` برای arm32 و `2000+N` برای arm64؛ AAB و universal همان `N` هستند [V]. اگر اپ `versionCode` واقعی را بفرستد، build شماره‌ی 42 روی arm64 عدد 2042 است و **آپدیت 43 را هرگز نمی‌بیند**.

راه‌حل: `build_tenant.py` مقدار `N` را با `--dart-define=APP_BUILD_NUMBER` تزریق می‌کند. `package_info_plus` لازم نیست.

### ۲.۶ آدرس API: یک مقدار مشترک برای همه‌ی tenantها

`--dart-define=API_BASE_URL` (آدرس studentpanel) از build system می‌آید، نه از کانفیگ هر tenant. پورتال React هم یک `VITE_STUDENT_BASE_URL` در سطح build دارد [V]. تکرار آن در ۴۰۰ فایل خطاساز است و endpointهای بعدی SRS (مثل `register-device`) هم همین مقدار را لازم دارند.

## ۳. قرارداد API

### ۳.۱ عمومی (studentpanel)

```
GET /api/v1/mobile-application/version-check?appPackage={applicationId}&platform=Android&currentBuildNumber={N}
```

آپدیت موجود است:

```json
{
  "isSuccess": true,
  "message": null,
  "validationErrors": {},
  "data": {
    "latestVersion": "3.0.2",
    "latestBuildNumber": 302,
    "isForce": false,
    "downloadUrl": null,
    "updateNotes": [{ "text": "...", "englishText": "...", "isFeature": true }]
  }
}
```

به‌روز است یا package ثبت نشده: `200` با `"data": null`. پارامتر ناقص یا نامعتبر: `400` با `validationErrors` [V].

قواعد:

- پاسخ‌های واقعی (تست محلی، 2026-12-20) [V]: پاکت یک فیلد اضافه‌ی `traceId` هم دارد و ترتیب فیلدها ثابت فرض نشود؛ `downloadUrl` و `englishText` می‌توانند `null` باشند؛ در پاسخ 400 و 500 فیلد `data` اصلاً وجود ندارد و `isSuccess` برابر `false` است؛ توکن نامعتبر در header مشکلی ایجاد نمی‌کند.
- فقط releaseهای `Published` دیده می‌شوند. آخرین release یعنی بزرگ‌ترین `BuildNumber`.
- `isForce` یعنی **حداقل یک release اجباری منتشرشده با build بزرگ‌تر از build فعلی** هست. پس پریدن از روی یک نسخه‌ی اجباری، اجبار را حذف نمی‌کند.
- `updateNotes` یادداشت‌های آخرین release است، مرتب بر اساس `Order`.
- اجبار برای یک آموزشگاه خاص به پارامتر جدا نیاز ندارد: در حالت dedicated هر آموزشگاه package خودش را دارد.

### ۳.۲ داخلی (customer)

- `GET mobile-application/version-check`: همان منطق، مصرف‌کننده‌اش studentpanel است.
- `mobile-application`: ایجاد، ویرایش، دریافت، لیست.
- `mobile-application-release`: ایجاد، ویرایش، لیست، حذف و `PATCH {id}/status`، مثل `release-note`.

## ۴. کار در `services/customer`

- **Shared:** enum `MobileApplicationPlatform` (`Android = 1`, `Ios = 2`) و `MobileApplicationType` (`Teacher`, `Student`, `Parent`). وضعیت انتشار همان `ReleasePublishStatus` موجود است.
- **Domain:**
  - `MobileApplication : AuditableBaseEntity<long>`: `AppPackage`, `Title`, `Type`, `Platform`.
  - `MobileApplicationRelease : AuditableBaseEntity<long>`: `MobileApplicationId`, `Version`, `BuildNumber`, `IsForce`, `Status`, `PublishedAt`, `DownloadUrl?`.
  - `MobileApplicationReleaseNote : BaseEntity<long>`: `Text`, `EnglishText?`, `IsFeature`, `Order`.
  - navigationها `virtual`، collectionها مقداردهی‌شده، بدون data annotation. ثابت‌های طول در `Domain/Constants`.
- **Infrastructure:** `BaseEntityConfiguration` با `BaseConfigure(builder)` در خط اول؛ index یکتا روی `(AppPackage, Platform)` و روی `(MobileApplicationId, BuildNumber)` برای ردیف‌های حذف‌نشده؛ repository خواندن و نوشتن جدا و شروع از `GetAllAsQuery()`؛ یک migration فقط افزودنی.
- **Application:** سرویس‌ها با primary constructor، DTOها `record` با پسوند `InDto/OutDto`، exceptionهای `sealed` دوزبانه (مثلاً build تکراری).
- **Cache:** سرویس cache با `IHybridCache`، کلید بر اساس `Platform` و `AppPackage`، مدت ۳۰ دقیقه، ابطال پس از هر تغییر release. مقایسه با `currentBuildNumber` بیرون از cache است. package ناشناخته cache نمی‌شود؛ query آن روی index یکتاست.
- **API و Client:** کنترلر = `BaseController` + `IProxy`، مسیرها در `*UriConstants` مشترک، Vmها `record`، mapperهای `internal static`، validator با FluentValidation برای عملیات نوشتن، XML doc.
- **نسخه:** افزایش `Novin.Customer.Client` از 1.0.99 به 1.0.100.
- **تست:** منطق `isForce` و انتخاب آخرین release در پروژه‌ی موجود `tests/Customer.UnitTests` (xUnit).
- پروژه‌ی `Customer.Legacy` در این کار استفاده نمی‌شود.

## ۵. کار در `services/studentpanel`

- ارتقای `Novin.Customer.Client` از 1.0.86. تغییرات شکننده‌ی این فاصله در Package، Website و Personnel است و studentpanel از آن‌ها استفاده نمی‌کند [V].
- ارتقای هم‌زمان `Novin.Fusion` از 1.0.254 به 1.0.255، چون Client جدید به آن وابسته است [V]؛ وگرنه restore خطای downgrade می‌دهد [I].
- proxy جدید باید در `AddCustomerProxyServices` ثبت شده باشد.
- `BaseUriConstants.MobileApplicationPrefix = "mobile-application"` و ثابت مسیر `version-check` (در Client سرویس customer نامش `MobileApplicationUriConstants.CheckVersion` است؛ متد proxy: `IMobileApplicationProxy.CheckVersionAsync`).
- `MobileApplicationController`: `sealed`، `[AllowAnonymous]`، `[ProducesResponseType<ApiResult<...>>]`، با Vm و mapper خودش تا قرارداد عمومی به مدل داخلی گره نخورد.
- validator فقط برای `platform`: مقدار تعریف‌نشده‌ی enum در query ساخته نمی‌شود و بدون این validator نبودن `platform` به‌جای 400 پاسخ 500 می‌داد [V]. `appPackage` را model binding و `currentBuildNumber` را خود `customer` رد می‌کند.
- بدون منطق نسخه، بدون دیتابیس، بدون نیاز به `Origin` یا `customerId`.

## ۶. کار در Flutter

درخواست همیشه `platform=Android` می‌فرستد (پارامتر اجباری است؛ §۳.۱).

**جدید**

- `lib/core/config/app_environment.dart`: خواندن `APP_BUILD_NUMBER` و `API_BASE_URL` (فقط https).
- `lib/core/update/app_update.dart`: مدل و پارس سخت‌گیر پاکت `ApiResult`.
- `lib/core/update/version_check_service.dart`: interface و پیاده‌سازی HTTP، به سبک `AcademyLookupService`.
- `lib/core/update/update_launcher.dart` و `lib/core/update/update_prompt_store.dart` (در secure storage موجود).
- `lib/ui/update/force_update_screen.dart` و `lib/ui/update/optional_update_dialog.dart`.

**ویرایش**

- `app_startup.dart`: چک موازی با FCM و connectivity، timeout سه ثانیه؛ بدترین زمان Splash بیشتر نمی‌شود. خروجی `AppUpdate?` در `StartupResult`.
- `app.dart` و `main.dart`: مسیر اجباری و دیالوگ اختیاری.
- `build_tenant.py`: دو define جدید در هر دو مسیر `build` و `run`، هشدار اگر `API_BASE_URL` در release خالی است، و تست پایتون.
- `build.yml`: متغیر `API_BASE_URL`. مستندات: `CLAUDE.md`، `build_system/README.md`، `CICD.md`، `TASKLIST.md`.

**رفتار**

- آپدیت فقط وقتی پذیرفته می‌شود که `isSuccess == true`، `isForce` بولین و `latestBuildNumber > N` باشد. هر حالت دیگر یعنی «آپدیتی نیست».
- بدون `APP_BUILD_NUMBER` یا `API_BASE_URL` (مثل `flutter run` مستقیم) درخواستی ارسال نمی‌شود.
- **استثنای پرداخت:** اگر اپ با deep link پرداخت باز شده، همان اجرا نه قفل می‌شود و نه دیالوگ می‌گیرد، تا نتیجه‌ی پرداخت از دست نرود.
- «بعداً» برای همان `latestBuildNumber` ذخیره می‌شود.
- صفحه‌ی اجباری با برگشت به اپ دوباره چک می‌کند؛ اگر سرور اجبار را برداشته باشد، کاربر وارد می‌شود.
- **لینک:** اگر `downloadUrl` معتبر و https باشد همان باز می‌شود؛ وگرنه `bazaar://details?id=<applicationId>` و سپس `https://cafebazaar.ir/app/<applicationId>`. از `launchUrl` با fallback استفاده می‌شود و تغییر منیفست لازم نیست.

### ۶.۱ پیاده‌سازی (2026-12-20)

| فایل | کار |
|---|---|
| `lib/core/config/app_environment.dart` | `APP_BUILD_NUMBER` (عدد مثبت) و `API_BASE_URL` (فقط https، بدون query؛ `/` آخر حذف می‌شود). مقدار نامعتبر = خاموش، نه خطا |
| `lib/core/update/app_update.dart` | `AppUpdate.fromEnvelope` (پارس سخت‌گیر §۳.۱)، `resolveUpdateGate` (اجباری / اختیاری / هیچ، با استثنای پرداخت) |
| `lib/core/update/version_check_service.dart` | `HttpVersionCheckService`: `GET {API_BASE_URL}/api/v1/mobile-application/version-check`، بدون توکن. پاسخ غیر 200، `isSuccess` غیر `true` و JSON خراب `VersionCheckException` می‌دهند؛ `data: null` یعنی آپدیتی نیست |
| `lib/core/update/update_launcher.dart` | `downloadUrl` (https) ← `bazaar://details?id=` ← `https://cafebazaar.ir/app/`؛ `launchUrl` بدون `canLaunchUrl`، بدون تغییر منیفست |
| `lib/core/update/update_prompt_store.dart` | «بعداً» برای همان `latestBuildNumber` در secure storage (کلید `update_postponed_build`) |
| `lib/core/startup/app_startup.dart` | `checkForUpdate` موازی با FCM؛ Splash حداکثر ۳ ثانیه منتظر می‌ماند و هر خطا = `null` (fail-open). `StartupResult.update`؛ جواب دیرتر در `StartupResult.lateUpdate` |
| `lib/app.dart`، `lib/main.dart` | اجباری: `ForceUpdateScreen` به‌جای مسیر عادی. اختیاری: مسیر عادی و بعد دیالوگ |
| `lib/ui/update/` | `ForceUpdateScreen`، `showOptionalUpdateDialog`، `UpdateNotesList` |
| `build_tenant.py` | `--api-base-url` / `$API_BASE_URL`؛ هر دو define در `build` و `run`؛ مقدار نامعتبر builder را متوقف می‌کند و مقدار خالی در release فقط هشدار می‌دهد |
| `build.yml` | متغیر مخزن `vars.API_BASE_URL` در مرحلهٔ Build |

تصمیم‌های جزئی که در پلن نبود:

- **`API_BASE_URL` = ریشهٔ studentpanel بدون `/api/v1`**، همان مقدار `VITE_STUDENT_BASE_URL` پورتال [V]. اگر gateway پیشوند مسیر داشته باشد (مثل `https://host/studentpanel`) حفظ می‌شود.
- **برداشتن قفل اجباری فقط با پاسخ سرور:** صفحهٔ اجباری با برگشت به اپ دوباره چک می‌کند؛ اگر این چک خطا بدهد (مثلاً اینترنت قطع است) صفحه می‌ماند. در شروع سرد همان fail-open §۱۰ برقرار است.
- **تشخیص بازشدن با پرداخت:** نتیجهٔ پرداختی که بعد از `bindTenant` در `PaymentLinkService.pending` مانده است. لینک شروع سرد پیش از پایان Splash (حداقل ۱.۵ ثانیه) می‌رسد [V] (emulator، Android 14، 2026-12-28).
- **جواب دیررس (2026-12-28):** بعد از ۳ ثانیه پورتال باز می‌شود، ولی جوابی که تا ۱۰ ثانیه (مهلت HTTP) برسد اعمال می‌شود: اختیاری پیام می‌دهد و اجباری قفل می‌کند، جز وقتی اپ با لینک پرداخت باز شده باشد. قفل روی پورتال باز می‌شود و پورتال زیر آن زنده می‌ماند؛ بعد از آزاد شدن، همان صفحه با دادهٔ تایپ‌شده برمی‌گردد.
- **بستن دیالوگ اختیاری** (Back یا لمس بیرون) مثل «بعداً» ذخیره می‌شود. Back در صفحهٔ اجباری از اپ خارج می‌شود.
- `latestVersion` خالی با شمارهٔ build نمایش داده می‌شود؛ یادداشت بدون `text` حذف می‌شود.

## ۷. انتشار یک نسخه

1. CI نسخه را می‌سازد و release با وضعیت `Draft` ثبت می‌شود.
2. نسخه در کافه بازار منتشر و قابل دانلود می‌شود.
3. **فقط بعد از آن** وضعیت `Published` می‌شود. اگر زودتر شود، اجبار کاربر را پشت نسخه‌ای قفل می‌کند که وجود ندارد.
4. برگشت اضطراری: `PATCH status` به `Draft`. cache همان لحظه باطل می‌شود.

در فاز ۱ ثبت release از API داخلی customer است. `register-release` خودکار در فاز ۲ می‌آید، چون Next هنوز استانداردی برای احراز هویت ماشین به ماشین از بیرون ندارد و ثبت گروهی برای ۴۰۰ package هم لازم دارد.

## ۸. ترتیب اجرا

1. **customer:** entity، migration، سرویس، cache، API، Client. بعد deploy روی stage و انتشار پکیج.
2. **studentpanel:** ارتقای پکیج و endpoint. بعد deploy روی stage.
3. **Flutter:** build system، core با تست، startup، UI، مستندات. با `MockClient` می‌تواند هم‌زمان با ۱ و ۲ جلو برود.
4. **تست سرتاسری روی دستگاه:** بدون آپدیت، اختیاری، اجباری، پرش از نسخه‌ی اجباری، سرور قطع، با و بدون کافه بازار، بازگشت از پرداخت، APK نوع arm64 split.

معیار پذیرش: `flutter analyze` و `flutter test` و تست‌های پایتون سبز؛ build دات‌نت بدون هشدار جدید؛ `next-checking-conventions` بدون CRITICAL و WARNING. `Customer.UnitTests` هم باید سبز باشد. `studentpanel` پروژه‌ی تست ندارد [V]، ولی منطقی هم در آن نوشته نمی‌شود.

Migration خودکار فقط در Development و Staging اجرا می‌شود [V]؛ در production باید دستی و پیش از deploy اجرا شود.

## ۹. پیش‌نیازها و موارد باز

1. **مسیر deploy:** آدرس عمومی studentpanel و وجود rate limit در gateway معلوم نیست [U]. Next در کد سرویس‌ها rate limit ندارد [V]، پس این کار در gateway انجام شود.
2. **نوع بسته در کافه بازار:** کسی که APK نوع split را مستقیم نصب کرده (`2000+N`) نمی‌تواند به AAB بازار (`N+1`) آپدیت شود. باید یک شکل توزیع انتخاب شود یا `VERSION_CODE_OFFSET` تنظیم شود.
3. **مهاجرت از Xamarin:** `VERSION_CODE_OFFSET` باید از بزرگ‌ترین versionCode منتشرشده بیشتر باشد.

## ۱۰. ریسک پذیرفته‌شده

کاربر آفلاین، یا کاربری که سرور برایش پاسخ نمی‌دهد، آپدیت اجباری را نمی‌بیند. این انتخاب عمدی است: قطعی سرور نباید همه‌ی کاربران را قفل کند. اگر نسخه‌ای واقعاً نباید کار کند، خود API باید آن را رد کند.

## ۱۱. خارج از محدوده

`register-release` و آپلود MinIO، iOS، دانلود و نصب APK داخل اپ، پاک‌سازی کش Xamarin، تغییر لاگین و توکن.
