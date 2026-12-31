# درخواست تغییر: آماده شدن پورتال برای اپ iOS

تاریخ: 2026-12-28. گیرنده: توسعه‌دهندهٔ frontend پورتال دانش‌آموز. مبنا: خواندن کد `origin/stage` پورتال. بخش ۱ روی iPhone مجازی (iOS 27) با پورتال stage تأیید شد (2026-12-31)؛ اپ iOS هنوز منتشر نشده.

اپ iOS همان قرارداد اپ Android را دارد: `window.NativeShell.platform` برابر `iOS` است و `applicationId` شناسهٔ iOS اپ است (مثل `ir.nscom.afaqdemo.student.ios`). دو تغییر لازم است.

## ۱. کوکی توکن‌ها تاریخ انقضا داشته باشد (مهم‌تر)

**مشکل:** `authStorage.setTokens` در `src/features/auth/storage/auth-storage.ts` کوکی‌ها را بدون `expires` می‌نویسد. این تابع در تمدید توکن (`src/features/auth/api.ts`) و صفحه‌های ورود جدید استفاده می‌شود. WebView اندروید چنین کوکی‌ای را بعد از بستن اپ نگه می‌دارد، ولی iOS آن را پاک می‌کند. نتیجه: دانش‌آموزی که توکنش یک بار تمدید شده، بعد از بستن اپ باید دوباره وارد شود.

صفحهٔ ورود فعلی (`/login`) و `src/data/instance/index.ts` همین کوکی‌ها را با ۷ و ۳۰ روز می‌نویسند.

**تأیید شد (۲ از ۲ بار):** ورود، بستن اپ، صبر تا منقضی شدن توکن (۱۵ دقیقه)، باز کردن اپ (داشبورد درست می‌آید)، بستن و باز کردن دوباره: صفحهٔ ورود. یعنی دانش‌آموزی که اپ را بعد از چند ساعت باز کند، دفعهٔ بعد باید دوباره وارد شود. وقتی تمدید از راه `src/data/instance/index.ts` انجام شود، مشکلی نیست.

**تغییر:** همان مقدارها در `setTokens`:

```ts
setCookie(ACCESS_TOKEN_KEY, accessToken, { expires: 7 })
setCookie(REFRESH_TOKEN_KEY, refreshToken, { expires: 30 })
```

کوکی `branch_id` هم در `features/branch/storage/branch-storage.ts` و `ProfileDetail.tsx` بدون انقضا نوشته می‌شود و همین تغییر را لازم دارد.

**اثر روی مرورگر:** ورود بعد از بستن مرورگر هم می‌ماند، مثل صفحهٔ ورود فعلی. اگر این برای صفحه‌های ورود جدید خواسته نیست، انقضا فقط داخل اپ (`isNativeApp()`) گذاشته شود.

## ۲. لینک برگشت پرداخت در iPhone

**مشکل:** `getAppPaymentReturn` در `src/utils/native-payment.ts` لینک `lims://<package>/payment?…` می‌سازد. Android با `<package>` اپ درست را پیدا می‌کند. iOS فقط scheme را نگاه می‌کند؛ اگر دو اپ LIMS روی گوشی باشد (مثلاً دو آموزشگاه)، ممکن است اپ اشتباه باز شود و نتیجه را نادیده بگیرد.

**تغییر:** وقتی صفحهٔ رسید در iPhone یا iPad باز است، شناسهٔ اپ خودش scheme باشد:

| دستگاه | لینک |
|---|---|
| Android | `lims://<package>/payment?status=…` (مثل الان) |
| iPhone / iPad | `<package>://payment?status=…` |

- پارامترها تغییری نمی‌کنند و `<package>` با حروف کوچک است.
- تشخیص: `/iPhone|iPad|iPod/` در user agent، یا `Macintosh` همراه `navigator.maxTouchPoints > 1` (iPad خودش را Mac معرفی می‌کند).
- اپ iOS هر دو شکل را قبول می‌کند، پس ترتیب انتشار مهم نیست.

## تست

1. ورود، صبر تا تمدید توکن (پانزده دقیقه) یا پاک کردن `access_token`، و بررسی `Expires` هر دو کوکی در DevTools.
2. باز کردن `/payment-gateway/recipt?App=ir.nscom.afaqdemo.student.ios&IsSuccess=True&TransactionNumber=T-1` با user agent آیفون: لینک باید با `ir.nscom.afaqdemo.student.ios://payment?` شروع شود. با user agent اندروید مثل قبل.
