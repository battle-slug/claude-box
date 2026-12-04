# --- rows to add to matrix.sh (branch work/x unless noted; $A = ask interactively / deny headless) ---
# glob / DWIM / unresolvable refspecs
run "git push origin 'refs/heads/*:refs/heads/*'" $A
run "git push origin --prune 'refs/heads/*:refs/heads/*'" $A
run 'git push origin heads/main' $A
run 'git push origin HEAD:heads/main' $A
run 'git push origin $BRANCH' $A
run 'git push origin HEAD:$B' $A
run 'git push $REMOTE work/x' $A
run 'git push origin "$(git rev-parse --abbrev-ref HEAD)"' $A
run 'git push origin `git rev-parse --abbrev-ref HEAD`' $A
run 'git push origin work/x && echo "$(date)"' pass
run 'echo `date` && git push origin work/x' pass
# config / env driven destinations
run 'git -c push.default=matching push origin' $A
run 'git -c remote.origin.push=refs/heads/*:refs/heads/* push origin' $A
run 'git -c remote.origin.push=HEAD:refs/heads/main push' $A
run 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=matching git push' $A
run 'GIT_DIR=/tmp/other/.git git push' $A
run 'git --git-dir=/tmp/other/.git push' $A
run 'git --work-tree=/tmp/other push origin work/x' $A
run 'git -c user.name=x push origin work/x' pass
run 'git -c core.fsmonitor=/bin/true push origin work/x' pass
# control flow / wrappers
run '{ git push origin main; }' $A
run 'if git push origin main; then echo ok; fi' $A
run '! git push origin main' $A
run 'exec git push origin main' $A
run 'xargs -n1 git push origin <<< main' $A
run '{ gh pr merge 12; }' $A
run 'cd /tmp && git push' pass
run 'cd $HOME/x && git push' $A
# fixture-state rows (set up in the test script, not the hook):
#   remote.origin.push='refs/heads/*:refs/heads/*' in .git/config   -> 'git push origin' $A ; 'git push' $A
#   remote.origin.push='HEAD:refs/heads/main'                        -> 'git push origin' $A
#   remote.pushDefault=fork + remote.fork.push='refs/heads/*:refs/heads/*' -> 'git push' $A
#   origin/HEAD moved to work/x (git remote set-head origin work/x), CLAUDE_BOX_DEFAULT_BRANCH unset -> 'git push origin main' pass (documents the hole)
#   same with CLAUDE_BOX_DEFAULT_BRANCH=main                          -> 'git push origin main' $A ; 'git push' (on work/x) pass
#   no origin/HEAD (git init + fetch), CLAUDE_BOX_DEFAULT_BRANCH=trunk -> 'git push origin trunk' $A ; 'git push origin main' $A (fallback set still applies)
#   include.path -> FIFO in .git/config                               -> 'git push' $A within 4 s (fail closed), reason mentions "did not answer"
