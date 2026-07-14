#!/usr/bin/env bash
# shellcheck disable=SC2317

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
COMMAND="$PROJECT_ROOT/bin/codex-worktree"
ORIGINAL_PATH="$PATH"
PASSED=0
FAILED=0

fail() {
  echo "    $*" >&2
  return 1
}

assert_eq() {
  [[ "$1" == "$2" ]] || fail "expected '$2', got '$1'"
}

assert_contains() {
  [[ "$1" == *"$2"* ]] || fail "expected output to contain '$2', got '$1'"
}

setup_case() {
  CASE_ROOT="$(mktemp -d)"
  CASE_ROOT="$(cd "$CASE_ROOT" && pwd -P)"
  REPO="$CASE_ROOT/example"
  MOCK_BIN="$CASE_ROOT/bin"
  CODEX_LOG="$CASE_ROOT/codex.log"
  export CODEX_LOG

  mkdir -p "$REPO" "$MOCK_BIN"
  git -C "$REPO" init -q
  git -C "$REPO" symbolic-ref HEAD refs/heads/main
  git -C "$REPO" config user.name Test
  git -C "$REPO" config user.email test@example.com
  echo initial > "$REPO/README.md"
  git -C "$REPO" add README.md
  git -C "$REPO" commit -qm initial

cat > "$MOCK_BIN/codex" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CODEX_LOG"
index=1
for argument in "$@"; do
  printf '%s' "$argument" > "$CODEX_LOG.$index"
  index=$((index + 1))
done
exit "${CODEX_EXIT:-0}"
EOF
  chmod +x "$MOCK_BIN/codex"
  export PATH="$MOCK_BIN:$ORIGINAL_PATH"
}

teardown_case() {
  rm -rf "$CASE_ROOT"
}

test_new_branch_and_forwarded_args() {
  (cd "$REPO" && "$COMMAND" feat/login -- -m gpt-5 "Build login")

  expected_path="$CASE_ROOT/example-feat-login"
  assert_eq "$(git -C "$expected_path" symbolic-ref --short HEAD)" "feat/login"
  mapfile_output="$(cat "$CODEX_LOG")"
  assert_eq "$mapfile_output" "-C
$expected_path
-m
gpt-5
Build login"
}

test_explicit_base_and_path() {
  git -C "$REPO" branch develop
  custom="$CASE_ROOT/custom-tree"
  (cd "$REPO" && "$COMMAND" --base develop --path "$custom" feat/from-develop)

  assert_eq "$(git -C "$custom" merge-base HEAD develop)" "$(git -C "$REPO" rev-parse develop)"
  assert_eq "$(sed -n '2p' "$CODEX_LOG")" "$custom"
}

test_reuses_existing_worktree() {
  existing="$CASE_ROOT/already-here"
  git -C "$REPO" worktree add -q -b feat/existing "$existing" main
  (cd "$REPO" && "$COMMAND" feat/existing)

  assert_eq "$(cat "$CODEX_LOG.2")" "$existing"
}

test_attaches_existing_local_branch() {
  git -C "$REPO" branch feat/local
  (cd "$REPO" && "$COMMAND" feat/local)

  tree="$CASE_ROOT/example-feat-local"
  assert_eq "$(git -C "$tree" symbolic-ref --short HEAD)" "feat/local"
}

test_prefers_origin_head_for_new_branch() {
  remote="$CASE_ROOT/remote.git"
  git init -q --bare "$remote"
  git -C "$REPO" remote add origin "$remote"
  git -C "$REPO" checkout -qb develop
  echo develop >> "$REPO/README.md"
  git -C "$REPO" commit -qam develop
  git -C "$REPO" push -q origin main develop
  git -C "$REPO" checkout -q main
  git -C "$REPO" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop

  (cd "$REPO" && "$COMMAND" feat/origin-head)
  tree="$CASE_ROOT/example-feat-origin-head"
  assert_eq "$(git -C "$tree" rev-parse HEAD)" "$(git -C "$REPO" rev-parse origin/develop)"
}

