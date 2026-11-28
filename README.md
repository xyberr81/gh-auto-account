# gh-auto-account

You're logged in to `gh` with two GitHub accounts, say personal and work. Every
time you move between their repos you run `gh auth switch` first, or you get a
404 on a private repo.

gh-auto-account removes that step. It's a small bash wrapper that sits in front
of `gh` on your PATH. On each command it works out which of your accounts
belongs to the repo you're in and runs the real `gh` as that account. Your
active account is never changed.

```console
~/code/side-project $ gh pr list      # runs as personal
~/work/api $ gh pr list               # runs as work
```

Because it's on PATH and not a shell hook, the same thing happens for scripts,
editor terminals and coding agents that call `gh`.

## Install

Needs bash 4.4+, git, and `gh` 2.40+ with each account added through
`gh auth login`.

```sh
git clone https://github.com/xyberr81/gh-auto-account ~/.local/share/gh-auto-account
ln -s ~/.local/share/gh-auto-account/bin/gh ~/.local/bin/gh
hash -r && type gh      # should print ~/.local/bin/gh
```

`~/.local/bin` (or wherever you link it) has to come before the real `gh` on
your PATH. The wrapper finds the real one by looking further down PATH.

## How it picks the account

It reads the repo from `-R`/`--repo` if you pass one, otherwise from the
`origin` remote. Then the first rule that matches wins:

1. `GH_TOKEN`, `GITHUB_TOKEN` or `GH_ENTERPRISE_TOKEN` is already set: it
   steps aside.
2. The repo has `git config ghauto.user <login>`.
3. The remote uses an `~/.ssh/config` Host alias and you've set
   `git config --global ghauto.<alias>.user <login>`.
4. You've set `git config --global ghauto.<owner>.user <login>` for the user
   or org that owns the repo.
5. The owner is one of your logins.
6. It tries each account in turn and uses the first one that can read the
   repo, then saves that choice in `~/.cache/gh-auto-account/`.

If nothing matches, or you're not in a repo, `gh` runs as your active account
as usual. `gh auth ...` commands are never touched.

### Set a rule for your work account

Rule 6 is a guess. If both accounts can read a repo (any public repo, or a work
org your personal account also belongs to), it takes whichever account `gh`
lists first, which could be your personal one. Tell it about your work account
so it doesn't have to guess.

If you already use an SSH alias for work remotes:

```sh
# ~/.ssh/config has "Host github-work" and remotes look like git@github-work:acme/api.git
git config --global ghauto.github-work.user work-login
```

Or by org:

```sh
git config --global ghauto.acme.user work-login
```

For a single repo:

```sh
git config ghauto.user personal-login
```

## Check what it does

```console
$ GHAUTO_DEBUG=1 gh pr list
gh-auto-account: github.com/acme/api -> work-login (ssh alias github-work)
```

If a saved guess is wrong, delete `~/.cache/gh-auto-account`, or add a rule.

## Why not direnv or a shell hook?

Setting `GH_TOKEN` per directory with direnv or a `cd` hook works, but only in
your interactive shell, and only in folders you've set up. Anything that runs
`gh` outside that shell (a script, an IDE, an AI agent) gets the wrong account.
Tools like `gwitch` change the global active account, which breaks a second
terminal that's working in the other account's repo at the same time.

This wrapper only sets the token for the one command it runs, and it needs no
setup in each folder.

## Limits

- It only reads `origin`. In a fork where `upstream` is the repo you're
  working on, the account comes from your fork.
- GitHub Enterprise Server works when the host is in your `gh` login list. It
  sets `GH_ENTERPRISE_TOKEN` there and `GH_TOKEN` for github.com and
  `*.ghe.com`.
- It adds a keyring lookup to each `gh` call, and one API request the first
  time it has to guess a repo.

## Tests

```sh
test/run.sh
```

They run against a stub `gh`, so they need no network or login.

## License

MIT
