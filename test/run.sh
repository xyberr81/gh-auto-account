#!/usr/bin/env bash
# Tests for bin/gh against a stub gh. Run: test/run.sh
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WRAPPER=$ROOT/bin/gh
pass=0 fail=0

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# Stub gh: tokens are "tok-<login>"; $T/access/<host>/<owner>/<repo> lists
# the logins that can read that repo. Anything else prints who it ran as.
mkdir -p "$T/stub" "$T/access" "$T/gh"
cat >"$T/stub/gh" <<'STUB'
#!/usr/bin/env bash
if [[ $1 == auth && $2 == token ]]; then
  [[ $6 == ghost ]] && exit 1
  echo "tok-$6"; exit 0
fi
if [[ $1 == api && $2 == --hostname ]]; then
  login=${GH_TOKEN#tok-}
  grep -qx "$login" "$STUB_ACCESS/$3/${4#repos/}" 2>/dev/null; exit
fi
echo "as=${GH_TOKEN:-${GH_ENTERPRISE_TOKEN:-active}}"
STUB
# Stub ssh: knows one alias, "github-work".
cat >"$T/stub/ssh" <<'STUB'
#!/usr/bin/env bash
[[ $2 == github-work ]] && echo "hostname github.com" || echo "hostname $2"
STUB
chmod +x "$T/stub/gh" "$T/stub/ssh"

cat >"$T/gh/hosts.yml" <<'YML'
github.com:
    git_protocol: ssh
    users:
        personal:
        work:
    user: work
ghe.corp.example:
    users:
        corp-me:
    user: corp-me
YML

export PATH="$T/stub:$PATH" GHAUTO_REAL=$T/stub/gh GH_CONFIG_DIR=$T/gh
export XDG_CACHE_HOME=$T/cache STUB_ACCESS=$T/access
export HOME=$T/home GIT_CONFIG_NOSYSTEM=1
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GH_HOST
mkdir -p "$HOME"

access() { mkdir -p "$T/access/$1/${2%/*}"; printf '%s\n' "${@:3}" >"$T/access/$1/$2"; }
repo() {
  local dir=$T/repos/$RANDOM$RANDOM
  git init -q "$dir" && git -C "$dir" remote add origin "$1"
  echo "$dir"
}
check() { # name, expected, dir, args...
  local name=$1 want=$2 dir=$3 got
  shift 3
  got=$(cd "$dir" && "$WRAPPER" "$@" 2>&1)
  if [[ $got == "$want" ]]; then pass=$((pass + 1))
  else fail=$((fail + 1)); printf 'FAIL %s\n  want: %s\n  got:  %s\n' "$name" "$want" "$got"; fi
}

check "owner is a login (ssh)" as=tok-personal "$(repo git@github.com:personal/app.git)" pr list
check "owner is a login (https)" as=tok-work "$(repo https://github.com/work/app)" pr list
check "owner match ignores case" as=tok-personal "$(repo https://github.com/Personal/app.git)" pr list
check "not a repo: active account" as=active "$T" pr list
check "auth passes through" as=active "$(repo git@github.com:personal/app.git)" auth status
GH_TOKEN=mine check "existing GH_TOKEN wins" as=mine "$(repo git@github.com:personal/app.git)" pr list

access github.com acme/secret work
d=$(repo git@github.com:acme/secret.git)
check "probe finds the account that can read it" as=tok-work "$d" pr list
if [[ $(<"$XDG_CACHE_HOME/gh-auto-account/github.com/acme/secret") == work ]]; then pass=$((pass + 1))
else fail=$((fail + 1)); echo "FAIL probe result is cached"; fi
rm "$T/access/github.com/acme/secret"
check "cache used without probing" as=tok-work "$d" pr list

access github.com acme/public personal work
check "probe takes the first that can read it" as=tok-personal "$(repo git@github.com:acme/public.git)" pr list
check "nobody can read it: active account" as=active "$(repo git@github.com:acme/hidden.git)" pr list

d=$(repo git@github-work:acme/public.git)
check "ssh alias resolves to real host" as=tok-personal "$d" pr list
git config --global ghauto.github-work.user work
check "ssh alias rule beats probing" as=tok-work "$d" pr list
git config --global ghauto.acme.user work
check "owner rule" as=tok-work "$(repo https://github.com/acme/public)" pr list
git -C "$d" config ghauto.user personal
check "per-repo rule beats alias rule" as=tok-personal "$d" pr list
check "-R ignores per-repo rule" as=tok-work "$d" pr list -R acme/other
check "-R owner match" as=tok-personal "$d" pr list -R personal/x
check "--repo= form" as=tok-personal "$d" pr list --repo=personal/x
check "-R HOST/OWNER/REPO" as=tok-corp-me "$d" pr list -R ghe.corp.example/corp-me/x
git config --global --unset ghauto.github-work.user
git config --global --unset ghauto.acme.user

check "enterprise host uses GH_ENTERPRISE_TOKEN" as=tok-corp-me "$(repo git@ghe.corp.example:corp-me/x.git)" pr list
check "ssh:// url with port" as=tok-work "$(repo ssh://git@github.com:22/work/app.git)" pr list
git config --global ghauto.acme.user ghost
check "configured login not signed in: active" as=active "$(repo https://github.com/acme/public)" pr list
git config --global --unset ghauto.acme.user

d=$(repo git@github.com:personal/app.git)
got=$(cd "$d" && GHAUTO_DEBUG=1 "$WRAPPER" pr list 2>&1 >/dev/null)
if [[ $got == "gh-auto-account: github.com/personal/app -> personal (owner is a login)" ]]; then pass=$((pass + 1))
else fail=$((fail + 1)); echo "FAIL debug line: $got"; fi

# Finds the real gh on PATH, skipping itself even through a symlink.
mkdir -p "$T/front"; ln -s "$WRAPPER" "$T/front/gh"
got=$(cd "$T" && PATH="$T/front:$PATH" env -u GHAUTO_REAL "$T/front/gh" pr list 2>&1)
if [[ $got == as=active ]]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL find real gh: $got"; fi

echo "$pass passed, $fail failed"
[[ $fail -eq 0 ]]
