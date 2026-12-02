class_name SimC
extends RefCounted
## Constants mirrored from sim-core (arena/types.h). Keep in sync with kEngineVersion.

const TICKS_PER_SECOND := 60
const DT := 1.0 / 60.0

# ArenaSim.get_competitor_states() layout
const STRIDE := 8
const F_X := 0
const F_Y := 1
const F_ANGLE := 2
const F_VX := 3
const F_VY := 4
const F_STATUS := 5
const F_FROZEN := 6
const F_PLACE := 7

const OBSTACLE_STRIDE := 3

enum Phase { COUNTDOWN, RUNNING, GREEN, RED, CELEBRATION, DONE }
enum Status { ACTIVE, FINISHED, ELIMINATED }
enum Ev { MATCH_START, PHASE_CHANGE, COLLISION, BUMP, ELIMINATED, FROZEN, FINISHED, WINNER, LEAD_CHANGE, MATCH_END, DASH, SHOVE, BLOCK, FEINT }