test_tracks_existing_remote_branch() {
  remote="$CASE_ROOT/remote.git"
  git init -q --bare "$remote"
  git -C "$REPO" remote add origin "$remote"
  git -C "$REPO" checkout -qb feat/remote
  echo remote >> "$REPO/README.md"
  git -C "$REPO" commit -qam remote
  git -C "$REPO" push -q -u origin feat/remote
  git -C "$REPO" checkout -q main
  git -C "$REPO" branch -D feat/remote >/dev/null

  (cd "$REPO" && "$COMMAND" feat/remote)
  tree="$CASE_ROOT/example-feat-remote"
  assert_eq "$(git -C "$tree" rev-parse --abbrev-ref '@{upstream}')" "origin/feat/remote"
}

test_rejects_non_repository() {
  if output="$(cd "$CASE_ROOT" && "$COMMAND" feat/nope 2>&1)"; then
    fail "command unexpectedly succeeded outside a repository"
  fi
  assert_contains "$output" "inside a Git repository"
}

test_rejects_occupied_path() {
  occupied="$CASE_ROOT/occupied"
  mkdir "$occupied"
  if output="$(cd "$REPO" && "$COMMAND" --path "$occupied" feat/nope 2>&1)"; then
    fail "command unexpectedly accepted an occupied path"
  fi
  assert_contains "$output" "is not a registered worktree"
}

test_missing_codex_does_not_mutate_git() {
  before="$(git -C "$REPO" branch --format='%(refname)')"
  if output="$(cd "$REPO" && PATH=/usr/bin:/bin "$COMMAND" feat/no-codex 2>&1)"; then
    fail "command unexpectedly succeeded without Codex"
  fi
  assert_contains "$output" "codex is required"
  assert_eq "$(git -C "$REPO" branch --format='%(refname)')" "$before"
  [[ ! -e "$CASE_ROOT/example-feat-no-codex" ]] || fail "worktree was created without Codex"
}

test_rejects_unsupported_git_without_mutation() {
  real_git="$(PATH="$ORIGINAL_PATH" command -v git)"
  cat > "$MOCK_BIN/git" <<'EOF'
#!/usr/bin/env bash
if [[ "${1:-}" == --version ]]; then
  echo "git version 2.35.8"
  exit 0
fi
exec "$REAL_GIT" "$@"
EOF
  chmod +x "$MOCK_BIN/git"
  export REAL_GIT="$real_git"

  before="$("$real_git" -C "$REPO" branch --format='%(refname)')"
  if output="$(cd "$REPO" && "$COMMAND" feat/old-git 2>&1)"; then
    fail "command unexpectedly accepted unsupported Git"
  fi
  assert_contains "$output" "Git 2.36 or newer is required"
  assert_eq "$("$real_git" -C "$REPO" branch --format='%(refname)')" "$before"
  [[ ! -e "$CASE_ROOT/example-feat-old-git" ]] || fail "worktree was created with unsupported Git"
}

test_returns_codex_exit_status() {
  export CODEX_EXIT=42
  set +e
  (cd "$REPO" && "$COMMAND" feat/status)
  status=$?
  set -e
  unset CODEX_EXIT
  assert_eq "$status" "42"
}

test_rejects_dangling_symlink_path() {
  occupied="$CASE_ROOT/dangling"
  ln -s "$CASE_ROOT/missing" "$occupied"
  if output="$(cd "$REPO" && "$COMMAND" --path "$occupied" feat/nope 2>&1)"; then
    fail "command unexpectedly accepted a dangling symlink"
  fi
  assert_contains "$output" "is not a registered worktree"
}

test_reuses_worktree_with_newline_in_path() {
  existing="$CASE_ROOT/line
break"
  git -C "$REPO" worktree add -q -b feat/newline "$existing" main
  (cd "$REPO" && "$COMMAND" feat/newline)

  assert_eq "$(cat "$CODEX_LOG.2")" "$existing"
}

test_rejects_invalid_branch_and_base() {
  if output="$(cd "$REPO" && "$COMMAND" 'bad..branch' 2>&1)"; then
    fail "command unexpectedly accepted an invalid branch"
  fi
  assert_contains "$output" "invalid branch name"

  if output="$(cd "$REPO" && "$COMMAND" --base missing feat/no-base 2>&1)"; then
    fail "command unexpectedly accepted an invalid base"
  fi
  assert_contains "$output" "does not resolve to a commit"
}

