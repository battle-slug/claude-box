#!/bin/bash
# R1: the root stage runs on an explicit environment. Keep only the launcher inputs
# (CLAUDE_BOX_*) and set the rest by hand; everything else inherited from the image
# ENV or a stray `docker run -e` is dropped before any binary is resolved.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export HOME=/root TMPDIR=/tmp
umask 022
while IFS= read -r v; do
  case "$v" in
    PATH|HOME|TMPDIR|CLAUDE_BOX_*) ;;
    *) unset "$v" ;;
  esac
done < <(compgen -e)
