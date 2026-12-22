#!/usr/bin/env bash
# 在 WSL 的暫存目錄重現 Claude 共用來源目錄的情況。
set -euo pipefail
tmp="$(mktemp -d /tmp/test-wsl-skills.XXXXXXXX)"
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home" SKILL_SOURCE_WSL_DIR="$tmp/mirror"
unset CLAUDE_SKILL_DIRS
repo="$tmp/repo"
mkdir -p "$repo"/{scripts,skills,sources/demo} "$HOME"/{.agents,.claude-api,.claude-sub/skills/synced}
cp "$(dirname "$0")/sync-wsl-skills.sh" "$repo/scripts/"
sync_script="$repo/scripts/sync-wsl-skills.sh"
touch "$repo/sources/demo/SKILL.md"
ln -s ../sources/demo "$repo/skills/demo"
ln -s "$repo/skills" "$HOME/.agents/skills"
ln -s "$repo/skills" "$HOME/.claude-api/skills"
local_dir="$HOME/.claude-sub/skills"
mirror="$SKILL_SOURCE_WSL_DIR/skills"

for run in 1 2; do
  bash "$sync_script"
  [[ "$(readlink "$repo/skills/demo")" == ../sources/demo ]]
  [[ "$HOME/.agents/skills" -ef "$mirror" && "$local_dir/demo" -ef "$mirror/demo" ]]
  [[ -d "$local_dir/synced" ]]
done

# 舊版留下的反向連結不得覆寫鏡像，也不可被 restore 的清理步驟移除。
ln -sfn "$mirror/demo" "$repo/skills/demo"
if bash "$sync_script"; then exit 1; fi
[[ -f "$mirror/demo/SKILL.md" ]]
bash "$sync_script" --restore
[[ -L "$repo/skills/demo" && ! -L "$local_dir/demo" ]]
[[ "$HOME/.agents/skills" -ef "$repo/skills" ]]

ln -sfn ../sources/demo "$repo/skills/demo"
bash "$sync_script"
unlink "$repo/skills/demo"
bash "$sync_script"
[[ ! -L "$local_dir/demo" && ! -L "$mirror/demo" ]]
echo PASS
