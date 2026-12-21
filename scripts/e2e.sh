#!/usr/bin/env bash
# AI SMS Sorcery — end-to-end happy-path suite (all user stories).
# Usage: API=http://127.0.0.1:8787/api bash scripts/e2e.sh
set -u
API="${API:-http://127.0.0.1:8787/api}"
# This suite creates and deletes accounts and can dispatch sandbox/provider work.
# Never hit a remote deployment accidentally.
if [[ ! "$API" =~ ^https?://(localhost|127\.0\.0\.1|\[::1\])(:[0-9]+)?(/|$) ]]; then
  if [[ "${E2E_ALLOW_REMOTE:-}" != 'I_UNDERSTAND_TESTS_CREATE_AND_DELETE_DATA' ]]; then
    echo 'Refusing remote E2E. Use an isolated staging environment and explicitly set E2E_ALLOW_REMOTE=I_UNDERSTAND_TESTS_CREATE_AND_DELETE_DATA.' >&2
    exit 2
  fi
  echo 'WARNING: running destructive tests against a non-local API.' >&2
fi
PASS=0; FAIL=0; TOKEN=""
EMAIL="e2e_$(date +%s)@example.com"

step() { printf '\n\033[1;35m▸ %s\033[0m\n' "$1"; }
ok()   { PASS=$((PASS+1)); printf '  \033[1;32m✓\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[1;31m✗\033[0m %s\n' "$1"; }

req() { # method path [json-body] [extra-curl-args...]
  local method="$1" path="$2" body="${3:-}"
  local args=(-sS -X "$method" -H 'content-type: application/json')
  [ -n "$TOKEN" ] && args+=(-H "Authorization: Bearer $TOKEN")
  [ -n "$body" ] && args+=(-d "$body")
  curl "${args[@]}" "$API$path"
}

check_jq() { # description json expr expected
  local desc="$1" json="$2" expr="$3" expected="$4"
  local got; got=$(echo "$json" | jq -r "$expr" 2>/dev/null)
  if [ "$got" = "$expected" ]; then ok "$desc"; else bad "$desc (got: $got, expected: $expected)"; fi
}

step "Health"
H=$(req GET /health)
check_jq "health ok" "$H" '.data.status' 'ok'

step "Auth — register / me / login hygiene"
R=$(req POST /auth/register "{\"email\":\"$EMAIL\",\"password\":\"Sorcery123!\",\"name\":\"E2E Tester\",\"phoneNumber\":\"+12025550100\"}")
check_jq "register returns token" "$R" '.data.token | length > 10 | tostring' 'true'
TOKEN=$(echo "$R" | jq -r '.data.token')
check_jq "register returns user" "$R" '.data.user.email' "$EMAIL"
ME=$(req GET /auth/me)
check_jq "me matches session" "$ME" '.data.user.name' 'E2E Tester'
R2=$(req POST /auth/register "{\"email\":\"$EMAIL\",\"password\":\"Sorcery123!\",\"name\":\"Dup\"}")
check_jq "duplicate email rejected" "$R2" '.error.code' 'conflict'
R3=$(req POST /auth/login "{\"email\":\"$EMAIL\",\"password\":\"wrongpass1\"}")
check_jq "bad password rejected" "$R3" '.error.code' 'unauthorized'

step "Contacts — CRUD + search + groups"
C=$(req POST /contacts '{"name":"Ada Lovelace","phoneNumber":"+12025550142","email":"ada@example.com","group":"Friends","tags":["VIP","Personal"]}')
check_jq "create contact" "$C" '.data.name' 'Ada Lovelace'
CID=$(echo "$C" | jq -r '.data.id')
C2=$(req POST /contacts '{"name":"Grace Hopper","phoneNumber":"+12025550144","email":"grace@example.com","group":"Work","tags":["Team"]}')
check_jq "create second contact" "$C2" '.data.name' 'Grace Hopper'
C3=$(req POST /contacts '{"name":"Duplicate","phoneNumber":"+12025550142"}')
check_jq "duplicate phone rejected" "$C3" '.error.code' 'conflict'
LIST=$(req GET '/contacts?q=Ada&group=Friends')
check_jq "search finds Ada" "$LIST" '.data.items[0].name' 'Ada Lovelace'
UPD=$(req PATCH "/contacts/$CID" '{"name":"Ada L.","tags":["VIP"]}')
check_jq "update contact" "$UPD" '.data.name' 'Ada L.'
check_jq "update tags" "$UPD" '.data.tags[0]' 'VIP'

step "Contacts — import / export"
IMP=$(req POST /contacts/import '{"contacts":[{"name":"Import One","phoneNumber":"+12025550150","group":"Clients","tags":["Business"]},{"name":"Bad","phoneNumber":"12345"}]}')
check_jq "import creates valid rows" "$IMP" '.data.created' '1'
check_jq "import reports invalid rows" "$IMP" '.data.skipped' '1'
EXP=$(req GET /contacts/export)
check_jq "export includes contacts" "$EXP" '.data.count >= 3 | tostring' 'true'

step "Templates — CRUD + usage"
T=$(req POST /templates '{"title":"Welcome Message","content":"Welcome to our service, {{name}}! Reply HELP for assistance.","category":"marketing"}')
check_jq "create template" "$T" '.data.title' 'Welcome Message'
TID=$(echo "$T" | jq -r '.data.id')
TU=$(req POST "/templates/$TID/use")
check_jq "template usage increments" "$TU" '.data.usageCount' '1'
TL=$(req GET '/templates?q=Welcome')
check_jq "template search" "$TL" '.data.items[0].id' "$TID"

step "AI — generate (sorcery engine, key-free) + bulk + history"
A=$(req POST '/ai/generate' '{"prompt":"promotional message for a 30% off flash sale this weekend","kind":"marketing","maxLength":320,"variants":2}')
check_jq "generate returns 2 texts" "$A" '.data.texts | length' '2'
check_jq "generate records provider" "$A" '.data.provider' 'sorcery'
check_jq "generate has segment info" "$A" '.data.segments[0].encoding | length > 0 | tostring' 'true'
AB=$(req POST '/ai/generate-bulk' '{"prompt":"reminder about appointment tomorrow at 3pm","kind":"reminder","maxLength":320,"recipients":[{"contactId":"x","phoneNumber":"+12025550142","name":"Ada Lovelace"},{"phoneNumber":"+12025550144","name":"Grace"}]}')
check_jq "bulk personalizes per recipient" "$AB" '.data.items | length' '2'
check_jq "bulk substitutes name" "$AB" '.data.items[0].text | contains("Ada") | tostring' 'true'
AH=$(req GET '/ai/history?limit=5')
check_jq "history has entries" "$AH" '.data.items | length >= 3 | tostring' 'true'

step "Messages — send now (sandbox delivers) + logs + detail + resend"
M=$(req POST '/messages/send' "{\"body\":\"Hello Ada, big sale today! Reply STOP to unsubscribe.\",\"recipients\":[{\"contactId\":\"$CID\",\"phoneNumber\":\"+12025550142\",\"name\":\"Ada L.\"},{\"phoneNumber\":\"+12025550144\",\"name\":\"Grace\"}],\"channel\":\"sms\",\"templateId\":\"$TID\",\"idempotencyKey\":\"e2e-send-1\"}")
check_jq "send creates 2 messages" "$M" '.data.count' '2'
check_jq "compliance footer appended once" "$M" '.data.messages[0].body | contains("Reply STOP") | tostring' 'true'
MID=$(echo "$M" | jq -r '.data.messages[0].id')
check_jq "sandbox delivered" "$M" '.data.messages[0].status' 'delivered'
# idempotency via header
MI2=$(curl -sS -X POST -H 'content-type: application/json' -H "Authorization: Bearer $TOKEN" -H 'x-idempotency-key: e2e-send-2' -d '{"body":"Once only","recipients":[{"phoneNumber":"+12025550142"}]}' "$API/messages/send")
MI3=$(curl -sS -X POST -H 'content-type: application/json' -H "Authorization: Bearer $TOKEN" -H 'x-idempotency-key: e2e-send-2' -d '{"body":"Once only","recipients":[{"phoneNumber":"+12025550142"}]}' "$API/messages/send")
IDEM_COUNT=$(echo "$MI3" | jq -r '.data.messages[0].id')
IDEM_COUNT2=$(echo "$MI2" | jq -r '.data.messages[0].id')
[ "$IDEM_COUNT" = "$IDEM_COUNT2" ] && ok "idempotency key deduplicates send" || bad "idempotency failed"
LOGS=$(req GET '/messages?q=Hello&status=all&channel=all')
check_jq "logs list messages" "$LOGS" '.data.items | length >= 2 | tostring' 'true'
DET=$(req GET "/messages/$MID")
check_jq "message detail" "$DET" '.data.id' "$MID"
RS=$(req POST "/messages/$MID/resend")
check_jq "resend creates new message" "$RS" '.data.message.source' 'resend'

step "Compliance — opted-out contact is skipped"
OC=$(req POST '/contacts' '{"name":"Opted Out","phoneNumber":"+12025550160"}')
OCID=$(echo "$OC" | jq -r '.data.id')
req PATCH "/contacts/$OCID" '{"optedOut":true}' >/dev/null
OM=$(req POST '/messages/send' "{\"body\":\"Should skip\",\"recipients\":[{\"contactId\":\"$OCID\",\"phoneNumber\":\"+12025550160\"},{\"contactId\":\"$CID\",\"phoneNumber\":\"+12025550142\"}]}")
check_jq "opt-out recipient skipped" "$OM" '.data.skippedOptedOut' '1'
OM2=$(req POST '/messages/send' "{\"body\":\"All opted\",\"recipients\":[{\"contactId\":\"$OCID\",\"phoneNumber\":\"+12025550160\"}]}")
check_jq "all-opted-out batch rejected" "$OM2" '.error.code' 'validation_failed'

step "Device sends — phone hand-off (via: device) + outcome marking"
Q0=$(req GET /stats/dashboard)
U0=$(echo "$Q0" | jq -r '.data.stats.messagesUsed')
DS=$(req POST '/messages/send' "{\"body\":\"Local blast from my SIM\",\"recipients\":[{\"phoneNumber\":\"+12025550142\",\"name\":\"Ada\"},{\"phoneNumber\":\"+12025550144\",\"name\":\"Grace\"}],\"channel\":\"sms\",\"via\":\"device\"}")
check_jq "device send stages 2 messages" "$DS" '.data.count' '2'
check_jq "device send reports via=device" "$DS" '.data.via' 'device'
check_jq "device rows remain queued" "$DS" '.data.messages[0].status' 'queued'
check_jq "device rows carry phone-uri provider" "$DS" '.data.messages[0].provider' 'phone-uri'
DSMID=$(echo "$DS" | jq -r '.data.messages[0].id')
DSMID2=$(echo "$DS" | jq -r '.data.messages[1].id')
PENDING=$(req GET '/messages/device-pending?page=1&pageSize=1')
check_jq "device recovery returns paginated pending count" "$PENDING" '.data.total' '2'
check_jq "device recovery limits page size" "$PENDING" '.data.items | length' '1'
check_jq "device recovery includes final staged text" "$PENDING" '.data.items[0].body | contains("Reply STOP") | tostring' 'true'
check_jq "device recovery excludes provider rows" "$PENDING" '[.data.items[] | select(.provider != "phone-uri" and .provider != "whatsapp-deeplink")] | length' '0'
PENDING_LARGE=$(req GET '/messages/device-pending?pageSize=51')
check_jq "device recovery page size bounded" "$PENDING_LARGE" '.error.code' 'validation_failed'

FORGED=$(req POST '/webhooks/sms/status' "{\"messageId\":\"$DSMID\",\"status\":\"delivered\"}")
check_jq "generic callbacks disabled" "$FORGED" '.error.code' 'webhook_disabled'
FORGEDTWILIO=$(req POST "/webhooks/sms/twilio/$DSMID" '{"status":"delivered"}')
check_jq "Twilio callbacks disabled" "$FORGEDTWILIO" '.error.code' 'webhook_disabled'
AFTER_FORGED=$(req GET "/messages/$DSMID")
check_jq "disabled callbacks do not alter device status" "$AFTER_FORGED" '.data.status' 'queued'
PROVIDERMARK=$(req POST "/messages/$MID/mark" '{"status":"failed"}')
check_jq "provider status cannot be manually rewritten" "$PROVIDERMARK" '.error.code' 'conflict'
DEVICE_RESEND=$(req POST "/messages/$DSMID/resend")
check_jq "device resend cannot switch to cloud" "$DEVICE_RESEND" '.error.code' 'conflict'

Q1=$(req GET /stats/dashboard)
U1=$(echo "$Q1" | jq -r '.data.stats.messagesUsed')
[ "$U1" = "$U0" ] && ok "device sends do not consume cloud quota" || bad "quota changed ($U0 -> $U1)"
CHECK=$(req GET "/messages/$DSMID/device-check")
check_jq "queued device handoff can be checked" "$CHECK" '.data.id' "$DSMID"
FALSEDELIVERY=$(req POST "/messages/$DSMID/mark" '{"status":"delivered"}')
check_jq "device delivery cannot be claimed as verified" "$FALSEDELIVERY" '.error.code' 'conflict'
MK=$(req POST "/messages/$DSMID/mark" '{"status":"sent"}')
check_jq "user can report sent" "$MK" '.data.status' 'sent'
MKRETRY=$(req POST "/messages/$DSMID/mark" '{"status":"sent"}')
check_jq "repeating same outcome is safe" "$MKRETRY" '.data.status' 'sent'
PENDING_AFTER=$(req GET '/messages/device-pending')
check_jq "reported-sent messages excluded from recovery" "$PENDING_AFTER" "[.data.items[] | select(.id == \"$DSMID\")] | length" '0'
MKCONFLICT=$(req POST "/messages/$DSMID/mark" '{"status":"failed"}')
check_jq "conflicting outcome rejected" "$MKCONFLICT" '.error.code' 'conflict'
MK2=$(req POST "/messages/$DSMID2/mark" '{"status":"failed"}')
check_jq "mark failed" "$MK2" '.data.status' 'failed'
MK3=$(req POST "/messages/$DSMID/mark" '{"status":"bogus"}')
check_jq "invalid mark status rejected" "$MK3" '.error.code' 'validation_failed'
DW=$(req POST '/messages/send' "{\"body\":\"WA hand-off\",\"recipients\":[{\"phoneNumber\":\"+12025550144\"}],\"channel\":\"whatsapp\",\"via\":\"device\"}")
check_jq "whatsapp device row uses deeplink provider" "$DW" '.data.messages[0].provider' 'whatsapp-deeplink'
DWMID=$(echo "$DW" | jq -r '.data.messages[0].id')
HOST="${API%/api}"
curl -sS "$HOST/__scheduled?cron=*" >/dev/null 2>&1 || true
sleep 1
DC=$(req GET "/messages/$DSMID")
check_jq "cron leaves device rows untouched" "$DC" '.data.status' 'sent'
DCC=$(req GET "/messages/$DWMID")
check_jq "cron keeps whatsapp-deeplink provider" "$DCC" '.data.provider' 'whatsapp-deeplink'
check_jq "cron keeps device row status" "$DCC" '.data.status' 'queued'

step "Device handoff — suppression and ownership"
SDS=$(req POST '/messages/send' '{"body":"Test handoff","recipients":[{"phoneNumber":"+12025550150"}],"via":"device"}')
SDID=$(echo "$SDS" | jq -r '.data.messages[0].id')
IMPID=$(req GET '/contacts?q=Import%20One' | jq -r '.data.items[0].id')
req PATCH "/contacts/$IMPID" '{"optedOut":true}' >/dev/null
SDCHECK=$(req GET "/messages/$SDID/device-check")
check_jq "changed opt-out blocks handoff" "$SDCHECK" '.error.code' 'conflict'
RECOVERY_SUPPRESSED=$(req GET '/messages/device-pending')
check_jq "recovery marks currently suppressed number" "$RECOVERY_SUPPRESSED" "[.data.items[] | select(.id == \"$SDID\") | .suppressed][0]" 'true'

NOID=$(req POST '/messages/send' '{"body":"No ID","recipients":[{"phoneNumber":"+12025550150"}],"via":"device"}')
check_jq "opt-out cannot be bypassed by omitting contact ID" "$NOID" '.error.code' 'validation_failed'
OWNER_TOKEN="$TOKEN"
OTHER_EMAIL="other_$(date +%s)@example.com"
OTHER=$(req POST /auth/register "{\"email\":\"$OTHER_EMAIL\",\"password\":\"Sorcery123!\",\"name\":\"Other User\"}")
TOKEN=$(echo "$OTHER" | jq -r '.data.token')
OTHER_CHECK=$(req GET "/messages/$SDID/device-check")
check_jq "another account cannot check a device message" "$OTHER_CHECK" '.error.code' 'not_found'
OTHER_PENDING=$(req GET '/messages/device-pending')
check_jq "pending recovery is account isolated" "$OTHER_PENDING" '.data.total' '0'

req DELETE /account '{"password":"Sorcery123!"}' >/dev/null
TOKEN="$OWNER_TOKEN"
CLOUDWA=$(req POST '/messages/send' '{"body":"Test","recipients":[{"phoneNumber":"+12025550142"}],"channel":"whatsapp","via":"provider"}')
check_jq "cloud WhatsApp is not falsely delivered" "$CLOUDWA" '.error.code' 'bad_request'

step "Durable suppression — manual STOP, deletion, import and restoration"
SUP=$(req POST '/suppressions' '{"phoneNumber":"+12025550170","action":"suppress","note":"STOP received by phone"}')
check_jq "record suppression without contact" "$SUP" '.data.suppressed' 'true'
SUPLIST=$(req GET '/suppressions')
check_jq "suppression list contains number" "$SUPLIST" '[.data.items[] | select(.phoneNumber == "+12025550170")] | length' '1'
SC=$(req POST '/contacts' '{"name":"Suppressed contact","phoneNumber":"+12025550170"}')
SCID=$(echo "$SC" | jq -r '.data.id')
check_jq "new contact inherits suppression" "$SC" '.data.optedOut' 'true'
SDEL=$(req DELETE "/contacts/$SCID")
check_jq "delete contact" "$SDEL" '.data.ok' 'true'
SBLOCK=$(req POST '/messages/send' '{"body":"Must not send","recipients":[{"phoneNumber":"+12025550170"}],"via":"device"}')
check_jq "suppression survives deletion" "$SBLOCK" '.error.code' 'validation_failed'
SIMP=$(req POST '/contacts/import' '{"contacts":[{"name":"Imported again","phoneNumber":"+12025550170"}]}')
check_jq "reimport suppressed contact" "$SIMP" '.data.created' '1'
SGET=$(req GET '/contacts?q=Imported%20again')
check_jq "reimport inherits suppression" "$SGET" '.data.items[0].optedOut' 'true'
SNEWID=$(echo "$SGET" | jq -r '.data.items[0].id')
SMOVE=$(req PATCH "/contacts/$SNEWID" '{"phoneNumber":"+12025550171"}')
check_jq "new number does not inherit old number suppression" "$SMOVE" '.data.optedOut' 'false'
SOLD=$(req POST '/messages/send' '{"body":"Must not send","recipients":[{"phoneNumber":"+12025550170"}],"via":"device"}')
check_jq "old number stays suppressed after contact edit" "$SOLD" '.error.code' 'validation_failed'
SUP_OWNER="$TOKEN"
SUP_OTHER_EMAIL="suppression_other_$(date +%s)@example.com"
SUP_OTHER=$(req POST /auth/register "{\"email\":\"$SUP_OTHER_EMAIL\",\"password\":\"Sorcery123!\",\"name\":\"Suppression Other\"}")
TOKEN=$(echo "$SUP_OTHER" | jq -r '.data.token')
OTHER_LIST=$(req GET '/suppressions')
check_jq "suppressions are account isolated" "$OTHER_LIST" '.data.total' '0'
req POST '/suppressions' '{"phoneNumber":"+12025550170","action":"restore","confirmed":true,"note":"Reviewed own account"}' >/dev/null
req DELETE /account '{"password":"Sorcery123!"}' >/dev/null
TOKEN="$SUP_OWNER"
STILL_BLOCKED=$(req POST '/messages/send' '{"body":"Must not send","recipients":[{"phoneNumber":"+12025550170"}],"via":"device"}')
check_jq "another account cannot restore this suppression" "$STILL_BLOCKED" '.error.code' 'validation_failed'
NO_CONFIRM=$(req POST '/suppressions' '{"phoneNumber":"+12025550170","action":"restore","note":"Permission recorded"}')
check_jq "restoration requires explicit confirmation" "$NO_CONFIRM" '.error.code' 'bad_request'
NO_NOTE=$(req POST '/suppressions' '{"phoneNumber":"+12025550170","action":"restore","confirmed":true}')
check_jq "restoration requires evidence reference" "$NO_NOTE" '.error.code' 'validation_failed'
RESTORE=$(req POST '/suppressions' '{"phoneNumber":"+12025550170","action":"restore","confirmed":true,"note":"Permission reference 123"}')
check_jq "restore requires explicit user action" "$RESTORE" '.data.suppressed' 'false'
AFTER=$(req POST '/messages/send' '{"body":"Test after review","recipients":[{"phoneNumber":"+12025550170"}],"via":"device"}')
check_jq "restored number can be staged" "$AFTER" '.data.count' '1'

step "Personalization — preview-ready device rows and validation"
PERSONAL=$(req POST '/messages/send' '{"body":"Hello {{name}}!","recipients":[{"phoneNumber":"+12025550142","name":"Ada"},{"phoneNumber":"+12025550144","name":"Zoë"}],"channel":"sms","via":"device"}')
check_jq "personalization stages two device rows" "$PERSONAL" '.data.count' '2'
check_jq "Ada gets her rendered text and footer" "$PERSONAL" '[.data.messages[] | select(.recipient == "+12025550142") | .body][0]' 'Hello Ada! Reply STOP to unsubscribe.'
check_jq "Zoë gets her own rendered text and footer" "$PERSONAL" '[.data.messages[] | select(.recipient == "+12025550144") | .body][0]' 'Hello Zoë! Reply STOP to unsubscribe.'
check_jq "name with Unicode affects its own segment estimate" "$PERSONAL" '[.data.messages[] | select(.recipient == "+12025550144") | .segments][0]' '1'
PERSONAL_MISSING=$(req POST '/messages/send' '{"body":"Missing name {{name}}","recipients":[{"phoneNumber":"+12025550142","name":"Ada"},{"phoneNumber":"+12025550144"}],"via":"device"}')
check_jq "missing name rejects entire batch" "$PERSONAL_MISSING" '.error.code' 'validation_failed'
MISSING_LOGS=$(req GET '/messages?q=Missing%20name')
check_jq "invalid batch inserts no partial rows" "$MISSING_LOGS" '.data.total' '0'
PERSONAL_LITERAL=$(req POST '/messages/send' '{"body":"Hello {{name}}","recipients":[{"phoneNumber":"+12025550142","name":"$& {{name}}"}],"via":"device"}')
check_jq "recipient names are inserted literally once" "$PERSONAL_LITERAL" '.data.messages[0].body' 'Hello $& {{name}} Reply STOP to unsubscribe.'
ALREADY_RENDERED=$(req POST '/messages/send' '{"body":"Hello $& {{name}}","recipients":[{"phoneNumber":"+12025550142","name":"$& {{name}}"}],"via":"device","alreadyPersonalized":true}')
check_jq "pre-personalized variants are not rendered again" "$ALREADY_RENDERED" '.data.messages[0].body' 'Hello $& {{name}} Reply STOP to unsubscribe.'
LONG_TEMPLATE=$(printf '{{name}}%.0s' {1..200})
LONG_NAME=$(printf 'A%.0s' {1..120})
LONG_PAYLOAD=$(jq -nc --arg body "$LONG_TEMPLATE" --arg name "$LONG_NAME" '{body:$body,recipients:[{phoneNumber:"+12025550142",name:$name}],via:"device"}')
LONG_RESPONSE=$(req POST '/messages/send' "$LONG_PAYLOAD")
check_jq "oversized personalized text rejected" "$LONG_RESPONSE" '.error.code' 'validation_failed'
BAD_DRAFT=$(req POST '/scheduled' '{"title":"Missing name","body":"Hi {{name}}","channel":"sms","draft":true,"recipients":[{"phoneNumber":"+12025550142"}]}')
BAD_DRAFT_ID=$(echo "$BAD_DRAFT" | jq -r '.data.id')
BAD_SEND=$(req POST "/scheduled/$BAD_DRAFT_ID/send-now")
check_jq "send-now rejects invalid personalization before claiming campaign" "$BAD_SEND" '.error.code' 'validation_failed'
BAD_AFTER=$(req GET "/scheduled/$BAD_DRAFT_ID")
check_jq "invalid campaign stays a draft" "$BAD_AFTER" '.data.status' 'draft'
PERSONAL_DRAFT=$(req POST '/scheduled' '{"title":"Personalized campaign","body":"Hi {{name}}","channel":"sms","draft":true,"recipients":[{"phoneNumber":"+12025550142","name":"Ada"},{"phoneNumber":"+12025550144","name":"Grace"}]}')
PERSONAL_DRAFT_ID=$(echo "$PERSONAL_DRAFT" | jq -r '.data.id')
PERSONAL_SENT=$(req POST "/scheduled/$PERSONAL_DRAFT_ID/send-now")
check_jq "personalized campaign completes in sandbox" "$PERSONAL_SENT" '.data.status' 'completed'
PERSONAL_LOGS=$(req GET "/messages?campaignId=$PERSONAL_DRAFT_ID")
check_jq "campaign stores recipient-specific Ada text" "$PERSONAL_LOGS" '[.data.items[] | select(.recipient == "+12025550142") | .body][0]' 'Hi Ada Reply STOP to unsubscribe.'
check_jq "campaign stores recipient-specific Grace text" "$PERSONAL_LOGS" '[.data.items[] | select(.recipient == "+12025550144") | .body][0]' 'Hi Grace Reply STOP to unsubscribe.'

step "SMS segment estimates — final staged body"
GSM_TEXT=$(printf '€%.0s' {1..80})
GSM_PAYLOAD=$(jq -nc --arg text "$GSM_TEXT" '{body:$text,recipients:[{phoneNumber:"+12025550142"}],via:"device"}')
GSM_MSG=$(req POST '/messages/send' "$GSM_PAYLOAD")
check_jq "GSM extension characters stay GSM-7" "$GSM_MSG" '.data.segments.encoding' 'GSM-7'
check_jq "compliance footer counted after GSM text" "$GSM_MSG" '.data.segments.segments' '2'
check_jq "stored GSM segment count uses final text" "$GSM_MSG" '.data.messages[0].segments' '2'
EMOJI_TEXT=$(printf '😀%.0s' {1..35})
EMOJI_PAYLOAD=$(jq -nc --arg text "$EMOJI_TEXT" '{body:$text,recipients:[{phoneNumber:"+12025550142"}],via:"device"}')
EMOJI_MSG=$(req POST '/messages/send' "$EMOJI_PAYLOAD")
check_jq "emoji use Unicode encoding" "$EMOJI_MSG" '.data.segments.encoding' 'UCS-2'
check_jq "emoji and compliance footer require multiple parts" "$EMOJI_MSG" '.data.segments.segments' '2'
check_jq "stored emoji segment count uses final text" "$EMOJI_MSG" '.data.messages[0].segments' '2'

step "Scheduled campaigns — draft → schedule → pause → resume → cancel → duplicate → send-now"
D=$(req POST '/scheduled' '{"title":"Monthly Newsletter","body":"Our monthly update is here!","channel":"sms","draft":true,"recipients":[{"phoneNumber":"+12025550142","name":"Ada"},{"phoneNumber":"+12025550144","name":"Grace"}]}')
check_jq "create draft" "$D" '.data.status' 'draft'
DID=$(echo "$D" | jq -r '.data.id')
FUTURE=$(date -u -d '+2 hours' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+2H +%Y-%m-%dT%H:%M:%SZ)
SCH=$(req POST "/scheduled/$DID/schedule" "{\"scheduledAt\":\"$FUTURE\"}")
check_jq "draft → scheduled" "$SCH" '.data.status' 'scheduled'
PAU=$(req POST "/scheduled/$DID/pause")
check_jq "pause" "$PAU" '.data.status' 'paused'
RES=$(req POST "/scheduled/$DID/resume")
check_jq "resume" "$RES" '.data.status' 'scheduled'
DUP=$(req POST "/scheduled/$DID/duplicate")
check_jq "duplicate creates draft copy" "$DUP" '.data.status' 'draft'
DUPID=$(echo "$DUP" | jq -r '.data.id')
SN=$(req POST "/scheduled/$DUPID/send-now")
SNSTATUS=$(echo "$SN" | jq -r '.data.status')
case "$SNSTATUS" in
  sending|completed) ok "send-now dispatches ($SNSTATUS)";;
  *) bad "send-now dispatches (got: $SNSTATUS)";;
