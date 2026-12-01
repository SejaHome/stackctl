#!/usr/bin/env bash
set -euo pipefail
src=$(cd "$(dirname "$0")/.." && pwd -P)/bin/stackctl
root=$(mktemp -d)
trap 'rm -r -- "$root"' EXIT
mkdir -p "$root/mock" "$root/home" "$root/project/sub" "$root/empty/.git"
unset XDG_CONFIG_HOME STACKCTL_CATALOG_DIR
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
fail() { if "$@" > "$root/error" 2>&1 < /dev/null; then printf 'Expected failure: %s\n' "$*" >&2; exit 1; fi; }
first=1111111111111111111111111111111111111111
second=2222222222222222222222222222222222222222
cd "$root/empty"
printf '%s\n' "$first" > "$root/revision"
bash "$src" install example/stackctl < /dev/null
[[ $(stackctl --version) == "$first" ]]
installed=$(command -v stackctl)
[[ $(sed -n '2p' "$installed") == '# stackctl distribution v1' ]]
[[ $(sed -n '3p' "$installed") == "source_repo='example/stackctl'" ]]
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

# Portable configuration: clean non-interactive install records the default
# catalog directory and leaves the catalog file itself alone.
default_config=$HOME/.config/stackctl/config
[[ -f $default_config ]]
grep -Fx "catalog_dir=$HOME/.config/stackctl" "$default_config"
[[ ! -e $HOME/.config/stackctl/stacks.yaml ]]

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

# Update never creates or rewrites the user configuration.
[[ $(cat "$default_config") == "catalog_dir=$HOME/.config/stackctl" ]]
printf '%s\n' "$first" > "$root/revision"
legacy_home=$root/legacy-home
mkdir -p "$legacy_home/.local/bin"
cp -- "$installed" "$legacy_home/.local/bin/stackctl"
env HOME="$legacy_home" PATH="$legacy_home/.local/bin:$root/mock:$PATH" stackctl update > /dev/null
[[ ! -e $legacy_home/.config/stackctl/config ]]

# Non-interactive install accepts an explicit absolute directory (with a space)
# and does not overwrite an existing catalog.
custom_home=$root/custom-home
custom_dir="$root/custom catalog"
mkdir -p "$custom_home" "$custom_dir"
printf 'stacks: []\n' > "$custom_dir/stacks.yaml"
catalog_before=$(stat -c '%i %y' "$custom_dir/stacks.yaml")
catalog_sum=$(cksum < "$custom_dir/stacks.yaml")
env HOME="$custom_home" bash "$src" install --catalog-dir "$custom_dir" example/stackctl < /dev/null > /dev/null
grep -Fx "catalog_dir=$custom_dir" "$custom_home/.config/stackctl/config"
[[ $(stat -c '%i %y' "$custom_dir/stacks.yaml") == "$catalog_before" ]]
[[ $(cksum < "$custom_dir/stacks.yaml") == "$catalog_sum" ]]

# The explicit option wins over the environment but never overwrites an
# existing configuration; repeated installs keep its inode and timestamp.
config_before=$(stat -c '%i %y' "$custom_home/.config/stackctl/config")
env HOME="$custom_home" STACKCTL_CATALOG_DIR="$root/other" bash "$src" install --catalog-dir "$custom_dir" example/stackctl > /dev/null
[[ $(stat -c '%i %y' "$custom_home/.config/stackctl/config") == "$config_before" ]]
fail env HOME="$custom_home" bash "$src" install --catalog-dir "$root/other" example/stackctl
grep -Fx "catalog_dir=$custom_dir" "$custom_home/.config/stackctl/config"
fail env HOME="$custom_home" bash "$src" install --catalog-dir relative example/stackctl
grep -Fx "catalog_dir=$custom_dir" "$custom_home/.config/stackctl/config"

# The environment variable selects the directory when the option is absent.
env_home=$root/env-home
env_dir="$root/env catalog"
mkdir -p "$env_home"
env HOME="$env_home" STACKCTL_CATALOG_DIR="$env_dir" bash "$src" install example/stackctl < /dev/null > /dev/null
grep -Fx "catalog_dir=$env_dir" "$env_home/.config/stackctl/config"
[[ ! -e $env_dir/stacks.yaml ]]

# Interactive terminal: Enter accepts the shown default catalog file.
prompt_home=$root/prompt-home
mkdir -p "$prompt_home"
printf '\n' | env HOME="$prompt_home" PATH="$HOME/.local/bin:$root/mock:$PATH" \
  script -qec "bash $src install example/stackctl" /dev/null > "$root/prompt.log" 2>&1
grep -F "Default catalog: $prompt_home/.config/stackctl/stacks.yaml" "$root/prompt.log" > /dev/null
grep -Fx "catalog_dir=$prompt_home/.config/stackctl" "$prompt_home/.config/stackctl/config"
[[ ! -e $prompt_home/.config/stackctl/stacks.yaml ]]

# Interactive terminal: an absolute alternative is accepted.
alt_home=$root/alt-home
alt_dir="$root/alt catalog"
mkdir -p "$alt_home"
printf '%s\n' "$alt_dir" | env HOME="$alt_home" PATH="$HOME/.local/bin:$root/mock:$PATH" \
  script -qec "bash $src install example/stackctl" /dev/null > "$root/alt.log" 2>&1
grep -Fx "catalog_dir=$alt_dir" "$alt_home/.config/stackctl/config"
[[ ! -e $alt_dir/stacks.yaml ]]

# A clean environment finds the installed command through PATH only.
[[ $(env -i HOME="$HOME" PATH="$HOME/.local/bin:/usr/bin:/bin" stackctl --version) == "$second" ]]
printf '%s\n' 'PASS: portable catalog configuration (default, prompt, option, environment, preservation)'
