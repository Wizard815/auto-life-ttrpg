#!/bin/bash
# Builds the sidecar image and checks it end to end: health (no token), a refused request without the token,
# create + advance a world, and that the world is still there after a container restart (the /data volume).
#   bash tools/docker_smoke.sh            (needs Docker; uses port 18095 on 127.0.0.1 and removes what it made)
set -e
cd "$(dirname "$0")/.."
command -v docker >/dev/null || { echo "docker not found"; exit 2; }
IMG=auto-life-sidecar:smoke NAME=auto-life-smoke VOL=auto-life-smoke-data PORT=18095 TOK=smoke-$RANDOM$RANDOM
U=http://127.0.0.1:$PORT
cleanup() { docker rm -f $NAME >/dev/null 2>&1 || true; docker volume rm $VOL >/dev/null 2>&1 || true; }
trap cleanup EXIT
cleanup
docker build -q -f docker/sidecar.Dockerfile -t $IMG . >/dev/null
start() {
	docker run -d --init --name $NAME -e LIFE_TOKEN=$TOK -v $VOL:/data -p 127.0.0.1:$PORT:8095 $IMG >/dev/null
	for _ in $(seq 60); do curl -fs $U/health >/dev/null && return; sleep 1; done
	docker logs $NAME; echo "FAIL: no health"; exit 1
}
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got '$2', want '$3')"; fail=1; fi; }
start
check "health" "$(curl -fs $U/health | python3 -c 'import json,sys; print(json.load(sys.stdin)["ok"])')" True
check "no token is refused" "$(curl -s -o /dev/null -w '%{http_code}' $U/w/smoke/status)" 401
H="X-Life-Token: $TOK"
check "create" "$(curl -fs -X POST -H "$H" -d '{"world":"continent","seed":3}' $U/w/smoke/create | python3 -c 'import json,sys; print(json.load(sys.stdin)["day"])')" 0
check "advance 30 days" "$(curl -fs -X POST -H "$H" -d '{"days":30}' $U/w/smoke/advance | python3 -c 'import json,sys; print(json.load(sys.stdin)["day"])')" 30
check "runs as non-root" "$(docker exec $NAME id -u)" 10001
docker restart $NAME >/dev/null
for _ in $(seq 60); do curl -fs $U/health >/dev/null && break; sleep 1; done
check "world kept after restart" "$(curl -fs -H "$H" $U/w/smoke/status | python3 -c 'import json,sys; print(json.load(sys.stdin)["day"])')" 30
check "no lore in the image" "$(docker run --rm --entrypoint sh $IMG -c 'find /app \( -name "*.lk" -o -name plans.md -o -name CLAUDE.md -o -path "*/private*" \) | wc -l')" 0
docker rm -f $NAME >/dev/null
exit $fail
