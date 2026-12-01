#!/usr/bin/env bash
# Focal proof for the explicit catalog mode: selection, arguments, precedence
# and rejection without calling Docker. Compose is simulated by a mock.
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd -P)/bin/stackctl
root=$(mktemp -d)
trap 'rm -r -- "$root"' EXIT
mkdir -p "$root"/{mock,home,outside,inside,a,b,cat,cat2,cat3,empty,project/sub}
unset XDG_CONFIG_HOME STACKCTL_CATALOG_DIR COMPOSE_FILE COMPOSE_PROJECT_NAME COMPOSE_PROFILES
export HOME=$root/home STATE=$root SRC=$src
export PATH=$root/mock:$PATH

cat > "$root/mock/docker" <<'EOF'
#!/usr/bin/env bash
{
  printf 'cwd=%s\n' "$PWD"
  printf 'args='
  printf '<%s>' "$@"
  printf '\n'
  printf 'COMPOSE_FILE=%s\n' "${COMPOSE_FILE-<unset>}"
  printf 'COMPOSE_PROJECT_NAME=%s\n' "${COMPOSE_PROJECT_NAME-<unset>}"
} >> "$STATE/docker.log"
EOF
chmod +x "$root/mock/docker"

printf 'services: {}\n' > "$root/a/compose.yaml"
printf 'services: {}\n' > "$root/b/compose.yaml"
printf 'ALPHA=1\n' > "$root/a/alpha.env"
printf 'services: {}\n' > "$root/project/compose.yaml"

cat > "$root/cat/stacks.yaml" <<EOF
# Catálogo de prova.
stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    env: $root/a/alpha.env
    enabled: true
  - id: beta
    compose: $root/b/compose.yaml
    enabled: false
EOF
cat > "$root/cat2/stacks.yaml" <<EOF
stacks:
  - id: gamma
    compose: $root/a/compose.yaml
    enabled: true
EOF
cat > "$root/cat3/stacks.yaml" <<EOF
stacks: []
EOF
mkdir -p "$HOME/.config/stackctl"
printf 'catalog_dir=%s\n' "$root/cat" > "$HOME/.config/stackctl/config"
catalog_sum=$(cksum < "$root/cat/stacks.yaml")

fail() { if "$@" > "$root/out" 2>&1 < /dev/null; then printf 'Expected failure: %s\n' "$*" >&2; exit 1; fi; }
reset_log() { : > "$root/docker.log"; }
assert_no_docker() {
  [[ ! -s $root/docker.log ]] || { printf 'Docker was called unexpectedly:\n' >&2; cat "$root/docker.log" >&2; exit 1; }
}
args_line() { sed -n 's/^args=//p' "$root/docker.log"; }
calls() { grep -c '^cwd=' "$root/docker.log" || true; }
assert_only_alpha_up() {
  diff -u <(printf '%s\n' \
    "<compose><--project-directory><$root/a><--project-name><alpha><-f><$root/a/compose.yaml><--env-file><$root/a/alpha.env><up><-d>") \
    <(args_line)
  grep -Fx "cwd=$root/a" "$root/docker.log" > /dev/null
  grep -Fx 'COMPOSE_FILE=<unset>' "$root/docker.log" > /dev/null
  grep -Fx 'COMPOSE_PROJECT_NAME=<unset>' "$root/docker.log" > /dev/null
}

cd "$root/outside"
reset_log

# Listing is read-only and shows every stack with its enabled flag.
bash "$src" stack --catalog "$root/cat" list > "$root/list"
diff -u <(printf 'alpha\ttrue\nbeta\tfalse\n') "$root/list"
assert_no_docker

# An individual command ignores enabled and runs from the caller's directory.
bash "$src" stack --catalog "$root/cat" up beta
[[ $(calls) == 1 ]]
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/b><--project-name><beta><-f><$root/b/compose.yaml><up><-d>") \
  <(args_line)
grep -Fx "cwd=$root/b" "$root/docker.log" > /dev/null

# A batch shows targets and operates only enabled stacks.
reset_log
bash "$src" stack --catalog "$root/cat" up --enabled > "$root/batch.out" 2>&1
grep -Fx 'stackctl: targets: alpha' "$root/batch.out" > /dev/null
[[ $(calls) == 1 ]]
assert_only_alpha_up

# Service names come from Compose, only after -- and for a single ID.
reset_log
bash "$src" stack --catalog "$root/cat" up alpha -- web worker.1
[[ $(calls) == 1 ]]
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/a><--project-name><alpha><-f><$root/a/compose.yaml><--env-file><$root/a/alpha.env><up><-d><--no-deps><web><worker.1>") \
  <(args_line)

# status carries the same stable project and cwd, independent of the caller.
reset_log
cd "$root/inside"
bash "$src" stack --catalog "$root/cat" status alpha
[[ $(calls) == 1 ]]
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/a><--project-name><alpha><-f><$root/a/compose.yaml><--env-file><$root/a/alpha.env><ps><-a>") \
  <(args_line)
