#!/bin/bash
set -euo pipefail
R="$1"
/usr/bin/grep -qE '^nameserver[[:space:]]+127\.0\.0\.11([[:space:]]|$)' "$R" || { echo PRECOND; exit 1; }
ext_line="$(/usr/bin/sed -nE 's/^# ExtServers: \[(.*)\]$/\1/p' "$R" | /usr/bin/head -n1)"
ctr_v4=""; ctr_v6=""; host_dns=""
for tok in $ext_line; do
  case "$tok" in
    'host('*')') t="${tok#host(}"; host_dns="$host_dns ${t%)}" ;;
    *) if printf '%s' "$tok" | /usr/bin/grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$'; then
         case "$tok" in 127.*) ;; *) ctr_v4="$ctr_v4 $tok" ;; esac
       else ctr_v6="$ctr_v6 $tok"; fi ;;
  esac
done
neg_dns=""
for cand in 1.1.1.1 8.8.8.8 9.9.9.9; do
  case " $ext_line " in *" $cand "*|*"host($cand)"*) continue ;; esac
  neg_dns="$cand"; break
done
echo "ctr_v4=[${ctr_v4# }] ctr_v6=[${ctr_v6# }] host=[${host_dns# }] neg=$neg_dns"
