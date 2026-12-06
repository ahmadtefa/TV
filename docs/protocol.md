# بروتوكول شاشة كيان — الإصدار 1

الشاشة هي **السيرفر**. برنامج العرض على اللاب وبرنامج المدير (مستودع Assistant)
عملاء على نفس الشبكة الداخلية. مفيش إنترنت ومفيش إعداد يدوي.

| الحاجة | القيمة |
|---|---|
| بورت HTTP + WebSocket | `47800` (TCP) |
| بورت الاكتشاف | `47801` (UDP، برودكاست) |
| إصدار البروتوكول | `1` |
| اسم الشاشة الافتراضي | «شاشة السكرتيرة» |
| الترميز | JSON بترميز UTF-8 |

---

## 1. الاكتشاف (UDP)

العميل يبعت على `47801`:

```json
{"kayan": "tv", "v": 1, "type": "discover"}
```

الشاشة ترد عليه **unicast** على نفس البورت اللي بعت منه، وبرضه بتبعت نفس
الرسالة برودكاست كل ثانيتين:

```json
{
  "kayan": "tv",
  "v": 1,
  "type": "announce",
  "device": {
    "id": "3f9a1c2b7d4e5061",
    "name": "شاشة السكرتيرة",
    "role": "screen",
    "protocol": 1,
    "version": "0.1.0",
    "ip": "192.168.1.24",
    "port": 47800,
    "model": "android"
  }
}
```

الجهاز اللي `protocol` بتاعه أعلى من إصدار العميل ما يحاولش يتحكم فيه.

## 2. الربط (مرة واحدة لكل جهاز)

الشاشة بتعرض PIN من 6 أرقام (في الإعدادات المخفية). العميل يبعت:

```
POST /api/v1/pair
{"pin": "123456", "client": "manager", "name": "برنامج المدير"}
```

`client` واحد من: `manager` أو `display`. الرد:

```json
{"token": "manager-1733456789012345", "device": { ... }}
```

كل الطلبات بعد كده بتحتاج `Authorization: Bearer <token>`.
`GET /api/v1/info` و`GET /api/v1/ping` مش محتاجين توكن.

أخطاء الربط: `403` مع `{"error": "PIN غلط"}`، و`401` لأي طلب بتوكن مش معروف.

## 3. الحالة

```
GET /api/v1/status
```

```json
{
  "mode": "both",
  "usbPresent": true,
  "usbFreeBytes": 8210374656,
  "usbTotalBytes": 15931539456,
  "playing": true,
  "paused": false,
  "nowTitle": "جولة في المصنع",
  "nowKind": "video",
  "nextTitle": "صور المنتجات",
  "progress": 0.42,
  "callId": null,
  "revision": 7,
  "ticker": {"enabled": true, "text": "عروض الأسبوع", "speed": 60},
  "error": "",
  "updatedAt": "2026-12-06T00:20:00Z"
}
```

`paused: true` معناها إن الاستدعاء شغال والعرض متوقف مؤقتاً.

## 4. إرسال عرض من برنامج اللاب

الرفع على خطوتين، عشان الفيديو يتبعت كبايتات من غير base64:

**أ) رفع ملف واحد** — الاسم لازم يطابق `file` في المانيفست:

```
POST /api/v1/upload?file=zayt-thora.jpg
Content-Type: application/octet-stream
<بايتات الملف>
```

**ب) تطبيق العرض:**

```
POST /api/v1/apply
```

```json
{
  "playlistId": "pl-20261206-1",
  "revision": 7,
  "mode": "both",
  "layout": {"id": "images_4_video", "imageSlots": 4, "videoSlots": 1, "label": "٤ صور وفيديو"},
  "images": [
    {"file": "zayt-thora.jpg", "kind": "image", "title": "زيت ذرة", "durationMs": 5000, "bytes": 812345}
  ],
  "videos": [
    {"file": "factory.mp4", "kind": "video", "title": "جولة في المصنع", "durationMs": 0, "bytes": 24123456}
  ],
  "ticker": {"enabled": true, "text": "عروض الأسبوع | شكراً لتعاملكم معنا", "speed": 60},
  "schedule": [
    {"id": "s1", "label": "صور المنتجات", "enabled": true, "start": "09:00", "end": "12:00", "mode": "images", "days": ["daily"]}
  ],
  "power": {"enabled": true, "onTime": "08:30", "offTime": "23:00", "days": ["daily"]},
  "sentBy": "أحمد",
  "sentAt": "2026-12-06T00:20:00Z"
}
```

الشاشة بتحط الملفات على الفلاشة، **بتمسح أي ملف مش موجود في المانيفست**،
وبتطبّق الوضع والترتيب والمدد والتعميمات والجداول. الرد:

```json
{"revision": 7, "appliedAt": "...", "savedFiles": ["zayt-thora.jpg"], "deletedFiles": ["old.jpg"], "freeBytes": 8190000000}
```

لو ملف في المانيفست مش موجود على الشاشة وما اترفعش، الرد `500` مع رسالة
عربية بتقول اسم الملف، والعرض القديم بيفضل شغال زي ما هو.

**قوالب العرض (layout):** `images_2`، `images_4`، `images_6`، `video`،
`images_2_video`، `images_4_video`، `images_6_video`. `imageSlots` هو عدد
الصور اللي بتظهر مع بعض، و`videoSlots` صفر أو واحد. لو العميل بعت `mode` بس
من غير `layout`، الشاشة تفهمه: `images` = ٤ صور، `video` = فيديو، `both` =
٤ صور + فيديو.

## 5. الاستدعاء

برنامج المدير:

