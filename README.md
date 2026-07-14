# codex-worktree

`codex-worktree` creates or reuses a Git worktree and launches the [Codex CLI](https://github.com/openai/codex) inside it. It gives each task an isolated branch and directory without making you manually coordinate `git worktree` and `codex -C`.

This is an unofficial community project and is not affiliated with or endorsed by OpenAI.

## Requirements

- Bash 3.2 or newer
- Git 2.36 or newer
- Codex CLI available as `codex`

## Install

Install the latest release into `~/.local/bin`:

```sh
curl -fsSL https://raw.githubusercontent.com/sunny36/codex-worktree/v0.1.0/install.sh | bash
```

Make sure `~/.local/bin` is on your `PATH`. To install elsewhere:

```sh
curl -fsSL https://raw.githubusercontent.com/sunny36/codex-worktree/v0.1.0/install.sh | PREFIX=/usr/local bash
```

You can also clone the repository and run `./install.sh`.

## Usage

```text
codex-worktree [OPTIONS] <branch> [-- CODEX_ARGS...]
```

Create a new branch from the repository's default branch and launch Codex:

```sh
codex-worktree feat/login
```

Choose a different base or worktree path:

```sh
codex-worktree --base develop --path ../login-worktree feat/login
```

Pass arguments or an initial prompt to Codex after `--`:

```sh
codex-worktree feat/login -- -m gpt-5 "Implement the login form"
```

Run `codex-worktree --help` for all options.

## How it chooses what to do

1. Reuse the worktree already holding the requested local branch.
2. Attach a new worktree to an existing local branch.
3. Create a tracking branch when `origin/<branch>` already exists locally.
4. Otherwise create the branch from `--base`, `origin/HEAD`, `main`, `master`, or the current `HEAD`.

The default worktree is a sibling of the repository named `<repository>-<branch>`, with `/` replaced by `-`. The command does not fetch automatically, so run `git fetch` first when you need newly published remote refs.

## Development

```sh
shellcheck bin/codex-worktree install.sh tests/run.sh
tests/run.sh
```

## License

[MIT](LICENSE)
