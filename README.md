# TV — شاشة الريسبشن وبرنامج العرض

مشروع شاشة عرض منتجات كيان في الريسبشن، وبرنامج إرسال المحتوى من اللاب.

| المجلد | إيه ده |
|---|---|
| `apps/screen` | تطبيق أندرويد للشاشة (كشك، أفقي، RTL، اسم «كيان») |
| `apps/display` | برنامج العرض على ويندوز (ترتيب الملفات، المدد، القوالب، الإرسال) |
| `packages/kayan_tv_protocol` | البروتوكول المشترك: النماذج، الاكتشاف UDP، عميل وسيرفر الشاشة |
| `docs/protocol.md` | عقد الاتصال بين الشاشة وبرنامج العرض وبرنامج المدير |

برنامج المدير نفسه في مستودع `ahmadtefa/Assistant`، وبيستخدم نفس
`docs/protocol.md` (اكتشاف، ربط PIN، `info`/`status`/`call`/`answer`، `/ws`).

## البناء

```bash
# البروتوكول (اختبارات)
cd packages/kayan_tv_protocol && dart pub get && dart test

# الشاشة
cd apps/screen && flutter pub get && flutter build apk --release

# برنامج العرض
cd apps/display && flutter pub get && flutter build windows --release
```

الـCI بيبني الاتنين ويرفع الـAPK والـzip كـartifacts.

## قواعد الشغل

- ممنوع اللمس في `main` أو أي فرع مش بتاع الشغل؛ الشغل على `instinct/tv-…`.
- مفيش merge ولا force push ولا تغيير في إعدادات المستودع.
- مفيش مفاتيح توقيع ولا أسرار في الشجرة.
