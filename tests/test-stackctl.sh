#!/usr/bin/env bash
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd -P)/bin/stackctl
root=$(mktemp -d)
trap 'rm -r -- "$root"' EXIT
mkdir -p "$root/mock" "$root/home" "$root/project/sub" "$root/empty/.git"
export HOME=$root/home STATE=$root SRC=$src
old_make=$(command -v make || true)
export PATH=$HOME/.local/bin:$root/mock:$PATH
cat > "$root/mock/docker" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$STATE/docker.args"
EOF
cat > "$root/mock/curl" <<'EOF'
#!/usr/bin/env bash
set -eu
case ${!#} in
  https://api.github.com/repos/example/stackctl/commits/main) cat "$STATE/revision" ;;
  https://raw.githubusercontent.com/example/stackctl/1111111111111111111111111111111111111111/bin/stackctl) cat "$SRC" ;;
  https://raw.githubusercontent.com/example/stackctl/2222222222222222222222222222222222222222/bin/stackctl) cat "$SRC"; printf '\n# next revision\n' ;;
  https://raw.githubusercontent.com/example/stackctl/3333333333333333333333333333333333333333/bin/stackctl) head -n 4 "$SRC"; printf 'case\n' ;;
  *) exit 22 ;;
esac
EOF
chmod +x "$root/mock/"{docker,curl}
fail() { if "$@" > "$root/error" 2>&1; then printf 'Expected failure: %s\n' "$*" >&2; exit 1; fi; }
first=1111111111111111111111111111111111111111
second=2222222222222222222222222222222222222222
cd "$root/empty"
printf '%s\n' "$first" > "$root/revision"
bash "$src" install example/stackctl
[[ $(stackctl --version) == "$first" ]]
installed=$(command -v stackctl)
before=$(stat -c '%i %y' "$installed")
stackctl update
[[ $(stat -c '%i %y' "$installed") == "$before" ]]
printf '%s\n' "$second" > "$root/revision"
stackctl update
[[ $(stackctl --version) == "$second" ]]
for bad in 3333333333333333333333333333333333333333 4444444444444444444444444444444444444444 invalid; do
  printf '%s\n' "$bad" > "$root/revision"
  fail stackctl update
  [[ $(stackctl --version) == "$second" ]]
done
fail bash "$src" install other/stackctl
fail stackctl status
[[ $(command -v make || true) == "$old_make" && ! -e $root/docker.args ]]

touch "$root/project/compose.yaml"
cd "$root/project/sub"
stackctl up alpha
diff -u <(printf '%s\n' compose --project-directory "$root/project" -f "$root/project/compose.yaml" up -d --no-deps alpha) "$root/docker.args"
stackctl down alpha
diff -u <(printf '%s\n' compose --project-directory "$root/project" -f "$root/project/compose.yaml" down alpha) "$root/docker.args"
rm -- "$root/docker.args"
fail stackctl down -v
touch "$root/project/compose.yml"
fail stackctl status
[[ ! -e $root/docker.args ]]
stackctl -f ../compose.yaml status alpha
diff -u <(printf '%s\n' compose --project-directory "$root/project" -f "$root/project/compose.yaml" ps -a alpha) "$root/docker.args"
printf '%s\n' 'PASS: install/update, preservation, project selection and Compose arguments'
