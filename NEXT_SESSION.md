# پرامپت‌های session بعدی

تاریخ: 2026-12-20. هر پرامپت را در یک session جدید وارد کنید. ترتیب پیشنهادی ۱ تا ۴ است؛ مرحله‌های ۱ و ۲ به هم وابسته نیستند.
بعد از تمام شدن هر مرحله، همین فایل و بخش ۰ از `PLAN_VERSION_CHECK.md` به‌روز شود.

| مرحله | پیش‌نیاز | وضعیت |
|---|---|---|
| ۱. endpoint در `studentpanel` | ندارد | انجام و push شد؛ merge و deploy مانده |
| ۲. چک نسخه در Flutter | ندارد | انجام و commit شد (push نشده)؛ تست روی دستگاه مانده |
| ۳. ثبت برنامه‌ها در `customer` | اصلاح CSV و deploy شدن `customer` | شروع نشده |
| ۴. ساخت پوشهٔ tenantها | بهتر است بعد از ۲ | شروع نشده (**مرحلهٔ بعدی**، اگر ۳ منتظر CSV است) |

## ۱. `studentpanel` (انجام شد)

endpoint روی branch `feat/mobile-application-version-check` سرویس `services/studentpanel` push شده است (`60029af`). فرض می‌کنیم بدون تغییر merge می‌شود.

- هر کار بعدی در `studentpanel` از همین branch ادامه پیدا کند، نه از `stage`، مگر این‌که commitهایش در `origin/stage` باشند.
- کار مانده با توسعه‌دهنده: merge و deploy روی stage. پیش‌نیازش یعنی `customer` روی stage deploy شده است (2026-12-20).
- آدرس عمومی `studentpanel` برای `API_BASE_URL` لازم است؛ فقط برای build واقعی، نه برای نوشتن کد مرحلهٔ ۲.

## ۲. Flutter (انجام شد)

branch `feat/mobile-application-version-check` در repo فلاتر از `dev` محلی ساخته شد (`dev` دست نخورده و یک commit جلوتر از `origin/dev` است). commitها: `796b545` (اسناد و `tools/`) و `0089625` (کد). **push نشده.** جزئیات: §۰ و §۶.۱ پلن.

- کارهای فلاتر از همین branch ادامه پیدا کنند تا merge شود.
- مانده با توسعه‌دهنده: push و merge به `dev`؛ متغیر مخزن `API_BASE_URL` در GitHub (ریشهٔ عمومی studentpanel، بدون `/api/v1`) بعد از deploy آن؛ تست روی دستگاه (§۸ مرحلهٔ ۴ پلن): بدون آپدیت، اختیاری، اجباری، پرش از نسخهٔ اجباری، سرور قطع، با و بدون کافه بازار، بازگشت از پرداخت، APK نوع arm64 split.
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

## ۴. ساخت پوشهٔ tenantها

```text
بخش‌های ۳ تا ۵ از PLAN_APPS_MIGRATION_AND_BUILD.md و فایل build_system/README.md در frontend/student-panel/mobile-student-flutter را بخوان. یک اسکریپت بنویس که برای برنامه‌های دانش‌آموزی اندروید (Type=Student، Platform=Android، Import=yes) از CSV پوشهٔ tenants/<package>/ بسازد.
- tenantهای موجود را تغییر نده.
- آیکون: <یکی را نگه دارید: «از فایل‌های tenants/ir.nscom.lims.student/icons/ استفاده کن و فقط برای بقیه آیکون تستی بگذار» یا «فعلاً برای همه آیکون تستی بگذار»>
- هر آیکون باید از PNG به پنج اندازهٔ icons/mipmap-*/ic_launcher.png تبدیل شود. آیکون تستی = آیکون ir.nscom.lims.student. فایلی که ۵۱۲×۵۱۲ نیست را استفاده نکن و در همان فهرست آیکون تستی بیاور.
- فهرست tenantهایی که آیکون تستی دارند را جدا ذخیره کن؛ این‌ها نباید منتشر شوند.
- برای ۲۳ برنامه‌ای که آموزشگاه ندارند پوشه نساز و فهرستشان را بده.
- پیش از خواندن هر مقدار از دیتابیس مرکزی (آدرس پورتال، کد آموزشگاه) و نوشتن آن در tenant_config.json از من تأیید بگیر.
- در پایان build_tenant.py --validate-only برای همهٔ tenantها باید سبز باشد. push نکن.
```
