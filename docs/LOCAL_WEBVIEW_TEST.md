# تست رفتار WebView روی emulator بدون پورتال و سرور

برای چیزهایی که به ورود واقعی نیاز ندارند (آپلود، دانلود، ضبط صدا، پرداخت، باز شدن لینک). اپ به‌جای پورتال، یک صفحهٔ آزمایشی محلی را باز می‌کند که کد پورتال را تقلید می‌کند. دو ایراد دوربین در 2026-12-26 همین‌طور پیدا شد.

## مراحل

1. **کد واقعی پورتال را بخوانید** و همان فراخوانی‌ها را در صفحهٔ آزمایشی تکرار کنید. نسخهٔ محلی پورتال عقب است؛ از `git grep ... origin/stage -- src` استفاده کنید. چت بستهٔ جداست: `node_modules/chat/dist`.
2. **emulator موقت** بسازید و بعد از کار حذف کنید: `avdmanager create avd -n tmp_x -k "system-images;android-35;google_apis_playstore;x86_64" -d pixel_7` و اجرا با `-no-snapshot -no-window -no-audio -port 5582`. به `pixel_7_-_api_36` دست نزنید: اپ قدیمی خود کاربر با حساب واردشده روی آن است.
3. **سرور https محلی** روی پورت 8443 با گواهی self-signed (SAN برابر `IP:10.0.2.2`). اپ debug این گواهی را فقط برای آدرس‌های خصوصی قبول می‌کند. صفحه نتیجهٔ هر مرحله را با `fetch('/log')` به سرور بفرستد تا بدون screenshot دیده شود.
4. **build:** `build_tenant.py --tenants ir.nscom.afaqdemo.student --stage-only --api-base-url https://example.invalid` و بعد
   `flutter build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=DEV_PORTAL_URL=https://10.0.2.2:8443/`. فقط اپ اختصاصی و فقط debug.
5. **پایان کار:** سرور و emulator خودتان را ببندید، AVD و فایل‌های موقت را حذف کنید و `git checkout -- assets/tenant/tenant_config.json` را اجرا کنید.

## دام‌ها

- در Git Bash برای `adb` متغیر `MSYS_NO_PATHCONV=1` لازم است. برای چاپ متن فارسی با Python، `PYTHONIOENCODING=utf-8`.
- سرور باید HTTP/1.1 باشد؛ با HTTP/1.0 درخواست‌ها خطای ساختگی می‌دهند.
- پیش از شروع `pm grant <app> android.permission.POST_NOTIFICATIONS` بزنید. پنجرهٔ باز مجوز بعد از `force-stop` می‌ماند و جلوی اجرای دوباره را می‌گیرد.
- `pm clear` مجوزها را هم پاک می‌کند؛ برای تست «بار اول» مناسب است.
- برای پیدا کردن دکمه‌های اندروید از `uiautomator dump` استفاده کنید. متن `Don’t allow` آپاستروف خمیده دارد.
- کلیک باید با `input tap` باشد. کلیک با JavaScript برای WebView کلیک کاربر حساب نمی‌شود.
- `isAllowedHost` پورت را نگاه نمی‌کند، پس هر آدرس `10.0.2.2` برای اپ «پورتال» است. سایت بیرونی (درگاه، کلاس) را روی `http://localhost:8081` بگذارید و `adb reverse tcp:8081 tcp:8081` بزنید.
- Chrome برای گواهی self-signed: `am set-debug-app --persistent com.android.chrome` و نوشتن `chrome --disable-fre --ignore-certificate-errors` در `/data/local/tmp/chrome-command-line`.
- کد پورتال را بازنویسی نکنید: فایل‌های `src/utils/*.ts` را با `git show origin/stage:...` بگیرید و با `esbuild` پورتال bundle کنید.
- پاک شدن اپ از حافظه: Home و بعد `am kill <app>`. دستور `force-stop` حالت دیگری است و Activity را برنمی‌گرداند.
- `&` در `am start -d` باید داخل کوتیشن تکی باشد، بدون `\`. لینک خراب بی‌صدا نادیده گرفته می‌شود و مثل ایراد اپ به نظر می‌رسد.
- WebView کوکی را فقط هر حدود ۳۰ ثانیه، یا بعد از بار شدن صفحه، روی دیسک می‌نویسد. `force-stop` بلافاصله بعد از تغییر کوکی، آن را از بین می‌برد.
- با جواب ساختگی نتیجه را زود قطعی نکنید: درخواست بدون توکن باید `401` بگیرد، وگرنه پورتال به صفحهٔ ورود نمی‌رود و مثل ایراد به نظر می‌رسد.
- `adb install` را بلافاصله بعد از روشن شدن emulator چک کنید؛ ممکن است شکست بخورد.
- برای تست Back، صفحه‌ها را با `input tap` باز کنید. Chromium صفحه‌ای را که بدون لمس واقعی باز شده با Back رد می‌کند و مثل ایراد به نظر می‌رسد.
- image سیستم Android 9 و 14 (`android-28` و `android-34`، `google_apis`، با root) نصب است. اگر `dl.google.com` خطای ۴۰۴ داد، `sdkmanager` بسته‌های جدید را نمی‌بیند؛ همان فایل‌ها با checksum در `https://redirector.gvt1.com/edgedl/android/repository/sys-img/` هست.
- Android 9 را با `-gpu host` اجرا کنید. با `swiftshader_indirect` بخش‌هایی از WebView سیاه می‌شود که ایراد اپ نیست.
- WebView کارخانه‌ای Android 9 نسخهٔ 69 است و اپ صفحهٔ «مرورگر گوشی قدیمی است» را نشان می‌دهد. برای تست بقیهٔ اپ، `minimumVersion` را فقط در build موقت پایین بیاورید.
- دوربین Android 14 در emulator موقع پایان ضبط ویدئو crash می‌کند (`VideoModule.saveVideo`)؛ ایراد اپ نیست.
- `avdmanager` پوشهٔ `cmdline-tools/7.0` پروفایل `pixel_7` ندارد؛ از `12.0` استفاده کنید.
