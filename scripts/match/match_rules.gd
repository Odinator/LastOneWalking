class_name MatchRules
extends RefCounted
## Pure match rules (no nodes), so they can be unit tested.
##
## Same-tick rule: eliminations are collected until the end of the physics frame they happen in. If
## that leaves exactly one walker alive, that walker wins. If it leaves nobody (the last walkers were
## eliminated on the same tick), the walker among them who got furthest along the road wins; if the
## best distances are within TIE_EPSILON of each other, the match has no winner.

const NO_WINNER := -1
const TIE_EPSILON := 0.01


## alive: peer ids still walking. fallen_this_tick: {peer_id: road progress in metres when eliminated}.
## Returns the winner's peer id, NO_WINNER when nobody wins, or -2 while the match goes on.
static func resolve(alive: Array, fallen_this_tick: Dictionary) -> int:
	if alive.size() > 1:
		return CONTINUE
	if alive.size() == 1:
		return alive[0]
	var best := NO_WINNER
	var best_progress := -INF
	var tied := false
	for peer_id in fallen_this_tick:
		var progress: float = fallen_this_tick[peer_id]
		if progress > best_progress + TIE_EPSILON:
			best = peer_id
			best_progress = progress
			tied = false
		elif absf(progress - best_progress) <= TIE_EPSILON:
			tied = true
	return NO_WINNER if tied or fallen_this_tick.is_empty() else best


const CONTINUE := -2


static func player_name(peer_id: int) -> String:
	return "P%d" % peer_id
