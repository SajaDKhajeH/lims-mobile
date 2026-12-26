# انتقال برنامه‌ها به دیتابیس جدید و گرفتن خروجی

تاریخ بررسی: 2026-12-20. وضعیت: `customer` آماده است و CSV ساخته شده؛ هنوز داده‌ای منتقل نشده است.
مرتبط: [PLAN_VERSION_CHECK.md](PLAN_VERSION_CHECK.md)، [build_system/README.md](build_system/README.md)، [.github/CICD.md](.github/CICD.md)، [Deploy-Local.md](Deploy-Local.md).

## ۱. انتقال برنامه‌ها از LimsUpdater

فقط **عنوان، package، نوع و پلتفرم** منتقل می‌شود. نسخه‌های قبلی منتقل نمی‌شوند. **برنامه‌های iOS فعلاً منتقل نمی‌شوند** (تصمیم 2026-12-20).

### ۱.۱ روش پیشنهادی

یک اسکریپت یک‌بارمصرف، بیرون از کد سرویس‌ها، تا Next هیچ وابستگی‌ای به LimsUpdater پیدا نکند:

1. برنامه‌ها را از `Tbl_MobileVersion` می‌خواند (فقط `SELECT`) و یک CSV می‌سازد. ستون‌های `Token` و `FirebaseGoogleJson` خوانده نمی‌شوند.
2. CSV بازبینی و اصلاح می‌شود.
3. اسکریپت ردیف‌ها را با `POST api/v1/mobile-application` در سرویس `customer` ثبت می‌کند. اجرای دوباره رکورد تکراری نمی‌سازد، چون برنامهٔ تکراری رد می‌شود.

**ساخت CSV (مرحلهٔ ۱، آماده است):**

```powershell
./tools/apps_migration/Export-MobileApplications.ps1
```

خروجی در `out/apps_migration/mobile-applications.csv` است و commit نمی‌شود. اسکریپت فایل موجود را بدون `-Force` بازنویسی نمی‌کند تا اصلاح‌های دستی از بین نرود.

ستون `Import`: ردیف `yes` آمادهٔ ثبت است، `fix` اول باید اصلاح و سپس `yes` شود، و `no` منتقل نمی‌شود. وضعیت 2026-12-26 بعد از اصلاح: ۳۷۰ `yes`، صفر `fix`، ۴۰۹ `no`. دلیل در ستون `Issue` است و ردیف `fix` اول فایل می‌آید.

بعداً برای iOS، اسکریپت را با `-Platforms Ios` و یک `-OutputPath` جدا اجرا کنید تا CSV اصلاح‌شده بازنویسی نشود.

**ثبت CSV در `customer` (مرحلهٔ ۳، آماده است؛ هنوز روی سرویس واقعی اجرا نشده):**

```powershell
# فقط نمایش؛ چیزی ثبت نمی‌شود
./tools/apps_migration/Import-MobileApplications.ps1 -BaseUrl <customer-url> -UserId <id> -WhatIf
# ثبت واقعی
./tools/apps_migration/Import-MobileApplications.ps1 -BaseUrl <customer-url> -UserId <id>
```

- `UserId` به‌عنوان ثبت‌کنندهٔ برنامه‌ها ذخیره می‌شود.
- کل فایل پیش از اولین درخواست بررسی می‌شود. اگر ردیفی ایراد داشته باشد، هیچ چیز ارسال نمی‌شود.
- برنامهٔ موجود رد می‌شود و تغییر نمی‌کند، پس اجرای دوباره بی‌خطر است.
- پیش‌نیاز: نسخهٔ فعلی `stage` سرویس `customer` و migration آن روی محیط مقصد deploy شده باشد.

### ۱.۲ نگاشت مقدارها

| LimsUpdater | مدل جدید |
|---|---|
| `AppPackageName` | `AppPackage` (حساس به حروف بزرگ و کوچک) |
| `AppName` | `Title` (بدون فاصلهٔ اضافه در ابتدا و انتها) |
| `AppType` = 2 / 3 / 16 | `Teacher` / `Student` / `Parent` |
| `PlatformType` = 4 / 5 | `Android` / `Ios` |

### ۱.۳ وضعیت داده

۷۷۹ ردیف: ۴۴۸ اندروید و ۳۳۱ iOS.

| مورد | تعداد | پیشنهاد |
|---|---|---|
| **package یکسان در اندروید و iOS** | ۵۳ جفت | فعلاً فقط اندروید منتقل شود؛ مدل هر دو را می‌پذیرد (بخش ۱.۴) |
| package نامعتبر در iOS | ۳ | فعلاً منتقل نمی‌شوند. هنگام انتقال iOS، یک ردیف با `,ios` دستی اصلاح شود |
| بدون عنوان | ۵ (۱ اندروید، ۴ iOS) | ردیف اندروید در CSV پر شود |
| حذف‌شده از استور | ۸ | منتقل نشود |
| مربوط به CRM (`ApplicationID` = 2) | ۲ | منتقل نشود |
| اپ مدیر (`ir.nscom.lims.admin`، `AppType` = 4) | ۱ | منتقل نشود؛ این نوع در مدل جدید نیست |

در یک پلتفرم، هیچ package تکراری وجود ندارد.

### ۱.۴ اصلاح `customer` پیش از انتقال (انجام شد، 2026-12-19)

در `stage` merge شده است:

