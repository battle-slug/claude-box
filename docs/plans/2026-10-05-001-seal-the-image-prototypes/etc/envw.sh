#!/bin/bash
# envw KEY VALUE — append one POSIX-quoted export line (parseable by bash, zsh AND dash;
# bash's %q may emit $'…' for non-ASCII/control bytes, which dash does not understand).
envw() { local v=${2//\'/\'\\\'\'}; printf "export %s='%s'\n" "$1" "$v"; }
envw GIT_AUTHOR_NAME "Tëst O'Quote \$x \`y\` !z"
envw CLAUDE_BOX_MODEL 'claude-opus-4-5[1m]'
envw GH_TOKEN 'github_pat_11AAAA_abc'