```
POST /api/v1/call
{"from": "أ. أحمد القليتى", "role": "المدير المسئول", "timeoutSec": 45}
```

```json
{"call": {"id": "1733456790", "from": "أ. أحمد القليتى", "role": "المدير المسئول", "timeoutSec": 45, "answeredBy": ""}}
```

الشاشة بتعرض الدايره الحمرا والصوت، وبتوقف العرض مؤقت. الرد:

```
POST /api/v1/call/{id}/answer    {"by": "secretary"}
POST /api/v1/call/{id}/cancel    {}
```

أي رد بيرجّع العرض لوحده فوراً. لو محدش رد، الشاشة بترجع لوحدها بعد
`timeoutSec` وبتبعت `call.ended` بـ`answeredBy: "timeout"`. طلب استدعاء جديد
وهو فيه استدعاء شغال بيستبدله.

## 6. الأحداث المباشرة (WebSocket)

```
GET /ws   (Upgrade)   Authorization: Bearer <token>   أو   /ws?token=<token>
```

كل رسالة JSON، وفيها `type` وباقي الحقول في نفس المستوى:

```json
{"type": "status", "mode": "both", "nowTitle": "زيت ذرة", "usbPresent": true, "...": "..."}
{"type": "call.ringing", "call": {"id": "1733456790", "from": "أ. أحمد القليتى", "role": "المدير المسئول", "timeoutSec": 45, "answeredBy": ""}}
{"type": "call.ended", "callId": "1733456790", "answeredBy": "secretary"}
{"type": "playlist.applied", "revision": 7, "savedFiles": ["..."], "deletedFiles": ["..."]}
{"type": "usb.changed", "usbPresent": false, "usbFreeBytes": 0, "usbTotalBytes": 0}
```

الشاشة بتبعت `status` كل ثانيتين وكل ما الحالة تتغير. العميل يقدر يبعت
`{"type": "ping"}` والشاشة ترد `{"type": "pong"}`.

## 7. أوامر سريعة

```
POST /api/v1/ticker   {"enabled": true, "text": "عروض الأسبوع", "speed": 60}
POST /api/v1/mode     {"mode": "images"}
```

## 8. البث الحي (مرايا شاشة المدير)

برنامج المدير بيعمل WebRTC peer connection ويبعت الـoffer، والشاشة بترد
الـanswer — مفيش signaling server زيادة، الـWebSocket الموجود هو القناة.

```
POST /api/v1/live/start      (توكن برنامج المدير)
{
  "sessionId": "live-1733456800",
  "kind": "webrtc",
  "title": "شاشة أ. أحمد",
  "from": "أ. أحمد القليتى",
  "offer": {"type": "offer", "sdp": "v=0 ..."}
}
```

الرد `200`:

```json
{"sessionId": "live-1733456800", "accepted": true,
 "answer": {"type": "answer", "sdp": "v=0 ..."}, "error": ""}
```

- الشاشة بتعرض البث **بالصوت** في جزء الفيديو، والصور بتفضل زي ما هي،
  وقالب `layout.id = "live"` هو اللي بيوصف ده.
- العرض العادي بيتوقف مؤقت طول البث، وبيرجع لوحده بعد
  `POST /api/v1/live/stop` أو لو الاتصال قطع.
- `409` لو الـoffer ناقص أو مش قادر يبدأ، ومعاه `error` بالعربي.
- أي توكن غير المدير بياخد `403`.

أحداث: `live.started` (`sessionId`, `title`, `from`) و`live.stopped`.

## 9. الخروج من الكشك

الشاشة مالهاش إعدادات محلية ولا كلمة سر مخزنة على الجهاز. التحكم كله من
برنامج المدير على الشبكة:

```
POST /api/v1/kiosk/exit      Authorization: Bearer <توكن المدير>
{}
```

| الحالة | الرد |
|---|---|
| تم الخروج | `200` `{"exited": true, "error": ""}` |
| الشاشة مش في وضع الكشك | `409` `{"exited": false, "error": "الشاشة مش في وضع الكشك. مفيش حاجة تتعمل."}` |
| التوكن مش توكن مدير (أو مش مربوط) | `401` `{"exited": false, "error": "الجهاز مش مقترن كبرنامج مدير. اربط الشاشة بكود الـPIN من برنامج المدير."}` |

- برنامج المدير بيسأل عن كلمة السر عنده، وبعدها يبعت الأمر.
- الشاشة بتنفذه على طول من غير ما تسأل حد على الجهاز.
- كل رد معاه `error` فيها السبب والحل بالعربي.
- أول ما الشاشة تتفتح ومفيش أي جهاز مربوط، بتعرض كود الربط (6 أرقام) على
  الشاشة نفسها لحد ما يتم ربط أول جهاز.

## 10. الحدود والقواعد

- **مفيش أرقام ولا حسابات على الشاشة.** الشاشة بتعرض صور وفيديو وتعيميمات
  وحالة فقط.
- **العرض مستمر:** لما الفيديو يخلص يدخل اللي بعده، ولو فيه فيديو واحد يعيد
  نفسه، والصور بتلف على طول. مفيش شاشة واقفة على آخر إطار.
- **الفلاشة هي مكان الملفات.** الشاشة بتقرا وتكتب من الفلاشة الراكبة، ولو
  اتشالت بتشتغل على الذاكرة الداخلية وبتقولها في شريط الحالة.
- **بعد الإرسال الشاشة مستقلة:** بتكمل من الفلاشة بعد أي انقطاع كهرباء.
- الحد الأقصى لحجم الملف الواحد: حسب مساحة الفلاشة، والرفع بيتم على stream
  من غير تحميل الملف كله في الذاكرة.
