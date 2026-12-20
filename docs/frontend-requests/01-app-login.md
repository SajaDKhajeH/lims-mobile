# درخواست تغییر پورتال React: ورود از داخل اپ موبایل

تاریخ: 2026-12-20. گیرنده: توسعه‌دهندهٔ frontend پورتال دانش‌آموز. مبنا: `origin/stage` پورتال (`4040ab4a`).
**پیش‌نیاز:** تغییر `studentpanel` (branch `feat/app-login`) هنوز merge و deploy نشده است. پیش از انتشار، با تیم بک‌اند هماهنگ شود.

## خلاصه

- آدرس‌های ورود اپ از `application-auth/...` به **`mobile-application-auth/...`** تغییر کرده است.
- ورود با OTP برای اپ کامل شده و ارسال مجدد هم دارد. روش آن مثل وب است.
- ورود از مرورگر (`auth/...`) هیچ تغییری ندارد.

«داخل اپ» یعنی `getAppClient()` مقدار برمی‌گرداند. `appClient` همان `{ sourcePlatform, appPackage }` است.

## قرارداد API

همهٔ مسیرها با `POST` و زیر `/api/v1/` هستند.

| مسیر | هدر Authorization | body |
|---|---|---|
| `mobile-application-auth/login` | ندارد | `username`, `password` یا `phoneNumber`، به‌همراه `appClient` |
| `mobile-application-auth/login/credential` | ندارد | `username`, `password`، به‌همراه `appClient` |
| `mobile-application-auth/login/otp` | ندارد | `phoneNumber`، به‌همراه `appClient` |
| `mobile-application-auth/login/confirm-otp` | `Bearer <otpToken>` | `otpCode`، به‌همراه `appClient` |
| `mobile-application-auth/login/resend-otp` | `Bearer <otpToken>` | ندارد |
| `mobile-application-auth/refresh-token?refreshToken=...` | ندارد | ندارد |

- پاسخ‌ها همان شکل پاسخ‌های `auth/...` را دارند. پاسخ `confirm-otp` شامل `branches` هم هست.
- پاسخ `login/otp` مقدارهای `otpToken` و `otpRetryAfter` (ثانیه) را دارد، و پاسخ `resend-otp` مقدار `retryAfter` را.
- `sourcePlatform` یکی از `Android` یا `Ios` است. مقدار نامعتبر پاسخ `400` می‌گیرد و جزئیات در `validationErrors` است.
- refresh token اپ فقط در مسیر اپ پذیرفته می‌شود و refresh token وب فقط در `auth/refresh-token`.

## تغییرات لازم

### `src/features/auth/api.ts`

1. `loginWithCredential`: مسیر اپ به `/mobile-application-auth/login/credential` تغییر کند.
2. `loginWithOtp`: داخل اپ مسیر `/mobile-application-auth/login/otp` صدا زده شود و `...appClient` به body اضافه شود.
3. `confirmOtp`: داخل اپ مسیر `/mobile-application-auth/login/confirm-otp` صدا زده شود و `...appClient` به body اضافه شود. هدر تغییری ندارد (`otpToken`).
4. `resendOtp`: داخل اپ مسیر `/mobile-application-auth/login/resend-otp` صدا زده شود. هدر تغییری ندارد.

### `src/utils/get-app-client.ts`

5. `getRefreshTokenPath`: مسیر اپ به `mobile-application-auth/refresh-token` تغییر کند. توضیح‌های همین فایل هم به‌روز شوند.

### `src/data/queris/login/index.ts` (صفحهٔ ورود قدیمی)

6. `useLogin`: مسیر اپ به `/api/v1/mobile-application-auth/login` تغییر کند.
7. `useConfirmOtp`: داخل اپ مسیر `/api/v1/mobile-application-auth/login/confirm-otp` صدا زده شود، `...appClient` به body اضافه شود و در هدر به‌جای `accessToken`، مقدار `otpToken` پاسخ login فرستاده شود.
   - مسیر وب در همین تابع `/api/v1/auth/confirm-otp` است، ولی مسیر موجود در بک‌اند `/api/v1/auth/login/confirm-otp` است.
   - اگر صفحهٔ ورود قدیمی دیگر استفاده نمی‌شود، موارد ۶ و ۷ لازم نیست.

### `docs/dev-app.md`

8. نام مسیرها به‌روز شود. مورد «Blocked on» دربارهٔ مسیرهای OTP با همین سند پاسخ داده شده است.

## تست پذیرش

- [ ] اپ: ورود با نام کاربری و رمز
- [ ] اپ: ورود با OTP، شامل ارسال مجدد و کد اشتباه
- [ ] اپ: ادامهٔ نشست بعد از منقضی شدن access token
- [ ] مرورگر: همهٔ موارد بالا با مسیرهای `auth/...` مثل قبل کار کند
