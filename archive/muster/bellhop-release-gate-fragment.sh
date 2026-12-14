# The muster bus, when this machine has it. Best effort: a missing or
# failing bus never blocks the gate.
MUSTER=$(command -v muster || true)
[ -z "$MUSTER" ] && [ -x "$HOME/.local/bin/muster" ] && MUSTER="$HOME/.local/bin/muster"
HELD=0
bus() {
	[ -n "$MUSTER" ] || return 0
	"$MUSTER" send --broadcast --project bellhop --yes "$@" >/dev/null 2>&1 || true
}
