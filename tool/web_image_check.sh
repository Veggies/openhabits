#!/usr/bin/env bash
# Checks that the web app image serves the app and reaches the server:
#
#   1. builds the server and web app images and starts throwaway copies,
#      side by side on their own Docker network
#   2. the page, SQLite's wasm file and a deep link load from the web app
#   3. /api/ reaches the server: signing in and the calendar link work,
#      and the calendar link points back at the web app
#
# Usage: tool/web_image_check.sh   (needs Docker)
set -euo pipefail
cd "$(dirname "$0")/.."

PORT=18081
NET=openhabits-web-check
SERVER=openhabits-web-check-server
WEB=openhabits-web-check-web
BASE="http://localhost:$PORT"

cleanup() {
  docker rm -f "$SERVER" "$WEB" >/dev/null 2>&1 || true
  docker network rm "$NET" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "› Building the server and web app images"
docker build -q -f apps/server/Dockerfile -t openhabits-server:check . >/dev/null
docker build -q -f apps/client/Dockerfile -t openhabits-web:check . >/dev/null
cleanup
docker network create "$NET" >/dev/null
docker run -d --name "$SERVER" --network "$NET" \
  -e OWNER_USERNAME=tester -e OWNER_PASSWORD=testpass123 \
  openhabits-server:check >/dev/null
docker run -d --name "$WEB" --network "$NET" -p "127.0.0.1:$PORT:8081" \
  -e OPENHABITS_SERVER="http://$SERVER:8080" \
  openhabits-web:check >/dev/null

printf "› Waiting for both"
for _ in $(seq 1 40); do
  server=$(docker inspect -f '{{.State.Health.Status}}' "$SERVER")
  web=$(docker inspect -f '{{.State.Health.Status}}' "$WEB")
  [ "$server" = healthy ] && [ "$web" = healthy ] && break
  printf .; sleep 1
done
echo " server $server, web app $web"
if [ "$server" != healthy ] || [ "$web" != healthy ]; then
  docker logs "$SERVER"; docker logs "$WEB"; exit 1
fi

fail() { echo "✗ $1"; docker logs "$WEB" | tail -20; exit 1; }
check() { echo "✓ $1"; }

curl -fsS "$BASE/" | grep -q '<title>OpenHabits</title>' || fail "The page didn't load"
check "The page loads"
type=$(curl -fsS -o /dev/null -w '%{content_type}' "$BASE/sqlite3.wasm")
[ "$type" = application/wasm ] || fail "sqlite3.wasm came back as \"$type\", which browsers won't run"
check "SQLite's wasm file loads as application/wasm"
curl -fsS "$BASE/settings" | grep -q '<title>OpenHabits</title>' || fail "A deep link didn't load the app"
check "A deep link loads the app"
[ "$(curl -fsS "$BASE/api/health")" = ok ] || fail "/api/health didn't reach the server"
check "/api/ reaches the server"

token=$(curl -fsS -X POST -H 'content-type: application/json' \
  -d '{"username":"tester","password":"testpass123","device":"Check"}' \
  "$BASE/api/auth/login" | sed -nE 's/.*"token":"([^"]+)".*/\1/p')
[ -n "$token" ] || fail "Signing in through /api/ didn't work"
check "Signing in works"
link=$(curl -fsS -H "Authorization: Bearer $token" "$BASE/api/calendar-link" |
  sed -nE 's/.*"url":"([^"]+)".*/\1/p')
case "$link" in
  "$BASE/calendar/"*) ;;
  *) fail "The calendar link is \"$link\", not on the web app's address" ;;
esac
curl -fsS "$link" | grep -q BEGIN:VCALENDAR || fail "The calendar link didn't load"
check "The calendar link points at the web app and loads"
# The calendar link is its own password, so it mustn't be in the web app's
# log, where a log collector could read it.
if docker logs "$WEB" 2>&1 | grep -q '/calendar/'; then
  fail "The calendar link shows up in the web app's log"
fi
check "The calendar link stays out of the log"
