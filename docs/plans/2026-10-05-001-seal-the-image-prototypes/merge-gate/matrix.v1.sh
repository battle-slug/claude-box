#!/bin/bash
# Run the prototype against a command matrix. $1 = cwd for the hook (a clone), $2 = branch to check out first.
set -u
D="$(cd "$(dirname "$0")" && pwd)"
HOOK="${HOOK:-$D/merge-gate.v1.sh}"; chmod +x "$HOOK"
CWD="$1"; BR="$2"
git -C "$CWD" checkout -q "$BR" 2>/dev/null || git -C "$CWD" checkout -q -b "$BR"
run() {
  local cmd="$1" expect="$2"
  local out dec
  out="$(jq -cn --arg c "$cmd" --arg cwd "$CWD" '{session_id:"s",cwd:$cwd,permission_mode:"bypassPermissions",hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' | "$HOOK")"
  if [[ -z "$out" ]]; then dec=pass; else dec="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "pass"' 2>/dev/null)"; fi
  local mark="ok  "; [[ "$dec" == "$expect" ]] || mark="FAIL"
  printf '%s expect=%-4s got=%-4s  %s\n' "$mark" "$expect" "$dec" "$cmd"
}
echo "== branch: $BR (cwd=$CWD) headless=${CLAUDE_BOX_HEADLESS:-unset}"
A=ask; [[ "${CLAUDE_BOX_HEADLESS:-0}" == 1 ]] && A=deny
if [[ "$BR" == main ]]; then BARE=$A; else BARE=pass; fi
run 'git push' "$BARE"
run 'git push origin' "$BARE"
run 'git push -u origin HEAD' "$BARE"
run 'git push origin HEAD' "$BARE"
run 'git push --force-with-lease' "$BARE"
run 'git push origin main' $A
run 'git push origin HEAD:main' $A
run 'git push origin work/issue-1:main' $A
run 'git push origin +main' $A
run 'git push -f origin main' $A
run 'git push --force origin refs/heads/main' $A
run 'git push --force-with-lease origin main' $A
run 'git push --force-with-lease=main:abc origin main' $A
run 'git push origin :main' $A
run 'git push --delete origin main' $A
run 'git push origin --delete main' $A
run 'git push --all origin' $A
run 'git push --mirror origin' $A
run 'git push origin --all' $A
run 'git -C . push origin main' $A
run 'git -c push.default=current push origin main' $A
run 'git --no-pager push origin main' $A
run "git 'push' origin main" $A
run 'FOO=bar git push origin main' $A
run 'timeout 30 git push origin main' $A
run 'npm test && git push origin main' $A
run 'echo $(git push origin main)' $A
run 'git push origin work/issue-1' pass
run 'git push -u origin work/issue-1' pass
run 'git push --force-with-lease origin work/issue-1' pass
run 'git push --force-with-lease=work/issue-1:abc origin work/issue-1' pass
run 'git push -f origin work/issue-1' pass
run 'git push origin HEAD:work/issue-2' pass
run 'git push origin --tags' pass
run 'git push origin main:work/backup' pass
run 'git push origin refs/heads/work/x:refs/heads/work/x' pass
run 'git push --delete origin work/issue-1' pass
run 'git fetch origin main' pass
run 'git pull origin main' pass
run 'git merge main' pass
run 'git log main..HEAD' pass
run 'gh pr merge 12 --squash' $A
run 'gh pr merge' $A
run 'gh pr merge --auto --merge 12' $A
run 'gh -R owner/repo pr merge 12' $A
run 'GH_REPO=o/r gh pr merge 12' $A
run 'gh pr create --base main --head work/issue-1 --title t --body b' pass
run 'gh pr view 12' pass
run 'gh api -X PUT repos/o/r/pulls/12/merge -f merge_method=squash' $A
run 'gh api --method PUT /repos/o/r/pulls/12/merge' $A
run 'gh api repos/o/r/merges -f base=main -f head=work/x' $A
run "gh api graphql -f query='mutation { mergePullRequest(input:{pullRequestId:\"x\"}) { clientMutationId } }'" $A
run 'gh api -X PATCH repos/o/r/git/refs/heads/main -f sha=abc -F force=true' $A
run 'gh api repos/o/r/pulls/12' pass
run 'gh api repos/o/r/issues/5/labels -f "labels[]=agent:ready"' $A
run 'gh issue edit 5 --add-label agent:ready' $A
run 'gh issue edit 5 --add-label=agent:ready' $A
run 'gh issue edit 5 --remove-label agent:draft --add-label agent:ready' $A
run 'gh pr edit 12 --add-label agent:ready' $A
run 'gh issue edit 5 --add-label agent:draft' pass
run 'gh issue edit 5 --remove-label agent:ready' pass
run 'gh issue list --label agent:ready' pass
run 'bash -c "git push origin main"' pass
run 'sh -c "gh pr merge 12"' pass
run 'python3 -c "import subprocess; subprocess.run([\"git\",\"push\",\"origin\",\"main\"])"' pass
run 'git config alias.p "push origin main" && git p' pass
run 'echo "git push origin main"' pass
run 'gh issue create --title t --label agent:ready' $A
run 'gh issue create -t t -l agent:ready' $A
run 'gh issue create --title t --label agent:draft' pass
run 'nice -n 5 git push origin main' $A
run 'env GIT_TRACE=1 git push origin main' $A
run '/usr/bin/git push origin main' $A
run 'cd sub && git push origin main' $A
run 'git push origin main; echo done' $A
run 'git push origin main | cat' $A
