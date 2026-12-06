#pragma once

// Behaviours every game mode shares: perceiving obstacles and rivals, dashing at a rival,
// dodging, and what happens to two bodies when they hit each other. The mode templates
// (modes.cpp) decide what to aim for; these decide how to move without looking dumb.

#include "world.h"

namespace arena::detail {

// Runs the competitor's current manoeuvre (stunned, winding up, dashing, recovering, dodging).
// Returns true when it took this tick, false when the mode should steer (Action::Cruise).
bool runManoeuvre(World& w, int i);

bool canCharge(const World& w, int i);
void startCharge(World& w, int i, int target);
void startDodge(World& w, int i, b2Vec2 dir, int ticks);
bool canShove(const World& w, int i);
constexpr int kShoveLunge = 12; // ticks of a shove's lunge (it leans back before that)
inline bool lunging(const Brain& b) { return b.action == Action::Shove && b.actionTicks <= kShoveLunge; }
void startShove(World& w, int i, int target);
// Sumo push: plants itself against the target and drives it for a while.
bool canPush(const World& w, int i);
void startPush(World& w, int i, int target);

struct SenseOptions {
	b2Vec2 safeDir = {0.0f, 0.0f}; // where to sidestep to (towards the middle, away from edges)
	bool allowCharge = true;
	bool allowDodge = true;
	bool allowShove = true;
	bool allowBrace = true;
	bool allowPush = true;
	float shoveRate = 1.0f; // scales how often it shoulder-checks a rival next to it
};
// Watches for rivals dashing at it and for shoving matches it is stuck in; may start a dodge or a
// charge. Returns true when it started one (the manoeuvre then takes this tick).
bool senseRivals(World& w, int i, const SenseOptions& opt);

// Sideways steering that keeps the path ahead (unit direction fwd) clear of bumpers, spinners,
// walls and, with rivals = true, slower rivals in the way.
b2Vec2 avoidance(World& w, int i, b2Vec2 fwd, float speed, bool rivals);

// Physics callback: two competitors hit each other at `speed` (m/s), normal from a to b.
void onImpact(World& w, int a, int b, b2Vec2 normal, float speed);

inline float dot(b2Vec2 a, b2Vec2 b) { return a.x * b.x + a.y * b.y; }

} // namespace arena::detail