test_help_and_version() {
  assert_contains "$("$COMMAND" --help)" "Usage: codex-worktree"
  assert_eq "$("$COMMAND" --version)" "codex-worktree 0.1.0"
}

test_local_installer() {
  prefix="$(mktemp -d)"
  trap 'rm -rf "$prefix"' EXIT

  PREFIX="$prefix" "$PROJECT_ROOT/install.sh" >/dev/null
  [[ -x "$prefix/bin/codex-worktree" ]] || fail "installer did not create an executable"
  assert_eq "$("$prefix/bin/codex-worktree" --version)" "codex-worktree 0.1.0"
}

test_remote_installer_and_checksum_failure() {
  prefix="$(mktemp -d)"
  fixture_dir="$(mktemp -d)"
  trap 'rm -rf "$prefix" "$fixture_dir"' EXIT

  cp "$COMMAND" "$fixture_dir/codex-worktree"
  if command -v shasum >/dev/null 2>&1; then
    fixture_hash="$(shasum -a 256 "$fixture_dir/codex-worktree" | awk '{print $1}')"
  else
    fixture_hash="$(sha256sum "$fixture_dir/codex-worktree" | awk '{print $1}')"
  fi

  cat > "$fixture_dir/curl" <<'EOF'
#!/usr/bin/env bash
while (( $# > 0 )); do
  case "$1" in
    -o) destination="$2"; shift 2 ;;
    http*) url="$1"; shift ;;
    *) shift ;;
  esac
done
case "$url" in
  */codex-worktree) cp "$FIXTURE_COMMAND" "$destination" ;;
  */codex-worktree.sha256) printf '%s  codex-worktree\n' "$FIXTURE_HASH" > "$destination" ;;
  *) exit 22 ;;
esac
EOF
  chmod +x "$fixture_dir/curl"

  PREFIX="$prefix" PATH="$fixture_dir:$ORIGINAL_PATH" \
    FIXTURE_COMMAND="$fixture_dir/codex-worktree" FIXTURE_HASH="$fixture_hash" \
    /bin/bash -s < "$PROJECT_ROOT/install.sh" >/dev/null
  assert_eq "$("$prefix/bin/codex-worktree" --version)" "codex-worktree 0.1.0"

  before_hash="$fixture_hash"
  if PREFIX="$prefix" PATH="$fixture_dir:$ORIGINAL_PATH" \
    FIXTURE_COMMAND="$fixture_dir/codex-worktree" FIXTURE_HASH=invalid \
    /bin/bash -s < "$PROJECT_ROOT/install.sh" >/dev/null 2>&1; then
    fail "remote installer unexpectedly accepted an invalid checksum"
  fi
  if command -v shasum >/dev/null 2>&1; then
    installed_hash="$(shasum -a 256 "$prefix/bin/codex-worktree" | awk '{print $1}')"
  else
    installed_hash="$(sha256sum "$prefix/bin/codex-worktree" | awk '{print $1}')"
  fi
  assert_eq "$installed_hash" "$before_hash"
}

run_test() {
  local name="$1"
  local fixture="${2:-false}"
  local status

  set +e
  (
    set -e
    if [[ "$fixture" == true ]]; then
      setup_case
      trap teardown_case EXIT
    fi
    "$name"
  )
  status=$?
  set -e

  if (( status == 0 )); then
    printf 'ok - %s\n' "$name"
    PASSED=$((PASSED + 1))
  else
    printf 'not ok - %s\n' "$name"
    FAILED=$((FAILED + 1))
  fi
}

for test_name in \
  test_new_branch_and_forwarded_args \
  test_explicit_base_and_path \
  test_reuses_existing_worktree \
  test_attaches_existing_local_branch \
  test_prefers_origin_head_for_new_branch \
  test_tracks_existing_remote_branch \
  test_rejects_non_repository \
  test_rejects_occupied_path \
  test_missing_codex_does_not_mutate_git \
  test_rejects_unsupported_git_without_mutation \
  test_returns_codex_exit_status \
  test_rejects_dangling_symlink_path \
  test_reuses_worktree_with_newline_in_path \
  test_rejects_invalid_branch_and_base
do
  run_test "$test_name" true
done

run_test test_help_and_version
run_test test_local_installer
run_test test_remote_installer_and_checksum_failure

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 ))
