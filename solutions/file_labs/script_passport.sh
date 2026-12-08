#!/usr/bin/env bash

mkdir -p PASSPORT/log PASSPORT/tmp

date > PASSPORT/tmp/host.tmp
hostname >> PASSPORT/tmp/host.tmp

whoami > PASSPORT/tmp/user.tmp
who >> PASSPORT/tmp/user.tmp

pwd > PASSPORT/tmp/files.tmp
ls -l >> PASSPORT/tmp/files.tmp

{
echo "=== Host information ==="
cat PASSPORT/tmp/host.tmp
echo "=== User information ==="
cat PASSPORT/tmp/user.tmp
echo "=== Files information ==="
cat PASSPORT/tmp/files.tmp
} > PASSPORT/passport.txt

echo "Script was started $(date)" >> PASSPORT/log/report.log
find PASSPORT -type f -name "*.tmp" -delete

