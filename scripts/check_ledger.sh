#!/usr/bin/env bash

failures=0

# Phase 1: do the required folders and file exist?
check_structure() {
  echo "== Phase 1: Structure =="
  local dir
  for dir in batches scripts tests/sample_batches; do
    if [[ -d "$dir" ]]; then
      echo "[PASS] Directory exists: $dir"
    else
      echo "[FAIL] Missing directory: $dir" >&2
      failures=$((failures + 1))
    fi
  done
  if [[ -f tests/expected_output.txt ]]; then
    echo "[PASS] File exists: tests/expected_output.txt"
  else
    echo "[FAIL] Missing file: tests/expected_output.txt" >&2
    failures=$((failures + 1))
  fi
}

# Phase 2: are the scripts well-formed?
check_scripts() {
  echo "== Phase 2: Script hygiene & syntax =="
  local script first_line
  for script in scripts/*.sh; do
    [[ -e "$script" ]] || continue

    first_line=$(head -n 1 "$script")
    if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
      echo "[PASS] $script has a valid shebang"
    else
      echo "[FAIL] $script has a bad or missing shebang" >&2
      failures=$((failures + 1))
    fi

    if [[ -x "$script" ]]; then
      echo "[PASS] $script is executable"
    else
      echo "[FAIL] $script is not executable" >&2
      failures=$((failures + 1))
    fi

    if bash -n "$script"; then
      echo "[PASS] $script has no syntax errors"
    else
      echo "[FAIL] $script has syntax errors" >&2
      failures=$((failures + 1))
    fi
  done
}

# Phase 3: look for leaked secrets
check_secrets() {
  echo "== Phase 3: Secret scan =="
  local matches
  matches=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches scripts 2>/dev/null)
  if [[ -n "$matches" ]]; then
    echo "[FAIL] Possible secret found:" >&2
    echo "$matches" >&2
    failures=$((failures + 1))
  else
    echo "[PASS] No secrets found"
  fi
}

# Phase 4: is every CSV row valid?
check_batches() {
  echo "== Phase 4: CSV schema validation =="
  local file line_no tx_id category status amount extra
  for file in batches/*.csv; do
    [[ -e "$file" ]] || continue

    if [[ ! -s "$file" ]]; then
      echo "[FAIL] $file is empty" >&2
      failures=$((failures + 1))
      continue
    fi

    line_no=0
    while IFS=, read -r tx_id category status amount extra; do
      line_no=$((line_no + 1))

      if [[ -z "$tx_id" || -z "$category" || -z "$status" || -z "$amount" || -n "$extra" ]]; then
        echo "[FAIL] $file line $line_no: must have exactly 4 columns" >&2
        failures=$((failures + 1))
        continue
      fi

      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        echo "[FAIL] $file line $line_no: bad status '$status'" >&2
        failures=$((failures + 1))
      fi

      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        echo "[FAIL] $file line $line_no: bad amount '$amount'" >&2
        failures=$((failures + 1))
      fi
    done < "$file"
    echo "[INFO] Checked $file"
  done
}

# Phase 5: does the generator still produce the expected report?
check_functional_test() {
  echo "== Phase 5: Functional test =="
  if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    echo "[PASS] Report matches expected output"
  else
    echo "[FAIL] Report differs from tests/expected_output.txt" >&2
    failures=$((failures + 1))
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
else
  echo "RESULT: $failures CHECK(S) FAILED!" >&2
  exit 1
fi
