# راهنمای اجرای محلی و دیباگ با tenant دلخواه

این راهنما برای اجرای نسخهٔ Android پروژه با تنظیمات یک آموزشگاه یا اپ عمومی است. تمام فرمان‌ها را از **ریشهٔ همین پروژه** اجرا کنید. مثال‌های ترمینال برای PowerShell نوشته شده‌اند.

## ۱. سریع‌ترین روش تعویض tenant

اگر پیش‌نیازها و فایل `firebase.local.json` آماده‌اند، اجرای قبلی را متوقف کنید و یکی از فرمان‌های زیر را اجرا کنید.

**اپ اختصاصی آموزشگاه — dedicated:**

```powershell
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug --api-base-url https://<studentpanel>
```

**اپ عمومی با انتخاب آموزشگاه — public:**

```powershell
python build_system/build_tenant.py --tenants ir.nscom.lims.student --run --mode debug
```

برای tenant دیگری، مقدار بعد از `--tenants` را با نام پوشهٔ همان tenant در `tenants/` عوض کنید. این tenant باید از قبل کانفیگ و آیکون‌های معتبر داشته باشد.

> برای `--run` و `--stage-only` فقط **یک tenant** انتخاب کنید؛ `all` برای این دو حالت قابل استفاده نیست. گزینهٔ `--mode debug` را صریح بنویسید، چون حالت پیش‌فرض اسکریپت `release` است.

اسکریپت پیش از اجرا این کارها را انجام می‌دهد:

1. کانفیگ tenant و فایل تنظیمات مشترک Firebase را اعتبارسنجی می‌کند.
2. کانفیگ runtime، نام اپ، `applicationId`، آیکون‌ها و لوگو را برای tenant انتخاب‌شده آماده می‌کند؛ به این مرحله **staging** می‌گوییم.
3. محیط Gradle و Maven mirror پروژه را تنظیم می‌کند.
4. `flutter run --debug` را با تنظیمات Firebase اجرا می‌کند.

در این روش نیازی به تغییر دستی `build.gradle.kts`، `android/tenant.properties` یا فایل‌های داخل `assets/` ندارید.

## ۲. پیش‌نیازها

- Flutter و Dart مطابق نسخهٔ پروژه، Python 3.10 یا بالاتر، Android SDK و JDK 17 نصب باشند.
- دستورهای `flutter` و `python` در `PATH` در دسترس باشند.
- یک Android Emulator روشن باشد، یا گوشی با USB debugging فعال به سیستم وصل شده باشد.
- برای دیباگ در VS Code، افزونه‌های Flutter و Dart نصب باشند.
- برای کارکرد واقعی FCM، دستگاه باید Google Play services قابل استفاده و اتصال شبکهٔ مناسب داشته باشد.

بررسی محیط و دستگاه‌ها:

```powershell
flutter doctor -v
flutter devices
adb devices
flutter pub get
```

اگر چند دستگاه در دسترس باشند، Flutter ممکن است انتخاب دستگاه را درخواست کند. برای انتخاب صریح با `-d`، روش بخش ۶ را استفاده کنید؛ اسکریپت Python در وضعیت فعلی گزینهٔ `-d` را دریافت نمی‌کند.

## ۳. تنظیم Firebase محلی؛ فقط یک بار

تمام tenantها از یک Firebase Android SDK app و همان پنج مقدار مشترک استفاده می‌کنند. برای تعویض tenant، Firebase App جدیدی در Console ثبت نمی‌شود.

فایل محلی باید در ریشهٔ پروژه و با نام `firebase.local.json` موجود باشد. اگر از قبل وجود دارد، آن را بازنویسی نکنید. برای ایجاد اولیه از الگو:

```powershell
if (-not (Test-Path "firebase.local.json")) {
    Copy-Item "firebase.example.json" "firebase.local.json"
}
```

سپس placeholderها را با مقادیر دقیق پروژهٔ Firebase جایگزین کنید. فایل باید دقیقاً این پنج کلید را با مقادیر رشته‌ای داشته باشد:

```json
{
  "FIREBASE_API_KEY": "<API_KEY>",
  "FIREBASE_APP_ID": "<MOBILESDK_APP_ID>",
  "FIREBASE_MESSAGING_SENDER_ID": "<PROJECT_NUMBER>",
  "FIREBASE_PROJECT_ID": "<PROJECT_ID>",
  "FIREBASE_STORAGE_BUCKET": "<STORAGE_BUCKET>"
}
```

