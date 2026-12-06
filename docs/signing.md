# توقيع نسخة الـrelease

مفتاح التوقيع **مش** في المستودع ولا في أي ملف متسجل. مكانه الـvault، وفيه
مدخلين:

| المدخل | إيه اللي جواه |
|---|---|
| `Kayan TV release signing key` | كلمة سر الـkeystore (الحقل `password`)، والاسم `kayan-tv-release` |
| `Kayan TV keystore (base64)` | ملف الـkeystore نفسه مشفّر ومتحول base64 (الحقل `password`) |

## مواصفات المفتاح

- نوع الملف: PKCS12، الاسم المستعار `kayan`.
- المفتاح: RSA 4096، صلاحية 30 سنة (لحد 2056).
- SHA-256 للشهادة:
  `F9:E3:98:D8:27:06:94:90:02:3F:54:D4:34:62:81:1B:F7:9C:C1:41:F8:0D:D8:08:6C:2B:F0:66:39:08:8A:70`
- اسم الشهادة: `CN=Kayan TV, O=Kayan, L=Cairo, C=EG`.

المفتاح ده لازم يفضل نفسه في كل تحديث للتطبيق: لو ضاع، أي نسخة جديدة مش هتتقبل
كـupdate على الأجهزة المركّبة، ولازم تتحذف وتتركب من جديد.

## خطوات التوقيع

1. هات الـkeystore من الـvault لحظياً (الملف بيتحط في مساحة خاصة، مش بيتسجل):

```bash
tools vault write-file --name "Kayan TV keystore (base64)" --key password
# بيرجّع مسار الملف اللي فيه base64
base64 -d <المسار> > /tmp/kayan-sign/keystore.jks

tools vault write-file --name "Kayan TV release signing key" --key password
# بيرجّع مسار الملف اللي فيه كلمة السر
```

2. نزّل الـAPK من آخر تشغيل ناجح على GitHub Actions (artifact
   `kayan-screen-apk`).

3. اشيل التوقيع القديم (النسخة اللي بتطلع من CI متوقعة بمفتاح الdebug)،
   وظبّط المحاذاة، وبعدين وقّع:

```bash
cd /tmp/kayan-sign
mkdir -p work && cd work && unzip -oq ../app-release.apk
rm -f META-INF/*.SF META-INF/*.RSA META-INF/*.DSA META-INF/MANIFEST.MF
zip -qr ../unsigned.apk . -x 'META-INF/*'
cd ..
zipalign -p -f 4 unsigned.apk aligned.apk
apksigner sign --ks keystore.jks --ks-key-alias kayan \
  --ks-pass file:kspass.txt --key-pass file:kspass.txt \
  --out kayan-screen-release.apk aligned.apk
apksigner verify --print-certs kayan-screen-release.apk
```

4. البصمة اللي تطلع من `verify` لازم تكون نفس البصمة اللي فوق. لو مختلفة،
   الملف اتوقّع بمفتاح تاني — ماتوزعش.

5. امسح الملفات المؤقتة بعد التوقيع:

```bash
shred -u kspass.txt keystore.jks 2>/dev/null; rm -rf work unsigned.apk aligned.apk
```

## ليه مش في CI

توقيع النسخ في GitHub Actions محتاج المفتاح يتحفظ في أسرار المستودع، والمفتاح
مش بيتحفظ في GitHub. عشان كده التوقيع بيتم على جهاز موثوق بعد ما ينزل الـAPK
من التشغيل، وبنفس المفتاح كل مرة.

## حالة التحقق

- النسخة الموقعة دي اتوقعت من بناء الكوميت `3510ce0` على
  `instinct/tv-foundation`، و`apksigner verify` أكد التوقيع بـv2 وv3 ونفس
  البصمة اللي فوق.
- أول مرة تحاول تقرا الـkeystore من الـvault بـ`tools vault write-file`،
  الـvault هيطلب من أحمد إذن استخدام الـsandbox للمدخل ده (مرة واحدة بس).
