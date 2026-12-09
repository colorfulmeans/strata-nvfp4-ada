# strata-nvfp4-ada: DRAFTING=auto|mtp|dflash2|off, sourced by /opt/strata/entrypoint.sh after its KV line
# (the Dockerfile puts the ". /opt/strata/drafting-env.sh" line there). It adds `--drafting <value>` to the
# `strata launch` arguments it is building, at every start.
#
# Why this exists:
# 1. The entrypoint has no drafting setting. A `--drafting` given once (by hand, or by a start with several
#    requests) is saved in the preset (/data/config/strata/launch-presets/<preset>.json and the launch files
#    in /data/state/strata/launch/) and every later start keeps it. Passing the value at every start, Auto
#    when DRAFTING is unset, makes the YAML the one place that decides.
# 2. A new install fetches only the drafter it picks, which for Qwen3.8-Flash-Next is DFlash2, and Auto
#    runs the MTP with Basalt's drafting (--mtp-head proxy --mtp-cum auto) only when the MTP draft layer
#    is on disk. So on a new volume Auto never gets to that MTP. With Auto and no MTP layer yet, this start
#    asks for the MTP, which fetches the layer once; the next starts are Auto again and find it.
drafting=$(printf '%s' "${DRAFTING:-auto}" | tr 'A-Z' 'a-z')
case "$drafting" in
  auto|mtp|dflash2|off) ;;
  *) die "DRAFTING=$DRAFTING is not one of auto, mtp, dflash2, off." 2 ;;
esac
if [ "$drafting" = auto ] && ! ls "${STRATA_MTP_ROOT:-/data/Strata-data/mtp}"/*/experts.bin >/dev/null 2>&1; then
  say "[drafting] No MTP draft layer in ${STRATA_MTP_ROOT:-/data/Strata-data/mtp} yet: this start uses the MTP, which downloads it once. Later starts are Auto and use the MTP with Basalt's drafting."
  drafting=mtp
fi
set -- "$@" --drafting "$drafting"
have=1
