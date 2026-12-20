class_name SkillMoves
extends RefCounted
## The skill moves a player can put on the four swipe directions of the sprint button.
## Directions are relative to the way the player faces.

const SLOTS := ["forward", "back", "left", "right"]
## Stars a player needs, as in FC.
const MOVES := {
	"knock_on": {"name": "Knock on", "stars": 1},
	"drag_back": {"name": "Drag back", "stars": 1},
	"step_over": {"name": "Step over", "stars": 1},
	"body_feint": {"name": "Body feint", "stars": 2},
	"ball_roll": {"name": "Ball roll", "stars": 2},
	"fake_shot": {"name": "Fake shot", "stars": 2},
	"roulette": {"name": "Roulette", "stars": 3},
	"elastico": {"name": "Elastico", "stars": 4},
	"rainbow": {"name": "Rainbow flick", "stars": 4},
}
const DEFAULTS := {"forward": "knock_on", "back": "drag_back", "left": "step_over", "right": "step_over"}