esac
sleep 1
SN2=$(req GET "/scheduled/$DUPID")
check_jq "send-now completes" "$SN2" '.data.status' 'completed'
check_jq "send-now counted sends" "$SN2" '.data.sentCount' '2'
CAN=$(req POST "/scheduled/$DID/cancel")
check_jq "cancel scheduled" "$CAN" '.data.status' 'cancelled'
SL=$(req GET '/scheduled?tab=all')
check_jq "campaign list" "$SL" '.data.items | length >= 2 | tostring' 'true'

step "Stats — dashboard + analytics"
ST=$(req GET /stats/dashboard)
check_jq "dashboard totals" "$ST" '.data.stats.totalSent >= 5 | tostring' 'true'
check_jq "dashboard quota surfaced" "$ST" '.data.stats.messagesQuota' '500'
check_jq "dashboard daily series" "$ST" '.data.daily | length' '7'
AN=$(req GET '/stats/analytics?range=7days')
check_jq "analytics delivery rate" "$AN" '.data.deliveryRate >= 0 | tostring' 'true'
check_jq "analytics daily" "$AN" '.data.daily | length' '7'

step "Settings + profile + security"
SETR=$(req PUT '/settings' '{"darkMode":true,"optOutFooter":true,"timezone":"America/New_York"}')
check_jq "settings update" "$SETR" '.data.timezone' 'America/New_York'
SEGG=$(req GET /settings)
check_jq "settings persist" "$SEGG" '.data.darkMode' 'true'
PROF=$(req PATCH /profile '{"name":"E2E Renamed","phoneNumber":"+12025550199"}')
check_jq "profile update" "$PROF" '.data.user.name' 'E2E Renamed'
SEC=$(req GET /settings/security)
check_jq "security lists sessions" "$SEC" '.data.activeSessions | length >= 1 | tostring' 'true'