- شناسهٔ برنامه ترکیب `(AppPackage, Platform)` است، پس آن ۵۳ جفت ثبت می‌شوند. هر دو بعد از ثبت ثابت‌اند.
- `version-check` پارامتر اجباری `platform` (`Android` یا `Ios`) دارد و cache برای هر پلتفرم جداست.
- الگوی package برای iOS خط تیره را می‌پذیرد. با این الگو، از کل داده فقط ردیف `com.iliaeducation.teacher,ios` رد می‌شود و هنگام انتقال iOS باید در CSV اصلاح شود.

## ۲. شمارهٔ نسخه

**نام نسخه:** شروع از **3.0.0** (تصمیم 2026-12-20)، چون در LimsUpdater تا نسخهٔ 2.8.8 منتشر شده است. `pubspec.yaml` و پیش‌فرض `build_tenant.py` هنوز 1.0.0 هستند و باید در کار Flutter اصلاح شوند.

**`versionCode`:** اندروید آپدیت را با این عدد تشخیص می‌دهد، نه با نام نسخه.

- بزرگ‌ترین شمارهٔ ثبت‌شده در LimsUpdater: **۱۱۰**. مقدار واقعی در کافه‌بازار هم باید چک شود.
- شماره در CI برابر است با `run_number + VERSION_CODE_OFFSET`. آخرین run شمارهٔ ۶ بود و offset تنظیم نشده، پس build بعدی شمارهٔ ۷ می‌گیرد.
- AAB یا APK یکپارچه با شمارهٔ ۷ روی اپ قبلی نصب نمی‌شود.
- **اقدام:** متغیر `VERSION_CODE_OFFSET` در GitHub برابر `1000` شود.

## ۳. گرفتن خروجی

ثبت برنامه در دیتابیس **خروجی نمی‌سازد**؛ فقط برای چک نسخه است. خروجی از پوشهٔ `tenants/<package>/` ساخته می‌شود:

- `tenant_config.json`: نام برنامه، نوع، کد آموزشگاه (`CustomerId`). آدرس پورتال در آن نیست؛ اپ هنگام اجرا از سرور می‌گیرد.
- `icons/mipmap-*/ic_launcher.png`: آیکون در پنج اندازه.

۱۳۸ tenant آماده است: `ir.nscom.lims.student` (عمومی) و ۱۳۷ اپ اختصاصی دانش‌آموزی.

### ۳.۱ روی سیستم خودتان، برای تست

```powershell
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --artifact apk --mode debug --api-base-url https://<studentpanel>
```

فایل در `out/<package>/` ساخته می‌شود. بعد از build، فایل `assets/tenant/tenant_config.json` را به نسخهٔ commit‌شده برگردانید (`Deploy-Local.md`، بخش ۸).

### ۳.۲ نسخهٔ انتشار، با GitHub Actions

1. Actions ← **Build Android** ← **Run workflow**.
2. tenant (یک یا چند package، یا `all`)، نوع خروجی (APK یا AAB) و نسخه را وارد کنید.
3. خروجی در artifactهای همان run است. APKها به تلگرام هم فرستاده می‌شوند.

با push کردن tag مثل `v3.0.0`، خروجی APK و AAB همهٔ tenantها ساخته می‌شود.

## ۴. کارهای لازم پیش از اولین انتشار

- [ ] **Firebase:** secret با نام `FIREBASE_OPTIONS_JSON` در GitHub با محتوای `firebase.local.json` ثبت شود (پروژهٔ درست، 2026-12-26). الان وجود ندارد و build از کد فعلی `dev` بدون آن شکست می‌خورد.
- [~] **کلید امضا:** همان کلید اپ‌های قبلی باشد، وگرنه آپدیت روی اپ نصب‌شده نصب نمی‌شود. برای `ir.nscom.lims.student` یکی است (APK کافه‌بازار، 2026-12-26)؛ یک اپ اختصاصی هم بررسی شود.
- [ ] **`VERSION_CODE_OFFSET`** برابر `1000` شود.
- [x] **بقیهٔ tenantها:** ۱۳۶ پوشه با `tools/apps_migration/new_student_tenants.py` و آیکون واقعی ساخته شد (2026-12-26).
- [x] **اپ‌های بدون آموزشگاه:** مشتری غیرفعال‌اند و منتقل نمی‌شوند.
- [ ] **آدرس پورتال:** `studentpanel` با endpoint آدرس پورتال deploy شود، `API_BASE_URL` در GitHub تعریف شود و `NextPortalUrl` هر مشتری در `customer` پر باشد. اپ مشتری بدون این آدرس باز نمی‌شود.
- [ ] **چک نسخه:** کد آماده است؛ با deploy شدن `studentpanel` و تعریف `API_BASE_URL` فعال می‌شود.

## ۵. تصمیم‌ها

گرفته‌شده (2026-12-20):

- نسخه از 3.0.0 شروع می‌شود.
- برنامه‌های iOS فعلاً منتقل نمی‌شوند.

گرفته‌شده (2026-12-26):

- آیکون‌های نهایی در `out/icon/mipmap-*/<package>.png` هستند؛ هیچ tenantی آیکون تستی ندارد.
- برنامه‌هایی که `CustomerId` ندارند مال مشتری‌های غیرفعال‌اند و منتقل نمی‌شوند (در CSV: `Import=no`، `inactive customer`). اپ‌های عمومی `ir.nscom.lims.*` استثنا هستند و ثبت می‌شوند.
- آدرس پورتال داخل اپ ثابت نیست، چون مشتری‌ها دامنه را عوض می‌کنند.
