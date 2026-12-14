# Contributing to QuestLoom

QuestLoom targets WoW Forever and its Lua 5.1 environment. Changes should work across characters, classes, factions, and account setups. Contributions to QuestLoom are under [GPL-3.0-only](LICENSE).

## Local checks

On Debian or Ubuntu, install `lua5.1` and `lua-check`. The Lua suite also runs under LuaJIT. The package checker needs Python 3.10 or newer and no third-party Python packages.

```sh
luacheck --no-color *.lua tests
./tests/run.sh
python3 -m unittest discover -s tests -p 'test_*.py'
python3 scripts/package_release.py
```

`LUA_BIN=/path/to/lua ./tests/run.sh` selects a specific interpreter. Each Lua suite uses a fresh process and synthetic inputs. The same checks run on GitHub for pushes and pull requests. They need no repository secrets or game install.

Lore & Disorder has its own repository, manifest, version, and checks. Contributors with access to the companion can check it out alongside QuestLoom to edit and test the catalogue. The QuestLoom tests use synthetic sayings.

## Code style

- Use four spaces, `local` by default, and meaningful names. Put module exports on the addon's private table. Only the WoW loader, SavedVariables, and slash-command registration should require globals.
- Keep planning separate from UI and event handlers. Prefer small functions with explicit inputs and outputs. Comment coordinate conversions, timing assumptions, and native API quirks.
- Treat WoW data as optional, delayed, or secret where appropriate. Follow the existing `issecretvalue` guards. Features using QuestieDB must still have a defined behavior when it is missing or incompatible.
- Keep code lines around 120 characters where it is practical. Luacheck checks semantics and existing whitespace without imposing a mass reformat on UI strings or tables. Do not disable a warning repo-wide to fix one file.
- Do not add character or account names, player GUIDs, local paths, saved game data, keys, or tokens to code, fixtures, screenshots, or release archives. Public quest, item, NPC, and map IDs are fine. Explain non-obvious IDs and use synthetic characters in tests.
- Do not vendor QuestieDB data or add runtime network calls. Document any new dependency or stored data and why it is needed before changing that boundary.

## What a pull request needs

1. Explain the player-visible behavior or defect and how to reproduce it. Keep unrelated changes separate.
2. Add a regression test for a bug or behavior change, or explain why a live-client check is the right test. Include the commands and results you actually ran.
3. Update the README for player-facing changes and the [architecture docs](docs/ARCHITECTURE.md) for new components, event flows, or saved data. Keep diagrams small and focus on boundaries.
4. For tracker, map, or client API changes, include the relevant [test checklist](docs/TESTING.md) result and a redacted screenshot when it helps review. State any cases you did not test.
5. For packaging, account data, or dependencies, describe exactly what will be shipped, read, stored, or sent. Keep release ZIPs and game settings out of the PR.

Use the [PR template](.github/pull_request_template.md). Passing CI verifies the headless checks, not the behavior of a live WoW client.
