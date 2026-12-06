#!/usr/bin/env bash
# Runs SQLcl inside the tool container as SYS or KFG, without putting the
# password on the command line. Usage:
#   docker/sqlcl.sh <sys|kfg>                 interactive session
#   docker/sqlcl.sh <sys|kfg> @script [args]  run a script, then exit
set -euo pipefail
who="${1:?usage: sqlcl.sh <sys|kfg> [@script args]}"; shift
case "${who}" in
  sys) conn="sys/\"${ORACLE_PWD}\"@${DB_CONNECT} as sysdba" ;;
  kfg) conn="kfg/\"${KFG_PASSWORD}\"@${DB_CONNECT}" ;;
  *) echo "unknown user: ${who}" >&2; exit 2 ;;
esac
login=$(mktemp /tmp/login-XXXXXX.sql)
trap 'rm -f "${login}"' EXIT
{
  echo "set feedback off"
  echo "connect ${conn}"
  echo "set feedback on"
  if [[ $# -gt 0 ]]; then echo "$*"; echo "exit"; fi
} > "${login}"
# SQLcl 26.3 from the sqlcl volume (needed for APEXlang 26.2), else the image's
SQL=/opt/sqlcl-new/sqlcl/bin/sql
[[ -x "${SQL}" ]] || SQL=sql
if [[ $# -gt 0 ]]; then
  "${SQL}" -S -L /nolog @"${login}"
else
  "${SQL}" -L /nolog @"${login}"
fi
