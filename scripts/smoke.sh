#!/usr/bin/env bash
# End-to-end smoke test as a reviewer would run it: fresh clone, docker only.
#   scripts/smoke.sh [git-ref]      (default: HEAD)
# Needs bash, git, curl and Docker. Port 4000 must be free.
set -euo pipefail

REPO="$(git -C "$(dirname "$0")/.." rev-parse --show-toplevel)"
REF="${1:-HEAD}"
WORK="$(mktemp -d)"
PROJECT="pigeon-smoke-$$"
URL="http://localhost:4000"

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
fail() { printf '\033[31mFAIL: %s\033[0m\n' "$*"; exit 1; }

cleanup() {
  step "cleanup"
  (cd "$WORK/app" 2>/dev/null && docker compose -p "$PROJECT" down -v --remove-orphans >/dev/null 2>&1) || true
  rm -rf "$WORK"
}
trap cleanup EXIT

wait_healthy() {
  for _ in $(seq 1 120); do
    curl -fsS "$URL/health" >/dev/null 2>&1 && return 0
    sleep 2
  done
  fail "app did not become healthy"
}

post() {
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -H 'content-type: application/json' -d "$1" "$URL/events")
  [[ "$code" == 202 ]] || fail "POST /events returned $code for $1"
}

step "clone $REF into $WORK/app"
git clone -q "$REPO" "$WORK/app"
git -C "$WORK/app" checkout -q "$REF"
cd "$WORK/app"

step "docker compose up --build"
START=$(date +%s)
docker compose -p "$PROJECT" up -d --build
wait_healthy
echo "healthy after $(( $(date +%s) - START ))s"

step "protocol: POST /events, GET results"
post '{"type":"race","race_id":"SMOKE-1","release_at":"2026-06-01T07:00:00Z","entries":[{"ring":"SMOKE-A","loft_id":"L1"}],"distances_m":{"L1":120000}}'
post '{"type":"arrival","timer_id":"SMOKE-T","seq":1,"race_id":"SMOKE-1","ring":"SMOKE-A","clock":"2026-06-01T09:00:00Z"}'
post '{"type":"arrival","timer_id":"SMOKE-T","seq":1,"race_id":"SMOKE-1","ring":"SMOKE-A","clock":"2026-06-01T09:00:00Z"}'
EXPECTED='[{"ring":"SMOKE-A","speed_m_per_min":1000.00}]'
ACTUAL=$(curl -fsS "$URL/races/SMOKE-1/results")
[[ "$ACTUAL" == "$EXPECTED" ]] || fail "results: expected $EXPECTED, got $ACTUAL"
echo "results: $ACTUAL"

step "persistence: down, up, same results"
docker compose -p "$PROJECT" down
docker compose -p "$PROJECT" up -d
wait_healthy
ACTUAL=$(curl -fsS "$URL/races/SMOKE-1/results")
[[ "$ACTUAL" == "$EXPECTED" ]] || fail "after restart: expected $EXPECTED, got $ACTUAL"
echo "results after restart: $ACTUAL"

step "simulator: wait for a finished season, then verify"
for _ in $(seq 1 90); do
  docker compose -p "$PROJECT" logs simulator 2>/dev/null | grep -q "season 1 finished" && break
  sleep 2
done
docker compose -p "$PROJECT" logs simulator | grep -q "season 1 finished" || { docker compose -p "$PROJECT" logs --tail 60 simulator app; fail "simulator did not finish a season"; }
docker compose -p "$PROJECT" run --rm test mix pigeon.verify

step "tests"
docker compose -p "$PROJECT" run --rm test

step "OK: everything passed in $(( $(date +%s) - START ))s"
