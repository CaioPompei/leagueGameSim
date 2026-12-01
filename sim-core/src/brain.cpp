#include "brain.h"

#include <algorithm>

namespace arena::detail {

namespace {

b2Vec2 pos(const World& w, int i) {
	const Body& b = w.body(i);
	return {b.x, b.y};
}

b2Vec2 vel(const World& w, int i) {
	const Body& b = w.body(i);
	return {b.vx, b.vy};
}

bool rivals(const World& w, int i, int j) { return j != i && w.team(j) != w.team(i); }

bool movable(const Body& b) { return b2Body_IsEnabled(b.id) && b2Body_GetType(b.id) == b2_dynamicBody; }

// Of the two directions perpendicular to `dir`, the one closer to `prefer`.
b2Vec2 sideOf(b2Vec2 dir, b2Vec2 prefer, float fallback) {
	b2Vec2 perp = {-dir.y, dir.x};
	float d = dot(perp, prefer);
	if (d < -1e-4f || (d <= 1e-4f && fallback < 0.0f)) perp = vmul(perp, -1.0f);
	return perp;
}

} // namespace

// ================================================================== manoeuvres
bool canCharge(const World& w, int i) {
	const Brain& a = w.brains.get(w.competitor(i));
	return a.cooldown <= 0 && a.action == Action::Cruise && a.stun <= 0;
}

void startCharge(World& w, int i, int target) {
	Brain& a = w.brain(i);
	a.action = Action::Windup;
	a.actionTicks = secondsToTicks(0.45f + 0.25f * a.personality.reaction); // a visible run-up
	a.dashTarget = target;
	a.pushTicks = 0;
}

void startDodge(World& w, int i, b2Vec2 dir, int ticks) {
	Brain& a = w.brain(i);
	a.action = Action::Dodge;
	a.actionTicks = ticks;
	a.dodgeDir = vnorm(dir);
	a.pushTicks = 0;
}

bool runManoeuvre(World& w, int i) {
	Brain& a = w.brain(i);
	if (a.cooldown > 0) --a.cooldown;
	if (a.stun > 0) {
		--a.stun;
		if (a.action == Action::Windup) a.action = Action::Cruise; // knocked out of it
		w.coast(i);
		return true;
	}
	const Stats& st = w.stat(i);
	const Personality& per = a.personality;
	switch (a.action) {
	case Action::Cruise: return false;

	case Action::Windup: {
		if (a.dashTarget < 0 || !w.active(a.dashTarget)) {
			a.action = Action::Cruise;
			return false;
		}
		b2Vec2 me = pos(w, i), them = pos(w, a.dashTarget);
		b2Vec2 dir = vnorm(vsub(them, me));
		if (--a.actionTicks > 0) {
			w.want(i, vmul(dir, -0.35f * st.speed), 1.2f); // backs off slowly, eyes on the target
			return true;
		}
		// Launch, aiming a little ahead of where the target is going.
		b2Vec2 aim = vadd(them, vmul(vel(w, a.dashTarget), 0.2f));
		a.dashDir = vnorm(vsub(aim, me));
		if (vlen(a.dashDir) < 0.5f) a.dashDir = dir;
		const float dashSpeed = st.speed * (1.0f + 0.35f * per.aggression);
		const Body& b = w.body(i);
		Intent& in = w.intent(i);
		in.hasImpulse = true;
		in.impulse = vmul(vsub(vmul(a.dashDir, dashSpeed), vel(w, i)), b.mass);
		w.coast(i);
		w.emit(EventType::Dash, i, a.dashTarget, dashSpeed);
		a.action = Action::Dash;
		a.actionTicks = 24;
		a.cooldown = 70 + static_cast<int>((1.0f - per.aggression) * 90.0f) + a.rng.rangeInt(0, 40);
		return true;
	}

	case Action::Dash: {
		w.coast(i);
		--a.actionTicks;
		if (a.actionTicks <= 0 || (a.actionTicks < 18 && vlen(vel(w, i)) < 0.8f)) {
			a.action = Action::Recover;
			a.actionTicks = 6;
		}
		return true;
	}

	case Action::Recover: {
		w.coast(i);
		if (--a.actionTicks <= 0) a.action = Action::Cruise;
		return true;
	}

	case Action::Dodge: {
		w.want(i, vmul(a.dodgeDir, st.speed * 1.4f), 2.2f);
		if (--a.actionTicks <= 0) a.action = Action::Cruise;
		return true;
	}
	}
	return false;
}

// ================================================================== perception
bool senseRivals(World& w, int i, const SenseOptions& opt) {
	Brain& a = w.brain(i);
	const Personality& per = a.personality;
	const b2Vec2 me = pos(w, i);

	// 1. Someone dashing at me?
	int threat = -1;
	float best = 2.8f;
	for (int j = 0; j < w.count(); ++j) {
		if (!rivals(w, i, j) || !w.active(j)) continue;
		const Brain& bj = w.brains.get(w.competitor(j));
		if (bj.action != Action::Dash && bj.action != Action::Windup) continue;
		b2Vec2 d = vsub(me, pos(w, j));
		float dist = vlen(d);
		if (dist > best || dist < 1e-3f) continue;
		b2Vec2 heading = bj.action == Action::Dash ? bj.dashDir : vnorm(vsub(me, pos(w, j)));
		if (bj.action == Action::Windup && bj.dashTarget != i) continue;
		if (dot(heading, vmul(d, 1.0f / dist)) < 0.75f) continue;
		best = dist;
		threat = j;
	}
	if (threat >= 0 && opt.allowDodge) {
		if (a.threat != threat) {
			a.threat = threat;
			// Noticing and reacting in time depends on the personality.
			float chance = 0.15f + 0.45f * per.caution + 0.35f * (1.0f - per.reaction) - 0.15f * per.aggression;
			a.dodgeIn = a.rng.unit() < chance ? 1 + static_cast<int>(per.reaction * 10.0f) : -1;
		}
		if (a.dodgeIn > 0) {
			--a.dodgeIn;
		} else if (a.dodgeIn == 0) {
			a.dodgeIn = -1;
			const Brain& bt = w.brains.get(w.competitor(threat));
			b2Vec2 heading = bt.action == Action::Dash ? bt.dashDir : vnorm(vsub(me, pos(w, threat)));
			startDodge(w, i, sideOf(heading, opt.safeDir, a.side), 14);
			return true;
		}
	} else if (threat < 0) {
		a.threat = -1;
		a.dodgeIn = -1;
	}

	// 2. Stuck leaning on someone? Break it up: back off and ram them, or slip to the side.
	int touching = -1;
	for (int j = 0; j < w.count(); ++j) {
		if (j == i || !w.active(j)) continue;
		b2Vec2 d = vsub(pos(w, j), me);
		float reach = w.sizeOf(i) + w.sizeOf(j) + 0.08f;
		if (dot(d, d) > reach * reach) continue;
		if (vlen(vsub(vel(w, j), vel(w, i))) > 0.8f) continue;
		touching = j;
		break;
	}
	if (touching < 0) {
		a.pushWith = -1;
		a.pushTicks = 0;
		return false;
	}
	if (touching != a.pushWith) {
		a.pushWith = touching;
		a.pushTicks = 0;
	}
	if (++a.pushTicks < 18 + static_cast<int>(per.caution * 18.0f)) return false;
	a.pushTicks = 0;
	if (opt.allowCharge && rivals(w, i, touching) && canCharge(w, i) &&
	    a.rng.unit() < 0.25f + 0.65f * per.aggression) {
		startCharge(w, i, touching);
		return true;
	}
	if (!opt.allowDodge) return false;
	b2Vec2 away = vnorm(vsub(me, pos(w, touching)));
	b2Vec2 slip = vadd(sideOf(away, opt.safeDir, a.side), vmul(away, 0.5f));
	startDodge(w, i, slip, 12);
	return true;
}

b2Vec2 avoidance(World& w, int i, b2Vec2 fwd, float speed, bool avoidRivals) {
	Brain& a = w.brain(i);
	const Personality& per = a.personality;
	const b2Vec2 me = pos(w, i);
	const float r = w.sizeOf(i);
	const float look = 1.0f + speed * 0.45f;
	const b2Vec2 perp = {-fwd.y, fwd.x};
	// Careful competitors give obstacles a wide berth; reckless ones cut close.
	const float margin = 0.12f + 0.4f * per.caution;
	b2Vec2 steer = {0.0f, 0.0f};

	auto consider = [&](b2Vec2 c, float rad, float weight) {
		b2Vec2 d = vsub(c, me);
		float t = dot(d, fwd);
		if (t < -rad || t > look + rad) return;
		float lat = dot(d, perp);
		float clear = rad + r + margin;
		float alat = lat < 0.0f ? -lat : lat;
		if (alat >= clear) return;
		float sideSign = lat > 0.05f ? -1.0f : lat < -0.05f ? 1.0f : a.side;
		float ahead = clampf(t / look, 0.0f, 1.0f);
		float urgency = (1.0f - ahead) * (clear - alat) / clear;
		steer = vadd(steer, vmul(perp, sideSign * speed * 1.8f * urgency * weight));
	};

	for (size_t k = 0; k < w.obstacleEntities.size(); ++k) {
		const Entity e = w.obstacleEntities[k];
		const Body& ob = w.bodies.get(e);
		const Shape& sh = w.shapes.get(e);
		const ObstacleKind kind = w.obstacles.get(e).kind;
		if (kind == ObstacleKind::Bumper) {
			consider({ob.x, ob.y}, sh.radius, 0.6f + 0.6f * per.caution);
		} else if (kind == ObstacleKind::Spinner) {
			consider({ob.x, ob.y}, sh.halfW, 1.2f); // the whole circle its arm sweeps
		} else {
			// Closest point of the (rotated) wall to me.
			b2CosSin cs = b2ComputeCosSin(ob.angle);
			b2Vec2 d = vsub(me, {ob.x, ob.y});
			float lx = cs.cosine * d.x + cs.sine * d.y;
			float ly = -cs.sine * d.x + cs.cosine * d.y;
			lx = clampf(lx, -sh.halfW, sh.halfW);
			ly = clampf(ly, -sh.halfH, sh.halfH);
			b2Vec2 closest = {ob.x + cs.cosine * lx - cs.sine * ly, ob.y + cs.sine * lx + cs.cosine * ly};
			consider(closest, 0.05f, 1.2f);
		}
	}
	if (avoidRivals) {
		for (int j = 0; j < w.count(); ++j) {
			if (j == i) continue;
			const Contestant& c = w.contestant(j);
			bool solid = c.status == Status::Active || c.frozen; // ice blocks are in the way too
			if (!solid || j == a.dashTarget) continue;
			// Only overtake rivals that are slower along the way.
			if (c.status == Status::Active && dot(vel(w, j), fwd) > dot(vel(w, i), fwd) + 0.3f) continue;
			consider(pos(w, j), w.sizeOf(j), 0.7f);
		}
	}
	return steer;
}

// ================================================================== impacts
void onImpact(World& w, int ia, int ib, b2Vec2 n, float speed) {
	Brain& A = w.brain(ia);
	Brain& B = w.brain(ib);
	Body& ba = w.body(ia);
	Body& bb = w.body(ib);
	const bool dashA = A.action == Action::Dash;
	const bool dashB = B.action == Action::Dash;
	// Every real hit pops both bodies apart; a dash hits much harder.
	const float pop = clampf((speed - 1.2f) * 0.35f, 0.0f, 2.0f);
	const float kB = pop + (dashA ? 0.8f + 1.0f * A.personality.aggression : 0.0f);
	const float kA = pop + (dashB ? 0.8f + 1.0f * B.personality.aggression : 0.0f);
	const float total = ba.mass + bb.mass;
	const float shareB = 2.0f * ba.mass / total; // heavier hitters send lighter victims further
	const float shareA = 2.0f * bb.mass / total;
	if (kB > 0.0f && movable(bb)) {
		b2Body_ApplyLinearImpulseToCenter(bb.id, vmul(n, bb.mass * kB * shareB), true);
		B.stun = std::max(B.stun, secondsToTicks(0.06f + 0.07f * kB * shareB));
	}
	if (kA > 0.0f && movable(ba)) {
		b2Body_ApplyLinearImpulseToCenter(ba.id, vmul(n, -ba.mass * kA * shareA), true);
		A.stun = std::max(A.stun, secondsToTicks(0.06f + 0.07f * kA * shareA));
	}
	if (dashA) {
		A.action = Action::Recover;
		A.actionTicks = 8;
	}
	if (dashB) {
		B.action = Action::Recover;
		B.actionTicks = 8;
	}
}

} // namespace arena::detail
