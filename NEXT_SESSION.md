# پرامپت‌های session بعدی

تاریخ: 2026-12-26. هر پرامپت را در یک session جدید وارد کنید.
بعد از تمام شدن هر مرحله، همین فایل و بخش ۰ از `PLAN_VERSION_CHECK.md` به‌روز شود.

| مرحله | پیش‌نیاز | وضعیت |
|---|---|---|
| ۱. endpoint چک نسخه در `studentpanel` | ندارد | در `stage` merge شد (`da1e85d`)؛ deploy تأیید نشده |
| ۲. چک نسخه در Flutter | ندارد | انجام و push شد؛ PR، merge به `dev` و تست روی دستگاه مانده |
| ۳. ثبت برنامه‌ها در `customer` | آدرس سرویس `customer` و `UserId` | CSV آماده است (۳۷۰ ردیف `yes`)؛ شروع نشده (**مرحلهٔ بعدی**) |
| ۴. ساخت پوشهٔ tenantها | ۵ | انجام شد: ۱۳۶ tenant جدید، در مجموع ۱۳۸ |
| ۵. آدرس پورتال از سرور | ندارد | انجام شد: branch `feat/mobile-application-portal-url` در `studentpanel` (از `stage`) و Flutter (روی `feat/mobile-application-version-check`)؛ push، merge، deploy و تست روی دستگاه مانده |

## ۱. `studentpanel` (انجام شد)

endpoint در `stage` سرویس `services/studentpanel` merge شده است (`da1e85d`، بررسی 2026-12-26). کار بعدی از `stage` ادامه پیدا کند.

- کار مانده با توسعه‌دهنده: deploy روی stage. پیش‌نیازش یعنی `customer` روی stage deploy شده است (2026-12-20).
- آدرس عمومی `studentpanel` برای `API_BASE_URL` لازم است؛ فقط برای build واقعی، نه برای نوشتن کد مرحلهٔ ۲.

## ۲. Flutter (انجام شد)

branch `feat/mobile-application-version-check` در repo فلاتر از `dev` محلی ساخته شد (`dev` دست نخورده و یک commit جلوتر از `origin/dev` است). commitها: `796b545` (اسناد و `tools/`) و `0089625` (کد). push شده است. جزئیات: §۰ و §۶.۱ پلن.

- کارهای فلاتر از همین branch ادامه پیدا کنند تا merge شود.
- مانده با توسعه‌دهنده: PR و merge به `dev`؛ متغیر `API_BASE_URL` در environmentهای GitHub (`.github/CICD.md`) (ریشهٔ عمومی studentpanel، بدون `/api/v1`) بعد از deploy آن؛ تست روی دستگاه (§۸ مرحلهٔ ۴ پلن): بدون آپدیت، اختیاری، اجباری، پرش از نسخهٔ اجباری، سرور قطع، با و بدون کافه بازار، بازگشت از پرداخت، APK نوع arm64 split.
- برای تست محلی: `python build_system/build_tenant.py --tenants <id> --run --mode debug --version-code <N> --api-base-url https://<host>`.

پرامپت اجرا‌شده (برای سابقه):

```text
فایل PLAN_VERSION_CHECK.md در frontend/student-panel/mobile-student-flutter را بخوان (بخش‌های ۰، ۲، ۳، ۶ و ۸) و بخش ۶ یعنی چک نسخه و آپدیت اجباری/اختیاری را پیاده کن.
- یک branch جدید به نام feat/mobile-application-version-check از dev محلی بساز (dev یک commit از origin/dev جلوتر است؛ آن را نگه دار). اول CLAUDE.md، فایل‌های PLAN_*.md، NEXT_SESSION.md، TASKLIST.md، docs/ و tools/ را در یک commit جدا ثبت کن.
- endpoint سرویس studentpanel آماده است و فرض کن merge شده. قرارداد قطعی در بخش ۳.۱ پلن است. اگر لازم شد کد سرور را ببینی، در services/studentpanel روی branch به نام feat/mobile-application-version-check بخوان، نه stage؛ branch آن repo را عوض نکن.
- نسخهٔ شروع 3.0.0 است: pubspec.yaml و پیش‌فرض نسخه در build_system/build_tenant.py را هم از 1.0.0 به 3.0.0 تغییر بده.
- به API واقعی وصل نشو؛ با MockClient تست بنویس.
- در پایان flutter analyze، flutter test و تست‌های پایتون build_system باید سبز باشند.
- به سرویس‌های بک‌اند دست نزن. commit کن ولی push نکن. بعد وضعیت را در PLAN_VERSION_CHECK.md و NEXT_SESSION.md به‌روز کن.
```

## ۳. ثبت برنامه‌ها در `customer`

پیش از این مرحله: ردیف `fix` در CSV اصلاح شود و آخرین `stage` سرویس `customer` روی محیط مقصد deploy شده باشد. دو مقدار داخل `< >` را پر کنید.

```text
بخش ۱ از PLAN_APPS_MIGRATION_AND_BUILD.md در frontend/student-panel/mobile-student-flutter را بخوان. CSV را اصلاح کرده‌ام: out/apps_migration/mobile-applications.csv
- آدرس سرویس customer: <آدرس>  و UserId ثبت‌کننده: <شناسه>
- اول tools/apps_migration/Import-MobileApplications.ps1 را فقط با -WhatIf اجرا کن و خلاصه را نشان بده.
- ثبت واقعی را فقط بعد از تأیید من انجام بده. فایل CSV را دوباره نساز.
```

## ۴. ساخت پوشهٔ tenantها (انجام شد، 2026-12-26)

`tools/apps_migration/new_student_tenants.py` از CSV و آیکون‌های `out/icon` ۱۳۶ پوشه ساخت. هر tenant با CSV و آیکونش تطبیق داده شد.
اجرای دوباره tenantهای موجود را تغییر نمی‌دهد. همهٔ آیکون‌ها واقعی‌اند.

## ۵. آدرس پورتال از سرور (انجام شد، 2026-12-26)

تصمیم کاربر: آدرس پورتال داخل اپ ثابت نباشد، چون مشتری‌ها دامنه را عوض می‌کنند.

- `studentpanel`: `GET api/v1/mobile-application/portal-url?customerId=`، عمومی. آدرس را مستقیم از `customer` می‌خواند. `data: null` یعنی مشتری پورتال Next ندارد.
- Flutter: `lib/core/portal/`. رفتار در `CLAUDE.md` آمده است.
- ترتیب انتشار: اول deploy شدن `studentpanel`، بعد تعریف `API_BASE_URL` در GitHub، بعد انتشار اپ. بدون این متغیر، build اپ اختصاصی خطا می‌دهد (از جمله build پیش‌فرض CI برای afaqdemo).
- آدرس‌ها (بررسی 2026-12-26): stage برابر `https://api.novin-stage.com/student` و production برابر `https://api.novin-system.com/student`. چک نسخه فقط روی stage جواب می‌دهد؛ `portal-url` هنوز روی هیچ‌کدام deploy نشده است.
- پیش از انتشار هر اپ، `NextPortalUrl` آن مشتری در `customer` باید پر باشد؛ وگرنه اپ باز نمی‌شود.
- تست روی دستگاه: شروع عادی، تغییر آدرس در `customer` و شروع دوباره، اجرای اول بدون اینترنت، سرور قطع با آدرس ذخیره‌شده، «تلاش مجدد» روی دامنهٔ از کار افتاده.
