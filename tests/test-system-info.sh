#!/usr/bin/env bash

set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname -- "$SCRIPT_DIR")"
SOURCE_SCRIPT="$PROJECT_DIR/scripts/system-info.sh"

TEST_ROOT="$(mktemp -d)"
TEST_PROJECT="$TEST_ROOT/project"
TARGET_SCRIPT="$TEST_PROJECT/scripts/system-info.sh"

PASS_COUNT=0
FAIL_COUNT=0
LAST_EXIT_CODE=0

STDOUT_FILE="$TEST_ROOT/stdout"
STDERR_FILE="$TEST_ROOT/stderr"

cleanup() {
    rm -rf -- "$TEST_ROOT"
}

trap cleanup EXIT

pass() {
    printf 'PASS: %s\n' "$1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    printf 'FAIL: %s\n' "$1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

run_command() {
    "$@" > "$STDOUT_FILE" 2> "$STDERR_FILE"
    LAST_EXIT_CODE=$?
}

assert_exit_code() {
    local expected="$1"
    local description="$2"

    if [[ "$LAST_EXIT_CODE" -eq "$expected" ]]; then
        pass "$description"
    else
        fail "$description (expected: $expected, actual: $LAST_EXIT_CODE)"
    fi
}

assert_file_exists() {
    local file="$1"
    local description="$2"

    if [[ -f "$file" ]]; then
        pass "$description"
    else
        fail "$description"
    fi
}

assert_file_contains() {
    local file="$1"
    local expected="$2"
    local description="$3"

    if grep -Fq -- "$expected" "$file"; then
        pass "$description"
    else
        fail "$description"
    fi
}

assert_file_absent() {
    local file="$1"
    local description="$2"

    if [[ ! -e "$file" ]]; then
        pass "$description"
    else
        fail "$description"
    fi
}

assert_no_temp_files() {
    local directory="$1"
    local description="$2"
    local temp_file

    temp_file="$(find "$directory" -maxdepth 1 \
        -type f -name '.system-info.*' -print -quit)"

    if [[ -z "$temp_file" ]]; then
        pass "$description"
    else
        fail "$description"
    fi
}

printf '===== SYSTEM-INFO TEST SUITE =====\n'

if [[ ! -f "$SOURCE_SCRIPT" ]]; then
    printf 'ERROR: Source script not found: %s\n' "$SOURCE_SCRIPT" >&2
    exit 1
fi

mkdir -p "$TEST_PROJECT/scripts"

if ! cp -- "$SOURCE_SCRIPT" "$TARGET_SCRIPT"; then
    printf 'ERROR: Cannot copy target script.\n' >&2
    exit 1
fi

printf 'Target: %s\n' "$TARGET_SCRIPT"
printf 'Isolation: %s\n\n' "$TEST_ROOT"

# TEST 1: Help
printf '%s\n' '===== ARGUMENT TESTS ====='

run_command bash "$TARGET_SCRIPT" --help
assert_exit_code 0 "Help returns exit code 0"
assert_file_contains "$STDOUT_FILE" "Usage:" "Help displays usage"

# TEST 2: Unknown argument
run_command bash "$TARGET_SCRIPT" --unknown
assert_exit_code 2 "Unknown argument returns exit code 2"
assert_file_contains "$STDERR_FILE" "ERROR:" "Unknown argument reports error"

# TEST 3: Missing output value
run_command bash "$TARGET_SCRIPT" --output
assert_exit_code 2 "Missing output value returns exit code 2"

# TEST 4: Empty output value
run_command bash "$TARGET_SCRIPT" --output ""
assert_exit_code 2 "Empty output value returns exit code 2"

# TEST 5: Duplicate output
run_command bash "$TARGET_SCRIPT" \
    --output "$TEST_ROOT/first.txt" \
    --output "$TEST_ROOT/second.txt"

assert_exit_code 2 "Duplicate output returns exit code 2"
assert_file_absent "$TEST_ROOT/first.txt" "Duplicate output creates no report"

# TEST 6: Nonexistent directory
run_command bash "$TARGET_SCRIPT" \
    --output "$TEST_ROOT/missing/report.txt"

assert_exit_code 1 "Nonexistent directory returns exit code 1"

# TEST 7: Output path is a directory
run_command bash "$TARGET_SCRIPT" --output "$TEST_ROOT"

assert_exit_code 1 "Directory as output returns exit code 1"

# TEST 8: Custom output
printf '\n%s\n' '===== REPORT TESTS ====='

CUSTOM_DIR="$TEST_ROOT/custom output"
CUSTOM_REPORT="$CUSTOM_DIR/system report.txt"

mkdir -p "$CUSTOM_DIR"

run_command bash "$TARGET_SCRIPT" --output "$CUSTOM_REPORT"

assert_exit_code 0 "Custom output returns exit code 0"
assert_file_exists "$CUSTOM_REPORT" "Custom report is created"

# TEST 9: Required report sections
for section in \
    "SYSTEM INFORMATION" \
    "Hostname:" \
    "Operating system:" \
    "Kernel:" \
    "Uptime:" \
    "Current user:" \
    "Disk usage:" \
    "Memory usage:"
do
    assert_file_contains "$CUSTOM_REPORT" \
        "$section" "Report contains $section"
done

# TEST 10: No temporary files after successful execution
assert_no_temp_files "$CUSTOM_DIR" \
    "Temporary files removed after successful execution"

# TEST 11: Default output
DEFAULT_REPORT="$TEST_PROJECT/logs/system-report.txt"

run_command bash "$TARGET_SCRIPT"

assert_exit_code 0 "Default execution returns exit code 0"
assert_file_exists "$DEFAULT_REPORT" "Default report is created"

# TEST 12: Simulated hostname failure
printf '\n%s\n' '===== FAILURE HANDLING TESTS ====='

MOCK_BIN="$TEST_ROOT/mock-bin"
FAILURE_DIR="$TEST_ROOT/failure-output"
FAILURE_REPORT="$FAILURE_DIR/report.txt"

mkdir -p "$MOCK_BIN" "$FAILURE_DIR"

cat > "$MOCK_BIN/hostname" <<'MOCK'
#!/usr/bin/env bash
printf 'Simulated hostname failure\n' >&2
exit 1
MOCK

chmod +x "$MOCK_BIN/hostname"

printf 'ORIGINAL REPORT\n' > "$FAILURE_REPORT"
printf 'ORIGINAL REPORT\n' > "$TEST_ROOT/expected.txt"

PATH="$MOCK_BIN:/usr/bin:/bin" \
    bash "$TARGET_SCRIPT" \
    --output "$FAILURE_REPORT" \
    > "$STDOUT_FILE" \
    2> "$STDERR_FILE"

LAST_EXIT_CODE=$?

assert_exit_code 1 "Hostname failure returns exit code 1"
assert_file_contains "$STDERR_FILE" \
    "Failed to generate system report" \
    "Generation failure is reported"

if cmp -s "$FAILURE_REPORT" "$TEST_ROOT/expected.txt"; then
    pass "Existing report remains unchanged"
else
    fail "Existing report was modified"
fi

assert_no_temp_files "$FAILURE_DIR" \
    "Temporary files removed after generation failure"

# FINAL SUMMARY
printf '\n===== TEST SUMMARY =====\n'
printf 'Passed: %d\n' "$PASS_COUNT"
printf 'Failed: %d\n' "$FAIL_COUNT"
printf 'Total:  %d\n' "$((PASS_COUNT + FAIL_COUNT))"

if [[ "$FAIL_COUNT" -gt 0 ]]; then
    printf 'RESULT: FAILED\n'
    exit 1
fi

printf 'RESULT: PASSED\n'
exit 0