step "Credentials — store (encrypted) + masked view + test"
CR=$(req PUT /credentials '{"kind":"sms","provider":"sandbox","senderId":"SORCERY"}')
check_jq "save sms credential" "$CR" '.data.provider' 'sandbox'
check_jq "masked key never leaks" "$CR" '.data.maskedKey' '••••••••'
CRL=$(req GET /credentials)
check_jq "list credentials" "$CRL" '.data.items | length' '1'
CRD=$(echo "$CRL" | jq -r '.data.items[0] | "\(.maskedKey)"')
case "$CRD" in *sk-*|*api_*) bad "secret leaked in mask";; *) ok "mask hides secret values";; esac
CT=$(req POST /credentials/test '{"kind":"sms"}')
check_jq "credential test (sandbox)" "$CT" '.data.ok' 'true'
CAT=$(req POST /credentials/test '{"kind":"ai"}')
check_jq "ai test (sorcery fallback)" "$CAT" '.data.ok' 'true'

step "Security — authz + validation"
NOTOKEN=$(curl -sS "$API/contacts")
check_jq "unauthenticated blocked" "$NOTOKEN" '.error.code' 'unauthorized'
BADPHONE=$(req POST /contacts '{"name":"X","phoneNumber":"not-a-phone"}')
check_jq "phone validation enforced" "$BADPHONE" '.error.code' 'validation_failed'
XSS=$(req POST '/templates' '{"title":"<script>alert(1)</script>","content":"ok","category":"other"}')
check_jq "templates accept text safely (stored raw, rendered escaped)" "$XSS" '.data.title | length > 0 | tostring' 'true'

