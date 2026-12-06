// The social brain (engine v5): who a competitor likes, who it holds a grudge against, and what it
// wants to do about it. The mode templates (modes.cpp) still decide how to move; this file decides
// whom for and why, from the archetype (see the "Arquétipos dos competidores" design doc) and from
// what happened earlier in the match. Nothing carries over between matches.
//
// Every random choice comes from the competitor's own stream and competitors are visited in index
// order, so a match stays deterministic.

#include "brain.h"
#include "modes.h"

#include <algorithm>
#include <cstring>

namespace arena::detail {

namespace {

struct ArchetypeInfo {
	const char* ids[4]; // archetype ids that mean it (English, Portuguese, old cast ids)
	Archetype arch;
	Traits traits;
};

// Presets from the design doc (ego, grudge, loyalty, empathy, cunning, volatility).
const ArchetypeInfo kArchetypes[] = {
	{{"bully", "valentao", "brigao", nullptr}, Archetype::Bully, {0.80f, 0.40f, 0.30f, 0.10f, 0.20f, 0.50f}},
	{{"vengeful", "vingativo", "hothead", nullptr}, Archetype::Vengeful, {0.50f, 1.00f, 0.50f, 0.30f, 0.40f, 0.80f}},
	{{"opportunist", "oportunista", "strategist", nullptr}, Archetype::Opportunist, {0.40f, 0.20f, 0.15f, 0.20f, 0.95f, 0.30f}},
	{{"loyal", "leal", "underdog", nullptr}, Archetype::Loyal, {0.20f, 0.70f, 1.00f, 0.80f, 0.20f, 0.40f}},
	{{"coward", "covarde", "cautious", "cauteloso"}, Archetype::Coward, {0.20f, 0.30f, 0.40f, 0.40f, 0.80f, 0.60f}},
	{{"chaotic", "caotico", "joker", nullptr}, Archetype::Chaotic, {0.30f, 0.00f, 0.30f, 0.50f, 0.00f, 1.00f}},
	{{"proud", "orgulhoso", "showoff", nullptr}, Archetype::Proud, {1.00f, 0.60f, 0.30f, 0.15f, 0.30f, 0.50f}},
	{{"peacemaker", "pacificador", "rival", nullptr}, Archetype::Peacemaker, {0.30f, 0.10f, 0.70f, 1.00f, 0.30f, 0.20f}},
};

b2Vec2 pos(const World& w, int i) {
	const Body& b = w.body(i);
	return {b.x, b.y};
}

float dist(const World& w, int i, int j) { return vlen(vsub(pos(w, i), pos(w, j))); }

bool rivals(const World& w, int i, int j) { return j != i && w.team(j) != w.team(i); }

const Brain& brainOf(const World& w, int i) { return w.brains.get(w.competitor(i)); }

// Who is i busy attacking right now (-1 if nobody).
int attacking(const World& w, int i) {
	const Brain& b = brainOf(w, i);
	switch (b.action) {
	case Action::Windup:
	case Action::Dash: return b.dashTarget;
	case Action::Shove:
	case Action::Push: return b.shoveTarget;
	default: return -1;
	}
}

// How strong a competitor looks: heavy, fast and pushy ones are the strong.
float strength(const World& w, int i) {
	const Brain& b = brainOf(w, i);
	return w.body(i).mass * (0.6f + 0.4f * w.stat(i).speed / 3.0f) * (0.7f + 0.6f * b.personality.aggression);
}

void setFace(Brain& a, Face f, int ticks) {
	a.face = f;
	a.faceTicks = ticks;
}

void setGoal(World& w, int i, Goal g, int target, int other = -1, int ticks = 0) {
	Brain& a = w.brain(i);
	a.goal = g;
	a.goalTarget = target;
	a.goalOther = other;
	a.goalTicks = ticks;
}

// A fight near p: a competitor attacking another. Returns the attacker (or -1), fills victim.
int fightNear(const World& w, int self, b2Vec2 p, float radius, int& victim) {
	int best = -1;
	float bestD = radius;
	victim = -1;
	for (int j = 0; j < w.count(); ++j) {
		if (j == self || !w.active(j)) continue;
		const int t = attacking(w, j);
		if (t < 0 || t == self || !w.active(t)) continue;
		const float d = vlen(vsub(vmul(vadd(pos(w, j), pos(w, t)), 0.5f), p));
		if (d < bestD) {
			bestD = d;
			best = j;
			victim = t;
		}
	}
	return best;
}

// Someone threatening f (attacking it, or hunting it from close by). -1 if nobody.
int threatTo(const World& w, int self, int f, float radius) {
	for (int j = 0; j < w.count(); ++j) {
		if (j == self || j == f || !w.active(j) || !rivals(w, f, j)) continue;
		const Brain& b = brainOf(w, j);
		const bool onF = attacking(w, j) == f || (b.goalTarget == f && (b.goal == Goal::Hunt || b.goal == Goal::Revenge));
		if (onF && dist(w, j, f) < radius) return j;
	}
	return -1;
}

bool tookRare(World& w) {
	if (w.rareMoment) return false;
	w.rareMoment = true;
	return true;
}

} // namespace

// ================================================================== setup
void setupSocial(World& w) {
	const int n = w.count();
	for (int i = 0; i < n; ++i) {
		Brain& a = w.brain(i);
		const Character& ch = w.cfg.competitors[static_cast<size_t>(i)].character;
		a.arch = Archetype::None;
		a.traits = Traits{};
		for (const auto& info : kArchetypes) {
			for (const char* id : info.ids)
				if (id && ch.archetype == id) {
					a.arch = info.arch;
					a.traits = info.traits;
				}
		}
		for (const auto& t : ch.traits) {
			const float v = clampf(t.second, 0.0f, 1.0f);
			if (t.first == "ego") a.traits.ego = v;
			else if (t.first == "grudge") a.traits.grudge = v;
			else if (t.first == "loyalty") a.traits.loyalty = v;
			else if (t.first == "empathy") a.traits.empathy = v;
			else if (t.first == "cunning") a.traits.cunning = v;
			else if (t.first == "volatility") a.traits.volatility = v;
		}
		a.grudge.assign(static_cast<size_t>(n), 0.0f);
		a.bond.assign(static_cast<size_t>(n), 0.0f);
		a.blows.assign(static_cast<size_t>(n), 0);
		a.thinkIn = a.rng.rangeInt(0, 15);
		a.burst = 40 + a.rng.rangeInt(0, 40);
	}
	// Starting bonds. Team mates are friends; everyone goes easy on a peacemaker.
	for (int i = 0; i < n; ++i) {
		Brain& a = w.brain(i);
		for (int j = 0; j < n; ++j) {
			if (j == i) continue;
			if (!rivals(w, i, j)) a.bond[static_cast<size_t>(j)] = 0.9f;
			if (brainOf(w, j).arch == Archetype::Peacemaker) a.bond[static_cast<size_t>(j)] += 0.45f;
		}
	}
}

// The loyal adopt a friend (a team mate, else the most vulnerable), and the opportunist leans on
// the strongest. Done when the match starts so the choice shows on screen.
void pickFriends(World& w) {
	for (int i = 0; i < w.count(); ++i) {
		Brain& a = w.brain(i);
		if (a.arch != Archetype::Loyal && a.arch != Archetype::Opportunist) continue;
		int best = -1;
		float bestScore = -1e9f;
		for (int j = 0; j < w.count(); ++j) {
			if (j == i || !w.active(j)) continue;
			float s = a.arch == Archetype::Loyal ? -strength(w, j) : strength(w, j);
			if (!rivals(w, i, j)) s += 100.0f;
			s += a.rng.unit() * 0.05f;
			if (s > bestScore) {
				bestScore = s;
				best = j;
			}
		}
		if (best < 0) continue;
		a.friendIdx = best;
		a.bond[static_cast<size_t>(best)] = std::max(a.bond[static_cast<size_t>(best)], a.arch == Archetype::Loyal ? 0.9f : 0.5f);
		Brain& f = w.brain(best);
		f.bond[static_cast<size_t>(i)] = std::max(f.bond[static_cast<size_t>(i)], 0.35f);
		if (a.arch == Archetype::Loyal) {
			w.emit(EventType::Befriend, i, best);
			setFace(a, Face::Happy, 40);
		}
	}
}

// ================================================================== events from the match
void noteAttack(World& w, int at, int vi, float weight) {
	if (at < 0 || vi < 0 || at == vi) return;
	Brain& A = w.brain(at);
	Brain& V = w.brain(vi);
	V.lastHitBy = at;
	V.lastHitAt = w.tick;
	const size_t ia = static_cast<size_t>(at), iv = static_cast<size_t>(vi);
	// The victim remembers.
	V.grudge[ia] = clampf(V.grudge[ia] + weight * (0.25f + 0.75f * V.traits.grudge), 0.0f, 1.0f);
	V.bond[ia] = clampf(V.bond[ia] - 0.35f * weight, -1.0f, 1.0f);
	if (V.faceTicks <= 0 || V.face != Face::Sad) setFace(V, V.traits.grudge > 0.6f ? Face::Angry : Face::Scared, 24);
	// A bully knocked hard by someone smaller backs off from them (its contradiction).
	if (V.arch == Archetype::Bully && weight >= 0.7f && w.body(at).mass < w.body(vi).mass * 0.95f && V.spare != at) {
		V.spare = at;
		V.grudge[ia] = 0.0f;
		if (tookRare(w)) w.emit(EventType::Spare, vi, at);
	}
	// The attacker: a vengeance served settles the score; an ally struck is a betrayal.
	if (A.goal == Goal::Revenge && A.goalTarget == vi) {
		A.grudge[iv] *= 0.3f;
		setFace(A, Face::Happy, 30);
	}
	if (A.friendIdx == vi && A.arch == Archetype::Opportunist && !A.betrayed) {
		A.betrayed = true;
		w.emit(EventType::Betray, at, vi);
		V.grudge[ia] = 1.0f;
		V.bond[ia] = -1.0f;
	}
	if (A.arch == Archetype::Coward) {
		setFace(A, Face::Happy, 18); // the nervous little smile of the low blow...
		setGoal(w, at, Goal::Flee, -1, -1, 50); // ...and off it runs before seeing the result
	}
	// Witnesses.
	for (int k = 0; k < w.count(); ++k) {
		if (k == at || k == vi || !w.active(k)) continue;
		Brain& K = w.brain(k);
		const size_t ik = static_cast<size_t>(k);
		(void)ik;
		// Loyal: borrowed rancour against whoever hit its friend.
		if (K.friendIdx == vi && K.arch != Archetype::Opportunist)
			K.grudge[ia] = clampf(K.grudge[ia] + weight * 0.8f * K.traits.loyalty, 0.0f, 1.0f);
		// Peacemaker: counts the blows it sees; the same bully over and over and it takes sides.
		if (K.arch == Archetype::Peacemaker && dist(w, k, vi) < 5.0f) {
			if (K.blows[ia] < 250) ++K.blows[ia];
			if (K.blows[ia] >= 4 && !K.patienceLost && tookRare(w)) {
				K.patienceLost = true;
				K.grudge[ia] = 1.0f;
				K.personality.aggression = std::max(K.personality.aggression, 0.8f);
				setGoal(w, k, Goal::Revenge, at);
				setFace(K, Face::Angry, 60);
				w.emit(EventType::Grudge, k, at);
			}
		}
	}
}

void noteBump(World& w, int a, int b, float speed) {
	// An accident still leaves a mark on the touchy ones (the chaotic never even notices).
	const float k = clampf((speed - 2.0f) * 0.06f, 0.0f, 0.15f);
	if (k <= 0.0f) return;
	Brain& A = w.brain(a);
	Brain& B = w.brain(b);
	A.grudge[static_cast<size_t>(b)] = clampf(A.grudge[static_cast<size_t>(b)] + k * A.traits.grudge, 0.0f, 1.0f);
	B.grudge[static_cast<size_t>(a)] = clampf(B.grudge[static_cast<size_t>(a)] + k * B.traits.grudge, 0.0f, 1.0f);
}

void noteEliminated(World& w, int i) {
	Brain& V = w.brain(i);
	int killer = -1;
	if (V.lastHitBy >= 0 && w.tick - V.lastHitAt < static_cast<uint32_t>(secondsToTicks(2.5f)) && w.active(V.lastHitBy))
		killer = V.lastHitBy;
	if (killer >= 0) {
		Brain& K = w.brain(killer);
		if (K.arch == Archetype::Proud || (K.arch == Archetype::Bully && K.rng.unit() < 0.7f)) {
			const int ticks = K.arch == Archetype::Proud ? 50 : 28;
			setGoal(w, killer, Goal::Pose, i, -1, ticks);
			setFace(K, Face::Happy, ticks);
			w.emit(EventType::Taunt, killer, i);
		} else if (K.grudge[static_cast<size_t>(i)] > 0.5f) {
			setFace(K, Face::Happy, 30); // the score is settled
		}
		K.grudge[static_cast<size_t>(i)] = 0.0f;
	}
	for (int k = 0; k < w.count(); ++k) {
		if (k == i || !w.active(k)) continue;
		Brain& K = w.brain(k);
		if (K.arch == Archetype::Chaotic) setFace(K, Face::Happy, 25); // cheers for anyone's fall
		if (K.friendIdx == i) {
			K.friendIdx = -1;
			if (K.arch == Archetype::Loyal) {
				setGoal(w, k, Goal::Mourn, killer, -1, 40);
				setFace(K, Face::Sad, 40);
				w.emit(EventType::Mourn, k, i);
				if (killer >= 0) K.grudge[static_cast<size_t>(killer)] = 1.0f;
			}
		}
	}
}

// ================================================================== goals
bool friendly(const World& w, int i, int j) {
	if (j < 0 || j == i) return false;
	const Brain& a = brainOf(w, i);
	if (a.bond.empty() || a.bond[static_cast<size_t>(j)] < 0.45f) return false;
	if (a.arch == Archetype::Opportunist && w.activeCount() <= 3) return false; // its moment
	if (a.arch == Archetype::Chaotic) return false; // pushes friends too
	return true;
}

float targetBias(const World& w, int i, int j) {
	const Brain& a = brainOf(w, i);
	const size_t sj = static_cast<size_t>(j);
	float s = 1.0f + 1.6f * a.grudge[sj] - 0.7f * std::max(0.0f, a.bond[sj]);
	if (a.spare == j) s -= 1.5f;
	switch (a.arch) {
	case Archetype::Bully: s += 0.8f * (1.0f - clampf(strength(w, j) / (strength(w, i) + 0.01f), 0.0f, 1.5f)); break;
	case Archetype::Proud: s += 0.6f * clampf(strength(w, j) / (strength(w, i) + 0.01f) - 0.6f, 0.0f, 1.0f); break;
	case Archetype::Opportunist: {
		const Brain& b = brainOf(w, j);
		if (b.stun > 0 || attacking(w, j) >= 0 || b.action == Action::Recover) s += 1.0f; // busy or off balance
		break;
	}
	default: break;
	}
	return s;
}

static void chooseGoal(World& w, int i) {
	Brain& a = w.brain(i);
	const Personality& per = a.personality;
	const Traits& tr = a.traits;
	const ModeKind mode = w.cfg.mode.kind;
	const bool race = mode != ModeKind::LastStanding;
	const b2Vec2 me = pos(w, i);
	const Goal was = a.goal;
	const int wasTarget = a.goalTarget;

	Goal best = Goal::Objective;
	int bestT = -1, bestO = -1;
	float bestS = race ? 1.0f : 0.55f + 0.3f * (1.0f - per.aggression);
	auto offer = [&](Goal g, int t, int o, float s) {
		if (g == was && t == wasTarget) s += 0.15f; // stick with what it was doing
		if (s > bestS) {
			bestS = s;
			best = g;
			bestT = t;
			bestO = o;
		}
	};
	const float reach = race ? 2.6f : 9.0f;

	// Revenge: the biggest grudge within reach.
	if (a.arch != Archetype::Chaotic) {
		for (int j = 0; j < w.count(); ++j) {
			if (j == i || !w.active(j) || j == a.spare) continue;
			const float g = a.grudge[static_cast<size_t>(j)];
			if (g < 0.25f) continue;
			const float d = dist(w, i, j);
			if (d > reach) continue;
			float s = g * (0.7f + 1.1f * tr.grudge) * (0.6f + 0.6f * tr.volatility);
			if (race) s *= 0.9f;
			offer(Goal::Revenge, j, -1, s);
		}
	}

	// Hunt: the bully picks the weak, the proud the strong.
	if (a.arch == Archetype::Bully || a.arch == Archetype::Proud) {
		int pick = -1;
		float pickS = -1e9f;
		for (int j = 0; j < w.count(); ++j) {
			if (!rivals(w, i, j) || !w.active(j) || j == a.spare || friendly(w, i, j)) continue;
			const float d = dist(w, i, j);
			if (d > reach) continue;
			float s = targetBias(w, i, j) - 0.08f * d;
			if (a.arch == Archetype::Proud && w.leaderIdx == j) s += 0.6f;
			if (s > pickS) {
				pickS = s;
				pick = j;
			}
		}
		if (pick >= 0) offer(Goal::Hunt, pick, -1, (race ? 0.55f : 0.75f) + 0.6f * per.aggression * (0.5f + 0.5f * tr.ego));
	}

	// Guard: stick with the friend, more so when someone is on it.
	if (a.friendIdx >= 0 && w.active(a.friendIdx) && a.arch != Archetype::Opportunist) {
		const int th = threatTo(w, i, a.friendIdx, 3.0f);
		const float d = dist(w, i, a.friendIdx);
		float s = tr.loyalty * (th >= 0 ? 1.4f : (race ? (d < 5.0f ? 0.95f : 0.0f) : 0.75f));
		offer(Goal::Guard, a.friendIdx, th, s);
	}

	// Lurk: circle a fight and wait for someone to come out of it off balance.
	int victim = -1;
	const int fighter = fightNear(w, i, me, race ? 3.0f : 5.0f, victim);
	if (fighter >= 0 && (a.arch == Archetype::Opportunist || tr.cunning > 0.7f) && !race)
		offer(Goal::Lurk, victim, fighter, 0.4f + 0.8f * tr.cunning);

	// Separate: the peacemaker steps in.
	if (fighter >= 0 && (a.arch == Archetype::Peacemaker || tr.empathy > 0.85f) && !a.patienceLost)
		offer(Goal::Separate, fighter, victim, 0.5f + 0.8f * tr.empathy);

	// Flee: the coward keeps away from the crowd (and from whoever it spared).
	if (a.arch == Archetype::Coward || per.caution > 0.85f || a.spare >= 0) {
		int crowd = 0;
		for (int j = 0; j < w.count(); ++j)
			if (rivals(w, i, j) && w.active(j) && dist(w, i, j) < 2.2f) ++crowd;
		const float s = per.caution * (0.45f + 0.35f * static_cast<float>(crowd)) + (a.arch == Archetype::Coward ? 0.25f : 0.0f);
		if (crowd > 0 || !race) offer(Goal::Flee, -1, -1, race ? s * 0.8f : s);
	}

	// The opportunist turns on its ally when there are only three left.
	if (a.arch == Archetype::Opportunist && a.friendIdx >= 0 && w.active(a.friendIdx) && w.activeCount() <= 3 && !a.betrayed)
		offer(Goal::Hunt, a.friendIdx, -1, 1.5f);

	bestS += a.rng.unit() * 0.15f * per.chaos;
	(void)bestS;
	a.goal = best;
	a.goalTarget = bestT;
	a.goalOther = bestO;
	a.goalTicks = 0;
	if (best != was || bestT != wasTarget) {
		if (best == Goal::Revenge) w.emit(EventType::Grudge, i, bestT);
		else if (best == Goal::Guard && bestO >= 0) w.emit(EventType::Protect, i, bestT, 0.0f, bestO);
		else if (best == Goal::Separate) w.emit(EventType::Separate, i, bestT, 0.0f, bestO);
	}
}

void socialTick(World& w, int i) {
	Brain& a = w.brain(i);
	if (a.grudge.empty()) return;
	// Grudges fade, slowly for the spiteful. Bonds drift back to neutral.
	const float fade = 0.0006f + 0.004f * (1.0f - a.traits.grudge);
	for (size_t j = 0; j < a.grudge.size(); ++j) a.grudge[j] = std::max(0.0f, a.grudge[j] - fade);

	if (a.faceTicks > 0) --a.faceTicks;

	// Timed goals run out; then it thinks again right away.
	if (a.goal == Goal::Pose || a.goal == Goal::Mourn || (a.goal == Goal::Flee && a.goalTicks > 0)) {
		if (--a.goalTicks <= 0) {
			const Goal was = a.goal;
			const int t = a.goalTarget;
			a.goal = Goal::Objective;
			a.goalTarget = -1;
			a.thinkIn = 0;
			if (was == Goal::Mourn && t >= 0 && w.active(t)) {
				setGoal(w, i, Goal::Revenge, t);
				w.emit(EventType::Grudge, i, t);
				a.thinkIn = secondsToTicks(1.5f);
			}
		}
	} else if (a.goalTarget >= 0 && !w.active(a.goalTarget)) {
		a.thinkIn = 0;
	}
	if (a.goal != Goal::Pose && a.goal != Goal::Mourn && !(a.goal == Goal::Flee && a.goalTicks > 0) && --a.thinkIn <= 0) {
		a.thinkIn = 15 + static_cast<int>(a.personality.reaction * 20.0f) + a.rng.rangeInt(0, 10);
		chooseGoal(w, i);
	}

	// The face: what just happened wins; otherwise what it is up to.
	if (a.faceTicks <= 0) {
		Face f = Face::Neutral;
		const int t = a.goalTarget;
		const bool near = t >= 0 && w.active(t) && dist(w, i, t) < 2.5f;
		switch (a.goal) {
		case Goal::Revenge:
		case Goal::Hunt: f = near ? Face::Angry : Face::Neutral; break;
		case Goal::Guard: f = a.goalOther >= 0 ? Face::Angry : Face::Happy; break;
		case Goal::Flee: f = Face::Scared; break;
		case Goal::Pose: f = Face::Happy; break;
		case Goal::Mourn: f = Face::Sad; break;
		case Goal::Separate: f = Face::Scared; break;
		default: break;
		}
		if (a.action == Action::Push || a.action == Action::Windup || a.action == Action::Dash) f = Face::Angry;
		if (a.threat >= 0) f = Face::Scared;
		if (a.arch == Archetype::Chaotic && a.burst < 0 && f == Face::Neutral) f = Face::Happy;
		a.face = f;
	}
}

} // namespace arena::detail
