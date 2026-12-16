#!/bin/bash
#
# Connection tests run inside the cluster by the cluster-tester Job.
# Exit status: number of failed tests (0 = all passed).

failures=0

run_test() {
    local name="$1"
    shift
    echo "Testing ${name}..."
    if "$@"; then
        echo "${name}: connection successful"
    else
        echo "${name}: connection FAILED"
        failures=$((failures + 1))
    fi
}

# redis-cli exits 0 even when the server answers with an error: check the reply.
# shellcheck disable=SC2329  # called through run_test
redis_ping() {
    [[ "$(redis-cli -h redis.redis.svc.cluster.local -a "$REDIS_PASSWORD" --no-auth-warning PING 2>&1)" == "PONG" ]]
}

run_test MariaDB mariadb -h mariadb.mariadb.svc.cluster.local -u root -p"$MYSQL_ROOT_PASSWORD" -e "SHOW DATABASES;"
run_test PostgreSQL env PGPASSWORD="$POSTGRES_PASSWORD" psql -h postgres.postgres.svc.cluster.local -U postgres -c '\l'
run_test Redis redis_ping

echo "Failed tests: ${failures}"
exit "$failures"