- `FIREBASE_APP_ID` شناسهٔ SDK با قالب `1:<number>:android:<hex>` است؛ **package name نیست**.
- فایل `firebase.local.json` در Git نادیده گرفته می‌شود و نباید commit شود. اطلاعات واقعی را داخل فایل الگو یا کانفیگ tenant ننویسید.
- این تنظیمات هنگام build در APK قرار می‌گیرند؛ خارج‌کردن آن‌ها از سورس به معنی غیرقابل‌استخراج‌بودن از APK نیست.
- محدودیت‌های Android روی API key، از جمله package و گواهی امضا، همچنان باید با اپ هدف سازگار باشند.

برای استفاده از فایل محلی در مسیر دیگری:

```powershell
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --run --mode debug --api-base-url https://<studentpanel> --firebase-config "C:/local-config/firebase.local.json"
```

مسیر بالا فقط یک مثال است؛ مسیر واقعی فایل خودتان را بدهید. فایل سفارشی لزوماً تحت قواعد `.gitignore` این مخزن نیست؛ مراقب ورود آن به Git باشید.

## ۴. شناخت و انتخاب tenant

فهرست tenantهای ثبت‌شده را از پوشه‌های `tenants/` ببینید:

```powershell
Get-ChildItem "tenants" -Directory | Where-Object { $_.Name -notmatch '^[_.]' } | Select-Object -ExpandProperty Name
```

| tenant فعلی | حالت | رفتار شروع |
|---|---|---|
| `ir.nscom.afaqdemo.student` | `dedicated` | گرفتن آدرس پورتال از سرور با `academyCode` همین tenant و بازکردن آن |
| `ir.nscom.lims.student` | `public` | انتخاب آموزشگاه؛ یا بازکردن آموزشگاه ذخیره‌شدهٔ قبلی |

حالت اجرا از `appMode` در `tenants/<tenantId>/tenant_config.json` می‌آید؛ فلگ جداگانه‌ای برای public یا dedicated وجود ندارد. آدرس پورتال اپ اختصاصی در کانفیگ نیست: اپ هنگام شروع آن را از `API_BASE_URL` می‌گیرد. پس `--run` و build اپ اختصاصی به `--api-base-url https://<studentpanel>` (یا متغیر محیطی `API_BASE_URL`) نیاز دارد. برای پورتال محلی، روش بخش ۶ (`DEV_PORTAL_URL`) به آن نیاز ندارد.

اعتبارسنجی tenantها بدون نیاز به تنظیمات Firebase:

```powershell
python build_system/build_tenant.py --tenants all --validate-only
```

برای تعریف tenant کاملاً جدید، ساختار کانفیگ و آیکون‌ها را مطابق [راهنمای build](build_system/README.md) و [schema](tenants/tenant_config.schema.json) آماده کنید؛ صرفاً تغییر نام یک پوشه کافی نیست.

## ۵. دیباگ در VS Code با breakpoint و F5

پیکربندی فعلی `.vscode/launch.json` تنظیمات `firebase.local.json` را به Flutter می‌دهد، اما **خودش tenant را عوض نمی‌کند**. F5 همیشه از آخرین tenant آماده‌شده استفاده می‌کند.

### مرحلهٔ اول: اجرای قبلی را متوقف کنید و tenant را stage کنید

برای مثال، برای اپ اختصاصی:

```powershell
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --stage-only
```

برای اپ عمومی، به‌جای آن اجرا کنید:

```powershell
python build_system/build_tenant.py --tenants ir.nscom.lims.student --stage-only
```

`--stage-only` اپ را اجرا نمی‌کند و تنظیمات Firebase را در فایل‌های staged ذخیره نمی‌کند؛ فایل Firebase باید در اجرای بعدی نیز با `--dart-define-from-file` به Flutter داده شود. این گزینه نیز فایل Firebase معتبر می‌خواهد.

### مرحلهٔ دوم: Maven mirror را برای اجرای مستقیم IDE آماده کنید

مسیر `--run` این کار را خودکار انجام می‌دهد، ولی `--stage-only` به‌تنهایی محیط Gradle اجرای بعدی VS Code را تنظیم نمی‌کند. برای استفاده از همان mirror پروژه، از ریشهٔ پروژه اجرا کنید:

```powershell
New-Item -ItemType Directory -Force "build_system/.gradle-home/init.d" | Out-Null
Copy-Item "build_system/gradle/maven-mirrors.init.gradle.kts" "build_system/.gradle-home/init.d/maven-mirrors.init.gradle.kts"
```

