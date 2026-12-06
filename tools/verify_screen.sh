#!/usr/bin/env bash
# تحقق سريع من شاشة كيان من على الشبكة، من غير ما تلمس الجهاز.
#
# بيغطي الجزء اللي بيتحقق منه بالبروتوكول: الاكتشاف، الربط، الحالة، رفع عرض
# وتطبيقه، الاستدعاء، صلاحيات البث الحي، وردود الخروج من الكشك. الحاجات اللي
# محتاجة عين على الشاشة (الصوت، التأخير، الفلاشة) في docs/verify-on-device.md.
#
# الاستخدام:
#   ./verify_screen.sh --ip 192.168.1.24 --pin 123456
#   ./verify_screen.sh --ip 192.168.1.24 --pin 123456 --exit-kiosk
#
# --exit-kiosk بيخرج الشاشة من الكشك فعلاً. من غيره السكربت بيتحقق بس إن
# التوكن الغلط بياخد 401 ومايلمسش وضع الشاشة.

set -uo pipefail

IP=""
PIN=""
PORT=47800
DO_EXIT=0
FAILED=0
PASSED=0

while [ $# -gt 0 ]; do
  case "$1" in
    --ip) IP="${2:-}"; shift 2 ;;
    --pin) PIN="${2:-}"; shift 2 ;;
    --port) PORT="${2:-}"; shift 2 ;;
    --exit-kiosk) DO_EXIT=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "خيار مش معروف: $1"; exit 2 ;;
  esac
done

if [ -z "$IP" ] || [ -z "$PIN" ]; then
  echo "محتاج --ip و --pin. شوف --help."
  exit 2
fi

BASE="http://$IP:$PORT"

pass() { PASSED=$((PASSED + 1)); printf '  نجح: %s\n' "$1"; }
fail() { FAILED=$((FAILED + 1)); printf '  فشل: %s — %s\n' "$1" "${2:-}"; }
say()  { printf '\n%s\n' "$1"; }

# req METHOD PATH TOKEN [BODY] -> يطبع "STATUS<TAB>BODY"
req() {
  local method="$1" path="$2" token="${3:-}" body="${4:-}"
  local args=(-s -o /tmp/kayan_verify_body -w '%{http_code}' -X "$method" "$BASE$path")
  [ -n "$token" ] && args+=(-H "Authorization: Bearer $token")
  [ -n "$body" ] && args+=(-H 'Content-Type: application/json' -d "$body")
  local status
  status="$(curl "${args[@]}" 2>/dev/null)"
  printf '%s\t%s' "$status" "$(cat /tmp/kayan_verify_body 2>/dev/null)"
}

