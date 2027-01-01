#!/usr/bin/env bash
# Runs every plugin's tests in throwaway containers, one plugin at a time. Needs only Docker.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
image=redmine-plugins-test:6.1.7
run="redmine-plugins-test-$$"

cleanup() {
  docker rm -fv "$run-db" "$run-app" >/dev/null 2>&1 || true
  docker network rm "$run" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# The official image has neither the test gems nor a compiler. Cached after the first run.
docker build -q -t "$image" - >/dev/null <<'DOCKERFILE'
FROM redmine:6.1.7
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential libpq-dev libyaml-dev \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /usr/src/redmine
RUN printf 'test:\n  adapter: postgresql\n  host: db\n  database: redmine_test\n  username: postgres\n  encoding: utf8\n' > config/database.yml \
 && bundle config set --local without development \
 && bundle install --jobs 4
DOCKERFILE

# No password: the database has no published port and is removed with the run.
docker network create "$run" >/dev/null
docker run -d --name "$run-db" --network "$run" --network-alias db \
  -e POSTGRES_HOST_AUTH_METHOD=trust postgres:16 >/dev/null
for _ in $(seq 60); do
  docker exec "$run-db" pg_isready -q -h 127.0.0.1 && break
  sleep 1
done

status=0
for init in "$here"/*/init.rb; do
  plugin="$(basename "$(dirname "$init")")"
  echo "== $plugin"
  docker run --rm --name "$run-app" --network "$run" -e RAILS_ENV=test -e PLUGIN="$plugin" \
    -v "$here/$plugin:/usr/src/redmine/plugins/$plugin:ro" \
    --entrypoint bash "$image" -c '
      bin/rails db:drop db:create db:migrate >/dev/null || exit 1
      bin/rails redmine:plugins:migrate >/dev/null || exit 1
      bin/rails redmine:plugins:test NAME="$PLUGIN"
    ' || status=1
done
exit $status
