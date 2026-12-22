class_name DuelMatch
extends RefCounted
## A local deathmatch: rounds on one street until a player has won WINS of them. The loser of each round
## keeps an upgrade of their choice for the rest of the match. Parcels last only for their round.

const WINS := 3

var wins: Array[int] = [0, 0]                # rounds won, by duel_slot
var kept: Array[Dictionary] = [{}, {}]       # upgrade -> tiers each player starts a round with, by duel_slot


## The round being played, from 1. A drawn round is played again.
func round_number() -> int:
	return wins[0] + wins[1] + 1


## The duel_slot that has won the match, or -1.
func winner() -> int:
	return wins.find(WINS)


func keep(slot: int, u: StringName) -> void:
	kept[slot][u] = int(kept[slot].get(u, 0)) + 1


func score() -> String:
	return "P1   %d – %d   P2" % wins


func caption() -> String:
	return "First to 100% wet loses the round. " + ("Best of %d." % (WINS * 2 - 1) if wins == [0, 0] else score())
