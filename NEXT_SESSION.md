# وضعیت و پرامپت session بعدی

تاریخ: 2026-12-26. بعد از هر مرحله، همین فایل به‌روز شود. جزئیات طراحی در `CLAUDE.md` و فایل‌های `PLAN_*.md` است.

## وضعیت

| کار | وضعیت |
|---|---|
| چک نسخه و آپدیت اجباری | در `dev` است. `customer` و `studentpanel` در `stage` merge و روی محیط stage deploy شده‌اند؛ روی production نه |
| ۱۳۸ tenant دانش‌آموزی اندروید | در `dev` است |
| آدرس پورتال از سرور | فلاتر در `dev` است. **`studentpanel` منتظر merge و deploy:** `feat/mobile-application-portal-url` (`c6ed115`). تا آن موقع اپ اختصاصی باز نمی‌شود |
| اصلاح جابه‌جایی آدرس‌ها در `studentpanel` | **منتظر merge:** `fix/customer-portal-url-upsert` (`b4f01b1`). رکوردهای قدیمی اشتباه را درست نمی‌کند |
| نوتیفیکیشن | فلاتر در `dev` است. **منتظر پورتال:** `docs/frontend-requests/02-push-notifications.md` |
| ورود از داخل اپ | منتظر پورتال: `docs/frontend-requests/01-app-login.md` |
| ثبت برنامه‌ها در `customer` | شروع نشده؛ CSV آماده است (۳۷۰ ردیف `yes`) |

روی emulator با سرور واقعی stage تست شد (2026-12-26): گرفتن توکن FCM، پاسخ چک نسخه، و صفحهٔ «دسترسی به سرور ممکن نیست» وقتی آدرس پورتال جواب نمی‌دهد. روی گوشی واقعی چیزی تست نشده است.

## کارهای کاربر

- [ ] پیگیری merge و deploy دو branch `studentpanel`.
- [ ] secret با نام `FIREBASE_OPTIONS_JSON` در GitHub، با محتوای `firebase.local.json`. بدون آن همهٔ buildهای CI شکست می‌خورند.
- [ ] فرستادن درخواست‌های `docs/frontend-requests/` برای توسعه‌دهندهٔ پورتال.
- [ ] سؤال‌های آقای غفار (مسئول Messaging و `customer`):
  1. ثبت دوبارهٔ یک توکن با کاربر یا مشتری دیگر، صاحب آن را عوض کند.
  2. پیام اندروید هم `notification` داشته باشد و هم `data.callbackUrl`؛ کانال `lims_updates` باشد یا فرستاده نشود.
  3. `callbackUrl` آدرس `https` پورتال همان مشتری باشد.
  4. آیا production هم از همین پروژهٔ Firebase استفاده می‌کند؟
- [ ] آدرس سرویس `customer` و `UserId` برای ثبت برنامه‌ها.

## کار بعدی

**الف. بعد از deploy شدن `studentpanel` روی stage:** `GET https://api.novin-stage.com/student/api/v1/mobile-application/portal-url?customerId=1327` بررسی شود و اپ afaqdemo تست شود:

- آدرس پورتال: شروع عادی، تغییر آدرس در `customer` و «تلاش مجدد» (این مسیر تست خودکار ندارد)، اجرای اول بدون اینترنت، سرور قطع با آدرس ذخیره‌شده.
- چک نسخه: بدون آپدیت، اختیاری، اجباری، پرش از نسخهٔ اجباری، بازگشت از پرداخت.
- نوتیفیکیشن (بعد از تغییر پورتال): ثبت دستگاه، پیام با اپ باز و بسته، کلیک، خروج و ورود با کاربر دیگر.

**ب. ثبت برنامه‌ها در `customer`** (بخش ۱ از `PLAN_APPS_MIGRATION_AND_BUILD.md`): اول فقط `Import-MobileApplications.ps1 -WhatIf`؛ ثبت واقعی بعد از تأیید کاربر. CSV دوباره ساخته نشود.

**ج. بدون وابستگی به دیگران** (`TASKLIST.md`): دانلود فایل در WebView (بخش ۷)، نوار وضعیت و موارد UI، پاک‌سازی دادهٔ Xamarin.

**پیش از انتشار:** `NextPortalUrl` هر مشتری در `customer` پر باشد، deploy روی production، کلید امضای اپ‌های قبلی، `VERSION_CODE_OFFSET=1000`. تا آن موقع tag نوع `v*` زده نشود؛ برای هر ۱۳۸ tenant خروجی می‌سازد.

## پرامپت

```text
فایل NEXT_SESSION.md و CLAUDE.md در frontend/student-panel/mobile-student-flutter را بخوان و کار اپ موبایل دانش‌آموز را ادامه بده.
اول وضعیت واقعی را بررسی کن (git هر دو repo فلاتر و studentpanel، merge شدن branchهای studentpanel در origin/stage، و جواب portal-url روی stage) و اگر با سند فرق داشت سند را اصلاح کن.
- اگر studentpanel روی stage deploy شده بود، کار «الف» را انجام بده.
- اگر نه، کار «ج» را از TASKLIST.md شروع کن: اول بگو کدام مورد و چرا، بعد انجام بده.
برای کار جدید در فلاتر یک branch از dev بساز. push و هر تغییر در سرویس‌های بک‌اند فقط با تأیید من. پورتال React را تغییر نده.
```
