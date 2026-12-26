# درخواست تغییر پورتال React: ثبت گوشی برای اعلان در اپ موبایل

تاریخ: 2026-12-26. گیرنده: توسعه‌دهندهٔ frontend پورتال دانش‌آموز. مبنا: `stage` پورتال.
**پیش‌نیاز:** ندارد؛ endpoint روی stage موجود است. تا این تغییر منتشر نشود، هیچ گوشی‌ای برای اعلان ثبت نمی‌شود.

## خلاصه

داخل اپ، web push کار نمی‌کند. اپ خودش توکن FCM اندروید را دارد، ولی توکن ورود دانش‌آموز را ندارد. پس پورتال باید توکن FCM را از اپ بگیرد و دستگاه را ثبت کند.
رفتار مرورگر هیچ تغییری ندارد.

## قرارداد

**گرفتن توکن از اپ:**

```ts
const token = await window.flutter_inappwebview.callHandler('push.getToken') // string | null
```

- حداکثر ۱۰ ثانیه طول می‌کشد. `null` یعنی هنوز توکنی نیست (مثلاً گوشی بدون Google Play services).
- اپ بعد از خروج دانش‌آموز (`auth.clearToken`) توکن را عوض می‌کند. پس بعد از هر ورود باید دوباره ثبت شود.

**رویداد `nativepushtoken`:** اپ وقتی توکن جدید دارد آن را روی `window` می‌فرستد. رویداد داده‌ای ندارد؛ توکن را با `push.getToken` بگیرید.

**ثبت دستگاه:** همان `POST /api/v1/notification/devices` که مرورگر استفاده می‌کند:

```json
{ "token": "<FCM token>", "platform": "Android", "deviceName": "<مثل getDeviceName()>", "appVersion": "3.0.0" }
```

`appVersion` از `window.NativeShell.appVersion` می‌آید.

## تغییرات لازم

### `src/features/push-notifications/utils/push-notifications.ts`

1. در ابتدای `initPushNotifications`، پیش از بررسی `isFirebasePushConfigured` و مجوز مرورگر: اگر `isNativeApp()` است، فقط مسیر اپ اجرا شود:
   - توکن با `push.getToken` گرفته شود. اگر `null` بود، کاری نشود؛ رویداد بعداً می‌آید.
   - `registerDevice` با `platform: 'Android'` و `appVersion` صدا زده شود. الان این دو مقدار ثابت‌اند (`'Web'` و `null`).
   - service worker و `onMessage` مرورگر اجرا نشوند. خطا مثل الان فقط log شود.
2. برای `nativepushtoken` یک listener اضافه شود که همین مسیر را دوباره اجرا کند. **فقط وقتی دانش‌آموز وارد شده است**، چون اپ این رویداد را در صفحهٔ ورود (بعد از خروج) هم می‌فرستد.

`Layout.tsx` از قبل `initPushNotifications()` را بعد از ورود صدا می‌زند و تغییری لازم ندارد. مودال مجوز هم از قبل در اپ نشان داده نمی‌شود.

### لازم نیست

- نمایش اعلان وقتی اپ باز است، و باز کردن `callbackUrl` بعد از کلیک: خود اپ انجام می‌دهد.

## اصلاح تنظیمات (مربوط به مرورگر)

مقدار `VITE_FIREBASE_MESSAGING_SENDER_ID` در نسخهٔ منتشرشدهٔ stage با پروژه نمی‌خواند. باید همان عددی باشد که در `VITE_FIREBASE_APP_ID` بین دو `:` اول آمده است (`1:<sender id>:web:...`). بقیهٔ مقدارهایی که بررسی شد (`projectId` و `storageBucket`) درست‌اند.

## تست پذیرش

- [ ] اپ: بعد از ورود، یک درخواست `notification/devices` با `platform: "Android"` فرستاده می‌شود.
- [ ] اپ: خروج و ورود با کاربر دیگر، درخواست جدید با توکن متفاوت می‌فرستد.
- [ ] اپ: در صفحهٔ ورود هیچ درخواست ثبتی فرستاده نمی‌شود.
- [ ] مرورگر: مثل قبل با `platform: "Web"` ثبت می‌شود.