grep -Fx "cwd=$root/a" "$root/docker.log" > /dev/null

# down never asks for volume removal.
reset_log
bash "$src" stack --catalog "$root/cat" down beta
[[ $(calls) == 1 ]]
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/b><--project-name><beta><-f><$root/b/compose.yaml><down>") \
  <(args_line)

# Precedence: option, then environment, then the config file.
reset_log
cd "$root/outside"
bash "$src" stack list > "$root/prec.config"
diff -u <(printf 'alpha\ttrue\nbeta\tfalse\n') "$root/prec.config"
STACKCTL_CATALOG_DIR=$root/cat2 bash "$src" stack list > "$root/prec.env"
diff -u <(printf 'gamma\ttrue\n') "$root/prec.env"
STACKCTL_CATALOG_DIR=$root/cat2 bash "$src" stack --catalog "$root/cat" list > "$root/prec.option"
diff -u <(printf 'alpha\ttrue\nbeta\tfalse\n') "$root/prec.option"
bash "$src" stack --catalog "$root/cat3" list > "$root/prec.empty"
[[ ! -s $root/prec.empty ]]
assert_no_docker

# A malformed catalog fails before any Docker call.
mkdir -p "$root/bad"
bad_case() {
  local name=$1 body=$2
  printf '%s\n' "$body" > "$root/bad/stacks.yaml"
  reset_log
  fail bash "$src" stack --catalog "$root/bad" up --enabled
  assert_no_docker
  printf 'ok: %s\n' "$name" >&2
}
bad_case tabs "$(printf 'stacks:\n\t- id: alpha')"
bad_case unknown-key "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    service: web"
bad_case duplicate-id "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
  - id: alpha
    compose: $root/b/compose.yaml"
bad_case duplicate-project-explicit "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    project: shared
  - id: beta
    compose: $root/b/compose.yaml
    project: shared"
bad_case duplicate-project-default "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    project: beta
  - id: beta
    compose: $root/b/compose.yaml"
bad_case relative-compose "stacks:
  - id: alpha
    compose: compose.yaml"
bad_case absent-compose "stacks:
  - id: alpha
    compose: $root/b/missing.yaml"
bad_case absent-env "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    env: $root/a/missing.env"
bad_case bad-enabled "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    enabled: yes"
bad_case duplicate-key "stacks:
  - id: alpha
    compose: $root/a/compose.yaml
    compose: $root/b/compose.yaml"
bad_case quoted-value "stacks:
  - id: alpha
    compose: '$root/a/compose.yaml'"
bad_case missing-section "id: alpha"
bad_case empty-item "stacks:
  -"
bad_case no-id "stacks:
  - compose: $root/a/compose.yaml"
bad_case unknown-key-no-docker "stacks:
  - id: alpha
    compose: \$\(touch $root/marker\)
    enabled: true"
[[ ! -e $root/marker ]]
rm -f "$root/bad/stacks.yaml"
reset_log
fail bash "$src" stack --catalog "$root/bad" list
assert_no_docker

# Invalid selections fail before Docker, including ambiguous ones.
reset_log
fail bash "$src" stack --catalog "$root/cat" up missing
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up alpha alpha
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up alpha --enabled
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up alpha beta -- web
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" down alpha -- web
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" down --enabled -- web
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up --enabled --
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" list alpha
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up alpha -- 'bad/service'
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up --enabled extra
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" restart alpha
assert_no_docker
fail bash "$src" stack --catalog "$root/cat" up --bogus alpha
assert_no_docker

# No configured catalog: the caller's directory is never searched.
(
  cd "$root/a"
  env -u STACKCTL_CATALOG_DIR HOME="$root/empty-home" bash "$src" stack list
) > "$root/nocat" 2>&1 && { printf 'Expected failure without catalog\n' >&2; exit 1; }
grep -F 'no catalog configured' "$root/nocat" > /dev/null
assert_no_docker
reset_log
fail bash "$src" stack --catalog cat list
assert_no_docker
fail env STACKCTL_CATALOG_DIR=cat bash "$src" stack list
assert_no_docker

# Existing local mode and -f remain unchanged; the catalog is ignored.
cd "$root/project/sub"
reset_log
bash "$src" up web
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/project><-f><$root/project/compose.yaml><up><-d><--no-deps><web>") \
  <(args_line)
grep -Fx "cwd=$root/project" "$root/docker.log" > /dev/null
reset_log
bash "$src" -f ../compose.yaml status web
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/project><-f><$root/project/compose.yaml><ps><-a><web>") \
  <(args_line)
reset_log
bash "$src" down web
diff -u <(printf '%s\n' \
  "<compose><--project-directory><$root/project><-f><$root/project/compose.yaml><down><web>") \
  <(args_line)

# The catalog is never written by any operation above.
[[ $(cksum < "$root/cat/stacks.yaml") == "$catalog_sum" ]]
printf '%s\n' 'PASS: catalog mode (list, individual/batch, services, precedence, validation, local-mode regression)'
