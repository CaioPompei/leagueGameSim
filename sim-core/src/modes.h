#pragma once

// Game mode templates. A template is the code half of a game mode: how competitors spawn, what
// their brains aim for, which positions win or eliminate and when the match ends. Everything a
// user can tune (durations, radii, tolerances) comes from ModeParams, i.e. the GameMode JSON.

#include "world.h"

#include <vector>

namespace arena::detail {

class ModeRules {
public:
	virtual ~ModeRules() = default;

	virtual std::vector<b2Vec2> spawnPoints(World& w, int n) const = 0;
	// Countdown is over: enter the first playing phase.
	virtual void startRunning(World& w) const;
	// A timed playing phase ran out (Running never does: the end system handles the time limit).
	virtual void phaseExpired(World&) const {}
	virtual void onEnterPhase(World&, Phase) const {}
	// AI: fill the competitor's Intent. Only called for active competitors while playing.
	virtual void think(World& w, int i) const = 0;
	// Position rules for an active competitor while playing (finish, fall off, freeze...).
	virtual void judge(World& w, int i) const = 0;
	// Mode-specific end conditions (the time limit is shared and checked afterwards).
	virtual void checkEnd(World& w) const = 0;
	// Higher is better; used for the leader and to rank whoever is left when time runs out.
	virtual float progress(const World& w, int i) const = 0;
	virtual bool tracksLeader() const { return true; }
	virtual float platformRadius(const World& w) const;
	virtual float excitementBonus(const World& w, uint32_t firstFinish, uint32_t secondFinish,
	                              const std::vector<uint32_t>& elimTicks) const = 0;
};

const ModeRules& rulesFor(ModeKind kind);

} // namespace arena::detail