سپس در پیکربندی Flutter داخل `.vscode/launch.json`، تنظیمات زیر را داشته باشید. اگر پیکربندی‌های دیگری دارید، آن‌ها را حفظ کنید و فقط این entry را اضافه یا با entry فعلی ادغام کنید:

```json
{
  "version": "0.2.0",
  "configurations": [
    {
      "name": "student_shell (staged tenant)",
      "request": "launch",
      "type": "dart",
      "program": "lib/main.dart",
      "flutterMode": "debug",
      "env": {
        "GRADLE_USER_HOME": "${workspaceFolder}/build_system/.gradle-home"
      },
      "toolArgs": [
        "--dart-define-from-file=${workspaceFolder}/firebase.local.json"
      ]
    }
  ]
}
```

این نمونه فقط محیط همین اجرای Debug را تنظیم می‌کند و نیازی به تغییر تنظیمات عمومی Gradle سیستم ندارد.

### مرحلهٔ سوم: Debug را شروع کنید

1. دستگاه هدف را از نوار وضعیت VS Code انتخاب کنید.
2. در بخش **Run and Debug** پیکربندی بالا را انتخاب کنید.
3. در فایل Dart موردنظر breakpoint بگذارید.
4. `F5` را بزنید.

برای tenant بعدی: **Stop → stage کردن tenant جدید → F5**. تغییر `applicationId` با Hot Reload یا Hot Restart انجام نمی‌شود.

## ۶. اجرای مستقیم با انتخاب دستگاه یا آرگومان اضافی

در وضعیت فعلی، اسکریپت Python آرگومان‌های دلخواه Flutter مانند `-d` و `--dart-define=DEV_PORTAL_URL=...` را forward نمی‌کند. برای این موارد ابتدا tenant را stage کنید، سپس Flutter را مستقیم اجرا کنید.

نمونهٔ کامل در PowerShell، از ریشهٔ پروژه:

```powershell
python build_system/build_tenant.py --tenants ir.nscom.afaqdemo.student --stage-only

# همان Maven mirror مورد استفادهٔ builder
New-Item -ItemType Directory -Force "build_system/.gradle-home/init.d" | Out-Null
Copy-Item "build_system/gradle/maven-mirrors.init.gradle.kts" "build_system/.gradle-home/init.d/maven-mirrors.init.gradle.kts"
$env:GRADLE_USER_HOME = Join-Path (Get-Location).Path "build_system/.gradle-home"

flutter devices
flutter run --debug -d emulator-5554 --dart-define-from-file=firebase.local.json
```

`emulator-5554` فقط نمونهٔ شناسهٔ دستگاه است؛ شناسهٔ نمایش‌داده‌شده توسط `flutter devices` را استفاده کنید. مقدار محیطی بالا تا پایان همین نشست PowerShell باقی می‌ماند.

### اتصال اپ اختصاصی به پورتال محلی

در Debug می‌توانید بدون تغییر کانفیگ ثبت‌شدهٔ tenant، آدرس پورتال dedicated را override کنید:

```powershell
flutter run --debug -d emulator-5554 --dart-define-from-file=firebase.local.json --dart-define=DEV_PORTAL_URL=https://10.0.2.2:5173/
```

این فرمان را پس از staging و آماده‌کردن محیط Gradle مطابق بالا اجرا کنید.

- آدرس باید `https` باشد؛ پورت `5173` نمونه است و سرور پورتال باید واقعاً روی آن در دسترس باشد.
- در Android Emulator استاندارد، `10.0.2.2` آدرس میزبان است؛ روی گوشی واقعی از IP قابل‌دسترسی کامپیوتر در شبکه استفاده کنید و تنظیمات bind و firewall را بررسی کنید.
- `localhost` روی گوشی یا شبیه‌ساز، خود همان دستگاه است، نه کامپیوتر توسعه.
- `DEV_PORTAL_URL` فقط در Debug و برای tenant اختصاصی اثر دارد؛ در public، profile و release اعمال نمی‌شود.
- پذیرش گواهی نامعتبر توسعه فقط در Debug و برای میزبان‌های خصوصی یا loopback مجاز است؛ بررسی گواهی دامنه‌های عمومی غیرفعال نمی‌شود.

در VS Code نیز می‌توانید آرگومان زیر را به `toolArgs` پیکربندی بخش قبل اضافه کنید، سپس Debug را از نو شروع کنید:

```json
"--dart-define=DEV_PORTAL_URL=https://10.0.2.2:5173/"
```

## ۷. نکات تعویض tenant و عیب‌یابی

