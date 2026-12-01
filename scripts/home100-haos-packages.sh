#!/bin/sh
# S26 exception: only initial HAOS Packages, never .storage.
set -eu
umask 077
dir=$(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/config"}}{{.Source}}{{end}}{{end}}' homeassistant)
test "$dir" = /mnt/data/supervisor/homeassistant
file="$dir/configuration.yaml"
test -f "$file" && test ! -L "$file"
test ! -L "$dir/packages"
test ! -e "$dir/packages" || test -d "$dir/packages"
tmp=$(mktemp -d "$dir/.dh-packages.XXXXXX")
changed=0
applied=0
restart_attempted=0
cleanup() {
  rc=$?
  trap - EXIT
  if [ "$rc" -ne 0 ] && [ "$applied" -eq 1 ]; then
    cp -p "$tmp/original" "$tmp/rollback"
    mv -f "$tmp/rollback" "$file"
    if [ "$restart_attempted" -eq 1 ]; then ha core restart --raw-json >/dev/null 2>&1 || :; fi
    echo HOME100_PACKAGES_ROLLBACK
  fi
  rm -f "$tmp/original" "$tmp/new" "$tmp/rollback" "$tmp/rendered"
  rmdir "$tmp"
  exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -p "$file" "$tmp/original"
# Support the conventional block-mapping form only. Never replace existing
# custom Packages declarations or restructure an included/inline mapping.
awk '
function bad() { failed=1; exit 1 }
function add() { print indent "packages: !include_dir_named packages"; inserted=1 }
BEGIN { indent="  " }
/^[[:space:]]*#/ || /^[[:space:]]*$/ { print; next }
/^[^[:space:]]/ {
  if (inside && !packages && !inserted) add()
  inside=0
  if ($0 ~ /^homeassistant[[:space:]]*:/) {
    if (++count>1 || $0 !~ /^homeassistant:[[:space:]]*(#.*)?$/) bad()
    inside=1
    child=0
  } else if ($0 ~ /^["\047]homeassistant["\047][[:space:]]*:/ || $0 ~ /^(\?|---|\.\.\.|%)/) bad()
  print
  next
}
{
  if (inside) {
    if ($0 ~ /^\t/ || $0 ~ /^ +\t/) bad()
    match($0,/^ +/)
    n=RLENGTH
    if (!child) { child=n; indent=substr($0,1,n) }
    if (n<child) bad()
    if (n==child && $0 ~ /^ +(["\047]packages["\047]|<<)[[:space:]]*:/) bad()
    if (n==child && $0 ~ /^ +packages[[:space:]]*:/) {
      if (++packages>1 || $0 !~ /^ +packages: *!include_dir_named +packages[[:space:]]*(#.*)?$/) bad()
    }
  }
  print
}
END {
  if (failed) exit 1
  if (inside && !packages && !inserted) add()
  if (!count) { print ""; print "homeassistant:"; print "  packages: !include_dir_named packages" }
}' "$tmp/original" > "$tmp/rendered" || { echo HOME100_PACKAGES_AMBIGUOUS_YAML; exit 1; }
mkdir -p "$dir/packages"
if ! cmp -s "$tmp/original" "$tmp/rendered"; then
  cp -p "$tmp/original" "$tmp/new"
  cat "$tmp/rendered" > "$tmp/new"
  cmp -s "$file" "$tmp/original" || { echo HOME100_PACKAGES_CONCURRENT_EDIT; exit 1; }
  mv -f "$tmp/new" "$file"
  applied=1
  changed=1
fi
ha core check --raw-json | jq -e '.result=="ok"' >/dev/null
if [ "$changed" -eq 1 ]; then
  restart_attempted=1
  ha core restart --raw-json | jq -e '.result=="ok"' >/dev/null
fi
port=$(ha core info --raw-json | jq -er '.data.port')
n=0
until curl -fsS --max-time 5 "http://127.0.0.1:$port/" >/dev/null; do
  n=$((n+1))
  test "$n" -lt 60
  sleep 2
done
cmp -s "$file" "$tmp/rendered"
applied=0
printf 'HOME100_PACKAGES=PASS changed=%s\n' "$changed"
