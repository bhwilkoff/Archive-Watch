@AGENTS.md
@SCRATCHPAD.md
@DECISIONS.md

## Claude Code

The project instructions live in `AGENTS.md`, imported above, so every
agent reads the same file. Edit `AGENTS.md`, not this one. Only notes
that apply to Claude Code alone belong here.

- **Loaded every session**: `SCRATCHPAD.md` and `DECISIONS.md` are
  imported above, so Claude Code reads the current state and the
  decision index at launch. Keep them small.
- **Skills** come from the plugins registered in `.claude/settings.json`,
  named `plugin:skill`, such as `app-method:learning-orientation-design`.
  Claude Code loads them on its own; invoke one by name when its trigger
  in the AGENTS.md table matches.
- **Session start**: `.claude/hooks/session-start.sh` prints the live
  git and version state at launch. It does not reprint the files above.
