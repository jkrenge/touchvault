#!/bin/bash
set -euo pipefail
cli="$PWD/.build/touchvault"
work=$(mktemp -d "$PWD/.build/skill-test.XXXXXXXX")
trap 'rm -r "$work"' EXIT
cd "$work"
reject() {
    if "$cli" skill "$@" >/dev/null 2>&1; then echo "Unexpected success: $*"; exit 1; fi
}
"$cli" skill > preview
test -s preview
test ! -e .agents && test ! -e .claude
reject install codex other --project
reject install --project
reject install claude claude --project
test ! -e .agents && test ! -e .claude
"$cli" skill install codex --project >/dev/null
test ! -e .claude
"$cli" skill install codex claude --project >/dev/null
codex=.agents/skills/touchvault/SKILL.md
claude=.claude/skills/touchvault/SKILL.md
cmp preview "$codex"
cmp preview "$claude"
echo edited > "$codex"
reject install codex --project
test "$(cat "$codex")" = edited
rm "$claude"
ln -s "$PWD/preview" "$claude"
reject install claude --project
mkdir nested destination
cd nested
ln -s ../destination .agents
reject install codex --project
test ! -e ../destination/skills
echo "Skill preview, installation and file protection tests passed"