step "Account — export + password change + delete"
AX=$(req GET /account/export)
check_jq "account export" "$AX" '.data.format' 'ai-sms-sorcery.account-export.v1'
PW=$(req POST /auth/change-password '{"currentPassword":"Sorcery123!","newPassword":"NewPass456!"}')
check_jq "password change" "$PW" '.data.ok' 'true'
OLDLOGIN=$(req POST /auth/login "{\"email\":\"$EMAIL\",\"password\":\"Sorcery123!\"}")
check_jq "old password invalid after change" "$OLDLOGIN" '.error.code' 'unauthorized'
NEWLOGIN=$(req POST /auth/login "{\"email\":\"$EMAIL\",\"password\":\"NewPass456!\"}")
check_jq "new password works" "$NEWLOGIN" '.data.token | length > 10 | tostring' 'true'
TOKEN=$(echo "$NEWLOGIN" | jq -r '.data.token')
DEL=$(curl -sS -X DELETE -H 'content-type: application/json' -H "Authorization: Bearer $TOKEN" -d '{"password":"NewPass456!"}' "$API/account")
check_jq "account deleted" "$DEL" '.data.ok' 'true'
GONE=$(req GET /auth/me)
check_jq "session invalid after delete" "$GONE" '.error.code' 'unauthorized'

printf '\n\033[1mResults: %d passed, %d failed\033[0m\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
