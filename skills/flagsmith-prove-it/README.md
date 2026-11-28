# flagsmith-prove-it: install

An [Agent Skill](https://agentskills.io) that proves a code change works with a Flagsmith A/B
experiment, then ships the winner and cleans up the losing code path. [SKILL.md](SKILL.md) is the
skill itself; this file only covers installing it.

**Requirements:**

- Flagsmith 2.295 or newer (self-hosted or SaaS), with Experimentation and a connected warehouse;
- the Flagsmith CLI v2 on `PATH` as `flagsmith`, and logged in (`flagsmith login`, or an Admin API
  key in `FLAGSMITH_API_KEY` / `FLAGSMITH_API_KEY_<host>_<port>`);
- git, and Python 3.8 or newer;
- bash or zsh (Git Bash on Windows).

## Get the folder

Clone the repo, or download it with GitHub's *Code → Download ZIP*:

```sh
git clone --depth 1 https://github.com/Dogtags27/liveforge-godot.git
```

The skill is `liveforge-godot/skills/flagsmith-prove-it/`. Keep the folder name: it must match
`name:` in SKILL.md.

## Claude Code

Copy the folder into one of these:

- **this project only:** `.claude/skills/` in the project root;
- **all your projects:** `~/.claude/skills/`.

```sh
mkdir -p ~/.claude/skills
cp -r liveforge-godot/skills/flagsmith-prove-it ~/.claude/skills/
```

Start a new session. Then ask for an experiment ("A/B test the new onboarding against the current
one") or run `/flagsmith-prove-it`. The skill's `allowed-tools` only pre-approves read-only commands,
so Claude asks before every write. The phase gates also need your "yes" in the chat.

## Other agents

Any agent that supports the Agent Skills format loads the same folder unchanged. Copy
`flagsmith-prove-it/` into the directory where your agent looks for skills (see its docs). An agent
without skill support can be pointed at `SKILL.md` directly: "follow skills/flagsmith-prove-it/SKILL.md".

The skill keeps its state in `.flagsmith-prove-it/` under the directory it runs from (set
`PROVE_IT_DIR` to move it). Add that folder to `.gitignore`.