| نشانه | بررسی یا راه‌حل |
|---|---|
| با F5 همان اپ قبلی اجرا می‌شود | اجرای قبلی را متوقف کنید، tenant جدید را با `--stage-only` آماده کنید و دوباره F5 بزنید. |
| نام اپ، آیکون یا package تغییر نمی‌کند | فقط عوض‌کردن asset یا Hot Reload کافی نیست؛ staging و اجرای مجدد build لازم است. |
| خطای نبودن تنظیمات Firebase | وجود فایل محلی و پنج مقدار واقعی را بررسی کنید؛ در اجرای مستقیم یا IDE، `--dart-define-from-file` باید وجود داشته باشد. |
| فایل Firebase هنگام stage معتبر است، ولی اجرای بعدی خطا دارد | اعتبارسنجی stage تنظیمات را به اجرای مستقل بعدی منتقل نمی‌کند؛ مسیر فایل را به Flutter یا `toolArgs` هم بدهید. |
| خطای دانلود وابستگی‌های Android | روش builder را استفاده کنید، یا در اجرای مستقیم/IDE مطمئن شوید `GRADLE_USER_HOME` و فایل mirror مطابق بالا تنظیم شده‌اند. |
| اپ اختصاصی صفحهٔ «دسترسی به سرور ممکن نیست» نشان می‌دهد | اپ آدرس پورتال را نگرفته است: مقدار `API_BASE_URL` در build، دسترسی گوشی به آن و پیام `PortalResolver` در لاگ را بررسی کنید. |
| اپ عمومی مستقیم وارد یک آموزشگاه می‌شود | آموزشگاه قبلی ذخیره شده است؛ از گزینهٔ «تغییر آموزشگاه» استفاده کنید. |
| اپ اختصاصی به پورتال محلی وصل نمی‌شود | مقدار `DEV_PORTAL_URL`، HTTPS، آدرس میزبان، پورت، bind سرور و firewall را بررسی کنید. |
| خطای دریافت توکن FCM | علت خطا در لاگ `PushService` ثبت می‌شود؛ شبکه، GMS و محدودیت API key را بررسی کنید. موفقیت build به معنی موفقیت FCM نیست. |

اگر واقعاً لازم است داده‌های اپ عمومی را پاک کنید، فرمان زیر فقط داده‌های همین package را حذف می‌کند؛ **نشست ورود، تنظیمات ذخیره‌شده و سایر داده‌های محلی آن اپ نیز پاک می‌شوند**:

```powershell
adb shell pm clear ir.nscom.lims.student
```

اپ‌هایی با `applicationId` متفاوت می‌توانند کنار هم نصب شوند و داده‌های مستقل دارند. با این حال staging در همین working directory مشترک است؛ هم‌زمان برای دو tenant متفاوت build یا staging اجرا نکنید.

در اجرای تعاملی `flutter run`، معمولاً `r` برای Hot Reload، `R` برای Hot Restart و `q` برای پایان اجراست. تعویض tenant، تغییر تنظیمات Gradle یا تغییر defineها نیازمند توقف و اجرای دوباره است. `flutter clean` برای هر بار تعویض tenant لازم نیست؛ آن را فقط برای رفع مشکل احتمالی خروجی build در نظر بگیرید و پس از آن `flutter pub get` را اجرا کنید.

## ۸. قبل از commit کردن تغییرات توسعه

staging فایل tracked زیر را بازنویسی می‌کند:

```text
assets/tenant/tenant_config.json
```

ابتدا تفاوت آن را ببینید:

```powershell
git diff -- assets/tenant/tenant_config.json
git status --short
```

اگر تغییر این فایل فقط خروجی staging است و تغییر عمدیِ ذخیره‌نشده‌ای در آن ندارید، آن را به نسخهٔ commit‌شده برگردانید:

```powershell
git restore -- assets/tenant/tenant_config.json
```

این فرمان تغییرات محلی همین فایل را حذف می‌کند؛ بدون بررسی قبلی اجرا نکنید. برای اجرای مجدد tenant دلخواه پس از restore، دوباره آن tenant را stage کنید. فایل‌های تولیدشدهٔ Android و برندینگ ignored هستند و فایل `firebase.local.json` نیز نباید وارد commit شود.

## مراجع

- [جزئیات build و تنظیمات مشترک Firebase](build_system/README.md)
- [اسکریپت انتخاب، staging و اجرای tenant](build_system/build_tenant.py)
- [ساختار کانفیگ tenant](tenants/tenant_config.schema.json)
- [تنظیمات فعلی Debug در VS Code](.vscode/launch.json)
- [قواعد override پورتال محلی](lib/core/dev/dev_overrides.dart)
