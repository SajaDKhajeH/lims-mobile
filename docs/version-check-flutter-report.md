# گزارش: چک نسخه و آپدیت اجباری/اختیاری در Flutter

تاریخ: 2026-12-20 · مبنا: بخش ۶ از [PLAN_VERSION_CHECK.md](../PLAN_VERSION_CHECK.md)

## خلاصه

بخش ۶ (چک نسخه در Flutter) پیاده و روی branch جدید `feat/mobile-application-version-check` در repo فلاتر commit و سپس push شد.

- `flutter analyze` هیچ موردی نداد.
- ۱۰۰ تست Flutter و ۲۶ تست پایتون `build_system` سبز بودند.
- `build_tenant.py --tenants all --validate-only` برای هر دو tenant درست بود.
- به API واقعی وصل نشد: HTTP با `MockClient` و UI با تست ویجت تست شد.
- **هیچ‌چیز روی گوشی تست نشده است.**

## Branch و commitها

branch از `dev` محلی (`54eb6b4`) ساخته شد. `dev` دست نخورد و همچنان یک commit جلوتر از `origin/dev` است.

| commit | محتوا |
|---|---|
| `796b545` | اسناد و `tools/` در یک commit جدا (`CLAUDE.md`، `PLAN_*.md`، `NEXT_SESSION.md`، `TASKLIST.md`، `docs/`، `tools/`) |
| `0089625` | کد |
| `34f58a8` | به‌روزرسانی وضعیت در بخش ۰ پلن (و بخش جدید ۶.۱) و `NEXT_SESSION.md` |

## رفتار اپ

- **زمان چک:** هنگام Splash، هم‌زمان با FCM و با همان سقف ۳ ثانیه درخواست می‌رود، پس Splash طولانی‌تر نمی‌شود. هر خطا یا timeout یعنی اپ مثل قبل باز شود.
- **آپدیت اجباری:** پورتال باز نمی‌شود و صفحهٔ به‌روزرسانی می‌آید. وقتی کاربر به اپ برمی‌گردد دوباره چک می‌شود.
- **آپدیت اختیاری:** پورتال باز می‌شود و بعد دیالوگ «بعداً / به‌روزرسانی» می‌آید. «بعداً» برای همان `latestBuildNumber` ذخیره می‌شود.
- **پرداخت:** اگر اپ با لینک پرداخت باز شده باشد، در آن اجرا نه قفل می‌شود و نه دیالوگ می‌گیرد.
- **لینک به‌روزرسانی:** اول `downloadUrl` (فقط https)، بعد `bazaar://details?id=` و آخر `https://cafebazaar.ir/app/`.
- **build system:** `build_tenant.py` مقدار `APP_BUILD_NUMBER` (همان N پایه، نه versionCode نصب‌شده) و `API_BASE_URL` را در `build` و `run` می‌فرستد. در `build.yml` متغیر `vars.API_BASE_URL` اضافه شد.
- **نسخه:** نسخهٔ شروع در `pubspec.yaml` و پیش‌فرض `build_tenant.py` حالا 3.0.0 است.

## تصمیم‌هایی که در پلن نبود

جزئیات در بخش ۶.۱ پلن هم آمده است.

1. **مقدار `API_BASE_URL`:** ریشهٔ studentpanel است، بدون `/api/v1`. یعنی همان مقدار `VITE_STUDENT_BASE_URL` پورتال. اگر gateway پیشوند مسیر داشته باشد (مثل `https://host/studentpanel`) حفظ می‌شود.
2. **برداشتن قفل اجباری:** فقط با پاسخ سرور برداشته می‌شود. اگر چک دوباره خطا بدهد (مثلاً اینترنت قطع باشد) صفحهٔ اجباری می‌ماند. در شروع سرد اپ همان قاعدهٔ «خطا یعنی باز شدن اپ» (§۱۰) برقرار است.
3. **تشخیص لینک پرداخت:** از روی نتیجهٔ پرداختی است که بعد از Splash در `PaymentLinkService` منتظر مانده. این‌که لینک شروع سرد همیشه پیش از پایان Splash می‌رسد استنباط است و باید روی گوشی دیده شود.
4. **بستن دیالوگ اختیاری:** با Back یا لمس بیرون از دیالوگ، مثل «بعداً» حساب می‌شود. Back در صفحهٔ اجباری از اپ خارج می‌شود.

## کارهای مانده

- [ ] PR و merge به `dev`.
- [ ] تعریف متغیر `API_BASE_URL` در environmentهای `stage` و `production` در GitHub (مقدارها در `.github/CICD.md`). بدون آن، build اپ اختصاصی خطا می‌دهد (از 2026-12-26) و اپ عمومی هیچ‌وقت چک نمی‌کند.
- [ ] تست روی دستگاه طبق مرحلهٔ ۴ بخش ۸ پلن: بدون آپدیت، اختیاری، اجباری، پرش از نسخهٔ اجباری، سرور قطع، با و بدون کافه بازار، بازگشت از پرداخت، APK نوع arm64 split.

تست محلی:

```bash
python build_system/build_tenant.py --tenants <id> --run --mode debug --version-code <N> --api-base-url https://<host>
```

## نکتهٔ محیط

بعد از تغییر `pubspec.yaml`، `flutter analyze` در مرحلهٔ `pub get` گیر کرد، چون proxy محلی (`127.0.0.1:10808`) در دسترس نبود. راه‌حل: `flutter pub get --offline` و بعد `flutter analyze --no-pub` و `flutter test --no-pub`. `pubspec.lock` تغییری نکرد.
