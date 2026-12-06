#!/bin/sh
# UNCENSORED=on|off: the default of the uncensored switch for requests that do not send "uncensored".
# Unset: Strata's own behaviour (the default stays whatever setup wrote, which is off).
#
# Why this exists: every start, `strata launch` builds the run config from the installed config
# (/data/install/strata-<model>.json). setup writes "uncensored": false there when it runs with --yes,
# so the "uncensored" set in the web page's Model settings is lost on the next start.
# This writes the wanted value into the installed config before the normal entrypoint runs;
# setup.py in this image also takes its default from UNCENSORED when it (re)installs.
set -eu

v=$(printf '%s' "${UNCENSORED:-}" | tr 'A-Z' 'a-z')
case "$v" in
  on|1|true|yes)   want=true ;;
  off|0|false|no)  want=false ;;
  "")              want="" ;;
  *) echo "[uncensored] UNCENSORED='${UNCENSORED}' is not valid: use on or off" >&2; exit 2 ;;
esac

if [ -n "$want" ]; then
  for c in /data/install/strata-*.json; do
    [ -f "$c" ] || continue
    # only configs that carry the switch (setup writes it for the qwen / unsloth families)
    if grep -Eq '"uncensored": *(true|false)' "$c"; then
      sed -i -E "s/\"uncensored\": *(true|false)/\"uncensored\": $want/" "$c"
      echo "[uncensored] $c: uncensored = $want"
    fi
  done
fi

exec /opt/strata/entrypoint.sh "$@"