json() { python3 -c "import json,sys
try:
    data=json.loads(sys.argv[1] or '{}')
except Exception:
    print(''); raise SystemExit
cur=data
for key in sys.argv[2].split('.'):
    if isinstance(cur,dict): cur=cur.get(key)
    else: cur=None
    if cur is None: break
print('' if cur is None else cur)" "$1" "$2"; }

say "1) الشاشة موجودة على الشبكة"
resp="$(req GET /api/v1/info)"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
if [ "$status" = "200" ]; then
  name="$(json "$body" device.name)"
  proto="$(json "$body" device.protocol)"
  pass "الشاشة ردّت: $name (بروتوكول $proto)"
else
  fail "الشاشة مش بترد على $BASE" "الحالة $status — اتأكد من الـIP والشبكة"
  exit 1
fi

say "2) الربط بكود الـPIN"
resp="$(req POST /api/v1/pair "" "{\"pin\":\"$PIN\",\"client\":\"manager\",\"name\":\"سكربت التحقق\"}")"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
MANAGER="$(json "$body" token)"
if [ "$status" = "200" ] && [ -n "$MANAGER" ]; then
  pass "ربط المدير نجح"
else
  fail "ربط المدير" "الحالة $status — الكود غالباً اتغير، بص على الشاشة"
  exit 1
fi

resp="$(req POST /api/v1/pair "" "{\"pin\":\"$PIN\",\"client\":\"display\",\"name\":\"سكربت العرض\"}")"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
DISPLAY="$(json "$body" token)"
if [ "$status" = "200" ] && [ -n "$DISPLAY" ]; then
  pass "ربط برنامج العرض نجح"
else
  fail "ربط برنامج العرض" "الحالة $status"
fi

say "3) الحالة"
resp="$(req GET /api/v1/status "$MANAGER")"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
if [ "$status" = "200" ]; then
  pass "الحالة وصلت: وضع $(json "$body" mode)، فلاشة $(json "$body" usbPresent)، مراجعة $(json "$body" revision)"
  if [ "$(json "$body" usbPresent)" = "True" ] || [ "$(json "$body" usbPresent)" = "true" ]; then
    pass "الفلاشة راكبة"
  else
    fail "الفلاشة مش راكبة" "الشاشة شغالة من الذاكرة الداخلية — راجع docs/verify-on-device.md القسم 4"
  fi
else
  fail "طلب الحالة" "الحالة $status"
fi

say "4) رفع صورة وتطبيق عرض"
python3 - "$IP" <<'PY'
import sys, zlib, struct, base64
ip = sys.argv[1]
def chunk(kind, data):
    c = kind + data
    return struct.pack('>I', len(data)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)
w = h = 8
raw = b''.join(b'\x00' + bytes([200, 60, 40]) * w for _ in range(h))
png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
       + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
open('/tmp/kayan_verify.png', 'wb').write(png)
PY
up_status="$(curl -s -o /tmp/kayan_verify_up -w '%{http_code}' -X POST \
  "$BASE/api/v1/upload?file=kayan-verify.png" \
  -H "Authorization: Bearer $DISPLAY" \
  -H 'Content-Type: application/octet-stream' \
  --data-binary @/tmp/kayan_verify.png 2>/dev/null)"
if [ "$up_status" = "200" ]; then
  pass "رفع الصورة"
else
  fail "رفع الصورة" "الحالة $up_status"
fi

revision=$((RANDOM + 1))
manifest="{\"playlistId\":\"verify-$revision\",\"revision\":$revision,\"mode\":\"images\",
\"images\":[{\"file\":\"kayan-verify.png\",\"kind\":\"image\",\"title\":\"اختبار التحقق\",\"durationMs\":5000}]}"
resp="$(req POST /api/v1/apply "$DISPLAY" "$manifest")"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
if [ "$status" = "200" ] && [ "$(json "$body" revision)" = "$revision" ]; then
  pass "العرض اتطبق (مراجعة $revision) — الشاشة لازم تعرض مربع بلون الطوب دلوقتي"
else
  fail "تطبيق العرض" "الحالة $status"
fi

say "5) الاستدعاء"
resp="$(req POST /api/v1/call "$MANAGER" '{"from":"سكربت التحقق","role":"اختبار","timeoutSec":10}')"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
call_id="$(json "$body" call.id)"
if [ "$status" = "200" ] && [ -n "$call_id" ]; then
  pass "النداء وصل (رقم $call_id) — لازم الدايرة الحمرا والصوت يشتغلوا"
  resp="$(req POST "/api/v1/call/$call_id/answer" "$MANAGER" '{"by":"secretary"}')"
  status="${resp%%$'\t'*}"
  if [ "$status" = "200" ]; then
    pass "الرد اتسجل — العرض لازم يرجع"
  else
    fail "تسجيل الرد" "الحالة $status"
  fi
else
  fail "إرسال النداء" "الحالة $status — $body"
fi

say "6) صلاحيات البث الحي"
resp="$(req POST /api/v1/live/start "$DISPLAY" '{"sessionId":"verify-live","kind":"webrtc","offer":{"type":"offer","sdp":"v=0"}}')"
status="${resp%%$'\t'*}"
if [ "$status" = "403" ]; then
  pass "برنامج العرض ممنوع من البث (403)"
else
  fail "صلاحية البث لبرنامج العرض" "المتوقع 403 وجاء $status"
fi

say "7) الخروج من الكشك"
resp="$(req POST /api/v1/kiosk/exit "$DISPLAY" '{}')"
status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
if [ "$status" = "401" ] && [ "$(json "$body" exited)" = "False" ]; then
  pass "برنامج العرض ممنوع من الخروج (401) — $(json "$body" error)"
else
  fail "صلاحية الخروج لبرنامج العرض" "المتوقع 401 وجاء $status"
fi

if [ "$DO_EXIT" = "1" ]; then
  resp="$(req POST /api/v1/kiosk/exit "$MANAGER" '{}')"
  status="${resp%%$'\t'*}"; body="${resp#*$'\t'}"
  case "$status" in
    200) pass "الشاشة خرجت من الكشك" ;;
    409) pass "الشاشة مش في وضع الكشك أصلاً — $(json "$body" error)" ;;
    *)   fail "الخروج من الكشك بتوكن المدير" "الحالة $status" ;;
  esac
else
  echo "  اتخطى: الخروج الفعلي (شغّل بـ--exit-kiosk لما تكون واقف عند الشاشة)"
fi

say "النتيجة: $PASSED نجح، $FAILED فشل"
[ "$FAILED" -eq 0 ] || exit 1
