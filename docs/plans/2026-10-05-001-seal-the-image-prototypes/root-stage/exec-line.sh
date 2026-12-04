#!/bin/bash
exec /usr/sbin/gosu agent /usr/bin/env -i \
  HOME=/home/agent USER=agent LOGNAME=agent SHELL=/usr/bin/zsh \
  PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  /bin/bash -c '. /run/claude-box/env && exec /bin/bash /usr/local/bin/entrypoint.sh --agent-stage "$@"' agent-stage "$@"
