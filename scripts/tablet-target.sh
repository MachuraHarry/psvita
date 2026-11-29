# SSH-Ziel des Tablets. Reihenfolge: $TABLET, sonst TABLET= in <repo>/local.conf, sonst user@tablet.
# Aufruf, nachdem P der Repo-Root ist:  . "$P/scripts/tablet-target.sh"; TAB=$(tablet_target "$P")
tablet_target() {
	local root=$1 line v=${TABLET:-}
	if [[ -z $v && -f $root/local.conf ]]; then
		line=$(grep -E '^TABLET=' "$root/local.conf" | head -1 || true)
		v=${line#TABLET=}
		v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
		v=${v%$'\r'}
	fi
	printf '%s\n' "${v:-user@tablet}"
}
