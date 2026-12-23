#!/bin/sh
# Runs all tests, or only those given as arguments.
# Usage: [TEST_SHELL="busybox sh"] tests/run.sh [test_file...]

[ $# -gt 0 ] || set -- "$(dirname "$0")"/test_*.sh

failed=0
for test_file in "$@"
do
	echo "$(basename "$test_file") (${TEST_SHELL:-bash})"
	sh "$test_file" || failed=$((failed + 1))
done

if [ "$failed" -gt 0 ]
then
	echo "$failed test file(s) failed"
	exit 1
fi
echo "All tests passed"
