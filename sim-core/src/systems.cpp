// World setup and the systems that run every tick, in the order Simulation::step calls them:
//
//   phase -> brain -> idle brake -> steering -> physics -> sync -> rules -> leader -> end
//
// Systems only talk through components and the World's match state. Mode-specific behaviour is
// delegated to the ModeRules template (modes.cpp).

#include "brain.h"
#include "modes.h"

#include <algorithm>
#include <cstdint>

namespace arena::detail {

// ================================================================== setup
namespace {

void* userDataFor(Entity e) { return reinterpret_cast<void*>(static_cast<intptr_t>(e) + 1); }

Entity entityFromBody(b2BodyId body) {
	intptr_t tag = reinterpret_cast<intptr_t>(b2Body_GetUserData(body));
	return tag > 0 ? static_cast<Entity>(tag - 1) : ecs::kNull;
}

void buildPieces(World& w) {
	const ArenaDef& a = w.cfg.arena;
	w.finishLine = w.create(kTagFinishLine);
	w.markers.add(w.finishLine, Marker{0.0f, a.finish.y, 0.0f, 0.0f});
	w.spawnLine = w.create(kTagSpawnLine);
	w.markers.add(w.spawnLine, Marker{0.0f, a.spawn.y, 0.0f, a.spawn.margin});
	w.platform = w.create(kTagPlatform);
	w.markers.add(w.platform, Marker{a.platform.x, a.platform.y, a.platform.radius, 0.0f});
}

void buildWalls(World& w) {
	const float W = w.cfg.arena.width, H = w.cfg.arena.height, t = 0.5f;
	w.wallEntity = w.create(kTagWall);
	b2BodyDef bd = b2DefaultBodyDef();
	bd.userData = userDataFor(w.wallEntity);
	b2BodyId body = b2CreateBody(w.physics, &bd);
	b2ShapeDef sd = b2DefaultShapeDef();
	sd.material.friction = 0.2f;
	sd.material.restitution = 0.4f;
	sd.enableHitEvents = true;
	b2Polygon top = b2MakeOffsetBox(W * 0.5f + t, t * 0.5f, {W * 0.5f, -t * 0.5f}, b2Rot_identity);
	b2Polygon bottom = b2MakeOffsetBox(W * 0.5f + t, t * 0.5f, {W * 0.5f, H + t * 0.5f}, b2Rot_identity);
	b2Polygon left = b2MakeOffsetBox(t * 0.5f, H * 0.5f + t, {-t * 0.5f, H * 0.5f}, b2Rot_identity);
	b2Polygon right = b2MakeOffsetBox(t * 0.5f, H * 0.5f + t, {W + t * 0.5f, H * 0.5f}, b2Rot_identity);
	b2CreatePolygonShape(body, &sd, &top);
	b2CreatePolygonShape(body, &sd, &bottom);
	b2CreatePolygonShape(body, &sd, &left);
	b2CreatePolygonShape(body, &sd, &right);
	Body b;
	b.id = body;
	w.bodies.add(w.wallEntity, b);
}

void buildObstacles(World& w) {
	for (size_t j = 0; j < w.cfg.arena.obstacles.size(); ++j) {
		const ObstacleDef& o = w.cfg.arena.obstacles[j];
		uint32_t tagBits = kTagObstacle;
		if (o.kind == ObstacleKind::Bumper) tagBits |= kTagBumper;
		if (o.kind == ObstacleKind::Spinner) tagBits |= kTagSpinner;
		if (o.kind == ObstacleKind::Wall) tagBits |= kTagWall;
		Entity e = w.create(tagBits);
		w.obstacleEntities.push_back(e);
		w.obstacles.add(e, Obstacle{static_cast<int>(j), o.kind});

		Shape shape;
		shape.friction = 0.3f;
		shape.restitution = o.kind == ObstacleKind::Bumper ? std::max(o.bounce, 0.9f) : o.bounce;
		if (o.kind == ObstacleKind::Bumper) {
			shape.geometry = Shape::Geometry::Circle;
			shape.radius = o.radius;
		} else {
			shape.geometry = Shape::Geometry::Box;
			shape.halfW = o.w * 0.5f;
			shape.halfH = o.h * 0.5f;
		}
		w.shapes.add(e, shape);

		b2BodyDef bd = b2DefaultBodyDef();
		bd.position = {o.x, o.y};
		bd.rotation = b2MakeRot(o.angle);
		bd.userData = userDataFor(e);
		if (o.kind == ObstacleKind::Spinner) {
			bd.type = b2_kinematicBody;
			bd.angularVelocity = o.spin;
		}
		b2BodyId body = b2CreateBody(w.physics, &bd);
		b2ShapeDef sd = b2DefaultShapeDef();
		sd.material.friction = shape.friction;
		sd.material.restitution = shape.restitution;
		sd.enableHitEvents = true;
		if (shape.geometry == Shape::Geometry::Circle) {
			b2Circle c = {{0.0f, 0.0f}, shape.radius};
			b2CreateCircleShape(body, &sd, &c);
		} else {
			b2Polygon p = b2MakeBox(shape.halfW, shape.halfH);
			b2CreatePolygonShape(body, &sd, &p);
		}
		Body b;
		b.id = body;
		b.x = o.x;
		b.y = o.y;
		b.angle = o.angle;
		w.bodies.add(e, b);
	}
}

void buildCompetitors(World& w) {
	const int n = static_cast<int>(w.cfg.competitors.size());
	// Entities first, so the mode template can address them while placing them.
	for (int i = 0; i < n; ++i) {
		Entity e = w.create(kTagCompetitor);
		w.competitorEntities.push_back(e);
	}
	std::vector<b2Vec2> spawns = w.rules->spawnPoints(w, n);
	const bool side = w.cfg.arena.view == ViewKind::Side;
	for (int i = 0; i < n; ++i) {
		const CompetitorDef& d = w.cfg.competitors[static_cast<size_t>(i)];
		const Entity e = w.competitor(i);

		Contestant c;
		c.index = i;
		w.contestants.add(e, c);
		w.teams.add(e, Team{d.team >= 0 ? d.team : -(i + 1)}); // negative = a team of one
		w.stats.add(e, Stats{d.speed, d.accel});
		w.intents.add(e, Intent{});
		w.moods.add(e, Mood{});
		w.relations.add(e, Relations{});

		Brain brain;
		brain.personality = d.personality;
		brain.rng = Pcg32(w.cfg.seed, 100u + static_cast<uint64_t>(i));
		brain.decideIn = brain.rng.rangeInt(0, 20);
		brain.wander = brain.rng.signedUnit() * 0.5f;
		brain.side = (i % 2 == 0) ? 1.0f : -1.0f;
		w.brains.add(e, brain);

		Shape shape;
		const float s = std::max(0.1f, d.size);
		shape.geometry = d.shape == ShapeKind::Box        ? Shape::Geometry::RoundedBox
		                 : d.shape == ShapeKind::Triangle ? Shape::Geometry::Triangle
		                                                  : Shape::Geometry::Circle;
		shape.radius = s;
		shape.density = std::max(0.05f, d.density);
		shape.friction = d.friction;
		shape.restitution = clampf(d.bounce, 0.0f, 1.0f);
		w.shapes.add(e, shape);

		b2BodyDef bd = b2DefaultBodyDef();
		bd.type = b2_dynamicBody;
		bd.position = spawns[static_cast<size_t>(i)];
		bd.linearDamping = side ? 0.05f : 1.2f;
		bd.angularDamping = 2.0f;
		bd.userData = userDataFor(e);
		b2BodyId body = b2CreateBody(w.physics, &bd);

		b2ShapeDef sd = b2DefaultShapeDef();
		sd.density = shape.density;
		sd.material.friction = shape.friction;
		sd.material.restitution = shape.restitution;
		sd.enableHitEvents = true;
		if (shape.geometry == Shape::Geometry::RoundedBox) {
			b2Polygon p = b2MakeRoundedBox(s * 0.9f, s * 0.9f, s * 0.1f);
			b2CreatePolygonShape(body, &sd, &p);
		} else if (shape.geometry == Shape::Geometry::Triangle) {
			b2Vec2 pts[3] = {{0.0f, -s}, {s * 0.8660254f, s * 0.5f}, {-s * 0.8660254f, s * 0.5f}};
			b2Hull hull = b2ComputeHull(pts, 3);
			b2Polygon p = b2MakePolygon(&hull, s * 0.08f);
			b2CreatePolygonShape(body, &sd, &p);
		} else {
			b2Circle circle = {{0.0f, 0.0f}, s};
			b2CreateCircleShape(body, &sd, &circle);
		}
		Body b;
		b.id = body;
		b.mass = b2Body_GetMass(body);
		w.bodies.add(e, b);
	}
}

} // namespace

void buildWorld(World& w) {
	b2WorldDef wd = b2DefaultWorldDef();
	float g = w.cfg.arena.view == ViewKind::Side ? w.cfg.arena.gravity : 0.0f;
	wd.gravity = {0.0f, g};
	wd.hitEventThreshold = 1.0f;
	wd.enableSleep = false;
	wd.workerCount = 1;
	w.physics = b2CreateWorld(&wd);
	w.rules = &rulesFor(w.cfg.mode.kind);
	w.finishDir = w.cfg.arena.finish.y < w.cfg.arena.spawn.y ? -1.0f : 1.0f;

	// Box2D body creation order is part of the deterministic state: walls, obstacles, competitors.
	buildPieces(w);
	if (w.cfg.arena.walls) buildWalls(w);
	buildObstacles(w);
	buildCompetitors(w);
	setupSocial(w);

	w.nextBottomPlace = w.count();
	w.phase = Phase::Countdown;
	w.phaseTicksLeft = std::max(1, secondsToTicks(w.cfg.mode.countdownSeconds));
	w.emit(EventType::MatchStart);
	w.emit(EventType::PhaseChange, -1, -1, 0.0f, static_cast<int>(Phase::Countdown));
	syncSystem(w);
}

// ================================================================== shared match actions
void enterPhase(World& w, Phase p, int ticks) {
	w.phase = p;
	w.phaseTicksLeft = std::max(1, ticks);
	w.phaseStartTick = w.tick;
	w.emit(EventType::PhaseChange, -1, -1, static_cast<float>(ticks) * kDt, static_cast<int>(p));
	w.rules->onEnterPhase(w, p);
}

void declareWinnerIfPlaced(World& w) {
	if (w.winnerIdx >= 0) return;
	for (int i = 0; i < w.count(); ++i) {
		if (w.contestant(i).place == 1) {
			w.winnerIdx = i;
			w.winnerTick = w.tick;
			w.emit(EventType::Winner, i);
			return;
		}
	}
}

void finishCompetitor(World& w, int i) {
	Contestant& c = w.contestant(i);
	Body& b = w.body(i);
	c.status = Status::Finished;
	c.place = w.nextTopPlace++;
	c.finishTick = w.tick;
	b2Body_Disable(b.id);
	b.vx = b.vy = 0.0f;
	w.emit(EventType::Finished, i, -1, 0.0f, c.place);
	declareWinnerIfPlaced(w);
}

void eliminate(World& w, int i, bool frozen) {
	Contestant& c = w.contestant(i);
	Body& b = w.body(i);
	c.status = Status::Eliminated;
	c.place = w.nextBottomPlace--;
	if (frozen) {
		c.frozen = true;
		b2Body_SetLinearVelocity(b.id, {0.0f, 0.0f});
		b2Body_SetAngularVelocity(b.id, 0.0f);
		b2Body_SetType(b.id, b2_staticBody); // becomes an ice block others bump into
		w.emit(EventType::Frozen, i);
	} else {
		b2Body_Disable(b.id);
	}
	b.vx = b.vy = 0.0f;
	w.emit(EventType::Eliminated, i, -1, 0.0f, c.place);
	noteEliminated(w, i);
	declareWinnerIfPlaced(w);
}

void rankRemainingAndCelebrate(World& w) {
	std::vector<int> rest;
	for (int i = 0; i < w.count(); ++i)
		if (w.active(i)) rest.push_back(i);
	std::stable_sort(rest.begin(), rest.end(),
	                 [&](int x, int y) { return w.rules->progress(w, x) > w.rules->progress(w, y); });
	for (int i : rest) {
		Contestant& c = w.contestant(i);
		c.place = w.nextTopPlace++;
		c.status = Status::Finished;
		w.emit(EventType::Finished, i, -1, 0.0f, c.place);
	}
	declareWinnerIfPlaced(w);
	enterPhase(w, Phase::Celebration, secondsToTicks(w.cfg.mode.celebrationSeconds));
}

int nearestActive(const World& w, int i, float maxDist) {
	int best = -1;
	float bestD = maxDist;
	const Body& me = w.body(i);
	for (int j = 0; j < w.count(); ++j) {
		if (j == i || !w.active(j) || w.team(j) == w.team(i)) continue;
		const Body& o = w.body(j);
		float d = vlen({o.x - me.x, o.y - me.y});
		if (d < bestD) {
			bestD = d;
			best = j;
		}
	}
	return best;
}

void updateWander(Brain& a) {
	a.wander = clampf(a.wander + a.rng.signedUnit() * 0.12f * (0.3f + a.personality.chaos), -1.0f, 1.0f);
}

// ================================================================== systems
void phaseSystem(World& w) {
	if (w.phase == Phase::Celebration || w.phase == Phase::Done) {
		if (--w.phaseTicksLeft <= 0) {
			w.phase = Phase::Done;
			w.finished = true;
			w.emit(EventType::PhaseChange, -1, -1, 0.0f, static_cast<int>(Phase::Done));
			w.emit(EventType::MatchEnd, w.winnerIdx);
		}
		return;
	}
	if (--w.phaseTicksLeft > 0) return;
	if (w.phase == Phase::Countdown) {
		w.runStartTick = w.tick;
		w.rules->startRunning(w);
	} else {
		w.rules->phaseExpired(w);
	}
}

void brainSystem(World& w) {
	if (!w.cfg.mode.aiEnabled || !w.playing()) return;
	if (!w.friendsPicked) {
		w.friendsPicked = true;
		pickFriends(w);
	}
	for (int i = 0; i < w.count(); ++i)
		if (w.active(i)) {
			socialTick(w, i);
			w.rules->think(w, i);
		}
}

// Competitors hold still during the countdown and the celebration.
void idleBrakeSystem(World& w) {
	if (!w.cfg.mode.aiEnabled || w.cfg.arena.view == ViewKind::Side) return;
	if (w.phase != Phase::Countdown && w.phase != Phase::Celebration) return;
	for (int i = 0; i < w.count(); ++i)
		if (w.active(i)) w.want(i, {0.0f, 0.0f}, 1.0f);
}

// Intent -> force, limited by the competitor's mass and acceleration. Bodies are only ever moved
// by forces, never placed, so every push is physical.
void steeringSystem(World& w) {
	const bool side = w.cfg.arena.view == ViewKind::Side;
	for (int i = 0; i < w.count(); ++i) {
		Intent& in = w.intent(i);
		if (!in.active) continue;
		in.active = false;
		const Body& b = w.body(i);
		const Stats& d = w.stat(i);
		if (in.hasImpulse) {
			in.hasImpulse = false;
			b2Body_ApplyLinearImpulseToCenter(b.id, in.impulse, true);
		}
		if (in.coast) continue;
		b2Vec2 v = b2Body_GetLinearVelocity(b.id);
		b2Vec2 dv = vsub(in.desired, v);
		if (side) dv.y = 0.0f; // can only push sideways when gravity rules
		float k = 6.0f * d.accel * in.strength;
		b2Vec2 force = vclamp(vmul(dv, b.mass * k), b.mass * 14.0f * d.accel * in.strength);
		b2Body_ApplyForceToCenter(b.id, force, true);
	}
}

void physicsSystem(World& w) {
	b2World_Step(w.physics, kDt, kSubSteps);

	auto competitorOf = [&](Entity e) {
		const Contestant* c = w.contestants.find(e);
		return c ? c->index : -1;
	};
	auto obstacleOf = [&](Entity e) {
		if (const Obstacle* o = w.obstacles.find(e)) return o->index;
		return e == w.wallEntity && e != ecs::kNull ? -2 : -1; // -2: arena wall
	};

	b2ContactEvents ev = b2World_GetContactEvents(w.physics);
	for (int k = 0; k < ev.hitCount; ++k) {
		const b2ContactHitEvent& h = ev.hitEvents[k];
		if (!b2Shape_IsValid(h.shapeIdA) || !b2Shape_IsValid(h.shapeIdB)) continue;
		Entity ea = entityFromBody(b2Shape_GetBody(h.shapeIdA));
		Entity eb = entityFromBody(b2Shape_GetBody(h.shapeIdB));
		int ca = competitorOf(ea), cb = competitorOf(eb);
		if (ca >= 0 && cb >= 0) {
			// extra bits: 1 = a was dashing, 2 = b was dashing, 4 = a was shoving, 8 = b was shoving
			int dashes = (w.brain(ca).action == Action::Dash ? 1 : 0) | (w.brain(cb).action == Action::Dash ? 2 : 0) |
			             (lunging(w.brain(ca)) ? 4 : 0) | (lunging(w.brain(cb)) ? 8 : 0);
			if (h.approachSpeed >= 1.2f && w.playing()) {
				onImpact(w, ca, cb, h.normal, h.approachSpeed);
				if (dashes == 0) noteBump(w, ca, cb, h.approachSpeed);
			}
			if (h.approachSpeed >= 1.5f) {
				w.emit(EventType::Collision, ca, cb, h.approachSpeed, dashes);
				w.contestant(ca).lastHitTick = w.tick;
				w.contestant(cb).lastHitTick = w.tick;
			}
			continue;
		}
		int comp = ca >= 0 ? ca : cb;
		int obs = ca >= 0 ? obstacleOf(eb) : obstacleOf(ea);
		if (comp < 0 || obs == -1) continue;
		if (obs >= 0) {
			w.emit(EventType::Bump, comp, obs, h.approachSpeed);
			w.contestant(comp).lastHitTick = w.tick;
			const ObstacleDef& def = w.cfg.arena.obstacles[static_cast<size_t>(obs)];
			if (def.kind == ObstacleKind::Bumper) {
				b2Vec2 n = ca >= 0 ? vmul(h.normal, -1.0f) : h.normal; // away from the bumper
				const Body& b = w.body(comp);
				if (b2Body_IsEnabled(b.id) && b2Body_GetType(b.id) == b2_dynamicBody)
					b2Body_ApplyLinearImpulseToCenter(b.id, vmul(n, b.mass * 2.0f * def.strength), true);
			}
		}
	}
}

void syncSystem(World& w) {
	for (int i = 0; i < w.count(); ++i) {
		Body& b = w.body(i);
		b2Vec2 p = b2Body_GetPosition(b.id);
		b2Vec2 v = b2Body_GetLinearVelocity(b.id);
		b.x = p.x;
		b.y = p.y;
		b.angle = b2Rot_GetAngle(b2Body_GetRotation(b.id));
		b.vx = v.x;
		b.vy = v.y;
	}
	for (Entity e : w.obstacleEntities) {
		Body& b = w.bodies.get(e);
		b2Vec2 p = b2Body_GetPosition(b.id);
		b.x = p.x;
		b.y = p.y;
		b.angle = b2Rot_GetAngle(b2Body_GetRotation(b.id));
	}
}

void rulesSystem(World& w) {
	const float W = w.cfg.arena.width, H = w.cfg.arena.height;
	for (int i = 0; i < w.count(); ++i) {
		if (!w.active(i)) continue;
		const Body& b = w.body(i);
		// escaped the arena: always out
		if (b.x < -1.0f || b.x > W + 1.0f || b.y < -1.0f || b.y > H + 1.0f) {
			eliminate(w, i, false);
			continue;
		}
		if (!w.playing()) continue;
		w.rules->judge(w, i);
	}
}

void leaderSystem(World& w) {
	if (!w.rules->tracksLeader() || !w.playing() || w.tick % 15u != 0u) return;
	int best = -1;
	float bestP = -1e9f;
	for (int i = 0; i < w.count(); ++i) {
		if (w.contestant(i).status == Status::Eliminated) continue;
		float p = w.rules->progress(w, i);
		if (p > bestP + 0.05f) {
			bestP = p;
			best = i;
		}
	}
	if (best != w.leaderIdx) {
		if (w.leaderIdx >= 0 && best >= 0) w.emit(EventType::LeadChange, best, w.leaderIdx);
		w.leaderIdx = best;
	}
}

void endSystem(World& w) {
	if (w.phase == Phase::Countdown || w.phase == Phase::Celebration || w.phase == Phase::Done) return;
	w.rules->checkEnd(w);
	if (w.phase != Phase::Celebration &&
	    w.tick - w.runStartTick >= static_cast<uint32_t>(secondsToTicks(w.cfg.mode.maxSeconds)))
		rankRemainingAndCelebrate(w);
}

} // namespace arena::detail
