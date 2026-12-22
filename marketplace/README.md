# Northwind plugin marketplace

A private marketplace, built to the
[plugin marketplace docs](https://code.claude.com/docs/en/plugin-marketplaces).
Its name is `northwind-tools`.

```
marketplace/
├── .claude-plugin/marketplace.json        catalog: name, owner, plugins
└── plugins/
    ├── northwind-guardrails/
    │   ├── .claude-plugin/plugin.json
    │   ├── hooks/hooks.json               PreToolUse, UserPromptSubmit, PostToolUse(Bash)
    │   └── scripts/                       copy of hooks/northwind-guard.sh and northwind_guard.py
    └── northwind-runbooks/
        ├── .claude-plugin/plugin.json
        └── skills/
            ├── incident-triage/SKILL.md   Claude can load it; read-only
            └── change-request/SKILL.md    you run it: /northwind-runbooks:change-request
```

## The plugins

**northwind-guardrails.** Packages the hook in `hooks/`. Managed settings
force it on, so developers cannot disable it, and it still runs under
`allowManagedHooksOnly`. Its output masking covers commands that succeed. Failed
commands are covered by the same hook in managed settings (see `hooks/README.md`).

**northwind-runbooks.** Two skills:

- `incident-triage`: first 15 minutes of an incident. It may read files and
  run `git log`, `git show` and `git diff`. `disallowed-tools` removes Write,
  Edit and NotebookEdit while it is active.
- `change-request`: drafts a change ticket from the current branch and prints
  it in chat. `disable-model-invocation: true` makes it a command you run, not
  one Claude starts. It is read-only in the same way.

Skills are used instead of the older `commands/` folder because the docs say
skills supersede commands for new work. Both give you a `/plugin:name` command.

## Publish it

Relative plugin paths need a git-hosted marketplace. Push the contents of this
folder as the root of its own repository, for example
`https://git.northwind.example/platform/claude-marketplace.git`, so the
catalog sits at the default path `.claude-plugin/marketplace.json`.

Every developer needs read access to that repository, because the clone runs
with git on their machine.

## Lock Claude Code to it

In managed settings (see `managed-settings/`):

```json
{
  "strictKnownMarketplaces": [
    { "source": "git", "url": "https://git.northwind.example/platform/claude-marketplace.git" }
  ],
  "extraKnownMarketplaces": {
    "northwind-tools": {
      "source": { "source": "git", "url": "https://git.northwind.example/platform/claude-marketplace.git" }
    }
  },
  "enabledPlugins": {
    "northwind-guardrails@northwind-tools": true,
    "northwind-runbooks@northwind-tools": true
  }
}
```

- `strictKnownMarketplaces` is the gate. It registers nothing. Matching is
  exact, including `ref` and `path`, so the two source objects must be identical.
- `extraKnownMarketplaces` registers the marketplace on every machine.
- `enabledPlugins` set to `true` in managed settings installs and force-enables
  the plugin at the next session start.
- Add `"disableSideloadFlags": true` so `--plugin-dir` cannot load a plugin
  around the allowlist.
- To pin a reviewed commit, set `"ref"` to the full commit SHA in both
  objects. The docs say that needs Claude Code 2.1.324 or later.

## Test locally

With Claude Code installed:

```bash
claude plugin validate ./marketplace
claude plugin marketplace add ./marketplace
claude plugin install northwind-guardrails@northwind-tools
claude plugin list
```

`scripts/check-repo.sh` confirms that the JSON parses, entry names match
`plugin.json`, and each skill has frontmatter. The live-client test runs
`claude plugin validate` on the marketplace and both plugins, and installs them
(see `docs/live-client-test.md`).
