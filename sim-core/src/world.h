#pragma once

// Internal to sim-core: the components, the World that owns them and the helpers every system
// shares. Nothing here is part of the public API (see include/arena/simulation.h).

#include "arena/ecs.h"
#include "arena/rng.h"
#include "arena/types.h"

#include <box2d/box2d.h>
#include <box2d/math_functions.h>

#include <cmath>
#include <vector>

// Determinism rules for every file that includes this:
//  - no libm trig (sin/cos/atan2 differ between platforms): use b2ComputeCosSin / b2Atan2
//  - sqrt is fine (IEEE exact)
//  - systems walk entities in ascending order (competitors by index)
//  - randomness only from Pcg32 streams derived from the match seed
//  - built with -ffp-contract=off everywhere (see CMakeLists.txt / SConstruct)

namespace arena::detail {

using ecs::Entity;

// ------------------------------------------------------------------ math helpers
inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline float vlen(b2Vec2 v) { return std::sqrt(v.x * v.x + v.y * v.y); }
inline b2Vec2 vadd(b2Vec2 a, b2Vec2 b) { return {a.x + b.x, a.y + b.y}; }
inline b2Vec2 vsub(b2Vec2 a, b2Vec2 b) { return {a.x - b.x, a.y - b.y}; }
inline b2Vec2 vmul(b2Vec2 a, float s) { return {a.x * s, a.y * s}; }
inline b2Vec2 vnorm(b2Vec2 v) {
	float l = vlen(v);
	return l > 1e-6f ? vmul(v, 1.0f / l) : b2Vec2{0.0f, 0.0f};
}
inline b2Vec2 vclamp(b2Vec2 v, float maxLen) {
	float l = vlen(v);
	return l > maxLen && l > 1e-6f ? vmul(v, maxLen / l) : v;
}
inline int secondsToTicks(float s) { return static_cast<int>(s * static_cast<float>(kTicksPerSecond) + 0.5f); }

// ------------------------------------------------------------------ components
enum Tag : uint32_t {
	kTagCompetitor = 1u << 0,
	kTagObstacle = 1u << 1,
	kTagWall = 1u << 2,
	kTagBumper = 1u << 3,
	kTagSpinner = 1u << 4,
	kTagFinishLine = 1u << 5,
	kTagSpawnLine = 1u << 6,
	kTagPlatform = 1u << 7,
};

struct Tags {
	uint32_t bits = 0;
	bool has(uint32_t t) const { return (bits & t) != 0u; }
};

// A physics body and its pose, cached after every physics step (the systems read the cache,
// never Box2D directly, so they all see the same state within a tick).
struct Body {
	b2BodyId id = b2_nullBodyId;
	float mass = 1.0f;
	float x = 0.0f, y = 0.0f, angle = 0.0f;
	float vx = 0.0f, vy = 0.0f;
};

struct Shape {
	enum class Geometry : uint8_t { Circle, RoundedBox, Triangle, Box };
	Geometry geometry = Geometry::Circle;
	float radius = 0.45f;               // circle, triangle, rounded box half-extent
	float halfW = 0.5f, halfH = 0.1f;   // box
	float density = 1.0f;
	float friction = 0.4f;
	float restitution = 0.3f;
};

struct Stats {
	float speed = 3.0f; // max self-propelled speed, m/s
	float accel = 1.0f; // multiplier on steering strength
};

// Decision state of an AI-controlled competitor. Its random stream is its own, so changing how
// one competitor thinks never changes another's choices.
// What a competitor is busy with. Cruise is the mode's normal behaviour; the others are short
// manoeuvres shared by every mode (see brain.cpp).
enum class Action : uint8_t {
	Cruise = 0,
	Windup = 1,  // backs off a little, eyes on the target
	Dash = 2,    // launched at the target, coasting on momentum
	Recover = 3, // after a dash or a hit: regains control
	Dodge = 4,   // sidesteps an incoming dash or breaks a shoving match
	Shove = 5,   // short shoulder check from close range: leans back, then lunges
	Brace = 6,   // plants its feet against an incoming dash; the dasher bounces off
};

struct Brain {
	Personality personality;
	Pcg32 rng;
	float wander = 0.0f;
	int target = -1; // competitor index
	int decideIn = 0;
	int reactIn = 0;
	bool braking = false;

	Action action = Action::Cruise;
	int actionTicks = 0;
	int cooldown = 0;            // ticks until it may dash again
	int stun = 0;                // ticks without control after being hit
	int dashTarget = -1;
	b2Vec2 dashDir = {0.0f, 0.0f};
	b2Vec2 dodgeDir = {0.0f, 0.0f};
	float side = 1.0f;           // preferred side to pass obstacles on (+1 / -1)
	int pushWith = -1;           // rival it is leaning on
	int pushTicks = 0;
	int threat = -1;             // rival dashing at it
	int dodgeIn = -1;            // reaction delay before dodging, -1 = not reacting
	int shoveCooldown = 0;       // ticks until it may shove again
	int shoveTarget = -1;
	bool feint = false;          // this windup is a bluff: it breaks off halfway
	float laneX = -1.0f;         // race: the lane it is heading for (-1 = none yet)
	int laneIn = 0;              // ticks until it looks for a better lane
};

// What the brain wants this tick; the steering system turns it into a force (and an optional
// one-off impulse for a dash). coast = no force at all: the body flies on its momentum.
struct Intent {
	b2Vec2 desired = {0.0f, 0.0f};
	float strength = 0.0f;
	bool active = false;
	bool coast = false;
	bool hasImpulse = false;
	b2Vec2 impulse = {0.0f, 0.0f};
};

struct Team {
	int id = 0;
};

// Hooks for seasons. Mood will change during a match and Relations come from the season's memory
// (opinion of each rival, A->B), both as inputs to the brain's utility scores. They are created
// for every competitor but nothing reads them yet, so they cannot change a match.
struct Mood {
	float valence = 0.0f; // -1 upset .. 1 happy
	float energy = 0.0f;  // -1 tired .. 1 fired up
};

struct Relation {
	int other = -1;        // competitor index
	float affinity = 0.0f; // -1..1
	float respect = 0.0f;  // -1..1
};

struct Relations {
	std::vector<Relation> towards; // sorted by `other`
};

// Standing of a competitor in the match.
struct Contestant {
	int index = 0; // position in MatchConfig::competitors, used by events and the API
	Status status = Status::Active;
	bool frozen = false;
	int place = 0;
	uint32_t lastHitTick = 0;
	uint32_t finishTick = 0;
};

struct Obstacle {
	int index = 0; // position in ArenaDef::obstacles
	ObstacleKind kind = ObstacleKind::Wall;
};

// Arena pieces without a body (finish line, spawn line, platform).
struct Marker {
	float x = 0.0f, y = 0.0f;
	float radius = 0.0f;
	float margin = 0.0f;
};

class ModeRules;

// ------------------------------------------------------------------ world
struct World {
	MatchConfig cfg;
	b2WorldId physics = b2_nullWorldId;
	const ModeRules* rules = nullptr;

	// entities
	Entity nextEntity = 0;
	ecs::Pool<Tags> tags;
	ecs::Pool<Body> bodies;
	ecs::Pool<Shape> shapes;
	ecs::Pool<Stats> stats;
	ecs::Pool<Brain> brains;
	ecs::Pool<Intent> intents;
	ecs::Pool<Team> teams;
	ecs::Pool<Mood> moods;
	ecs::Pool<Relations> relations;
	ecs::Pool<Contestant> contestants;
	ecs::Pool<Obstacle> obstacles;
	ecs::Pool<Marker> markers;

	std::vector<Entity> competitorEntities; // by competitor index
	std::vector<Entity> obstacleEntities;   // by obstacle index
	Entity wallEntity = ecs::kNull;
	Entity finishLine = ecs::kNull;
	Entity spawnLine = ecs::kNull;
	Entity platform = ecs::kNull;

	// match state
	std::vector<Event> events;
	Pcg32 modeRng;
	uint32_t tick = 0;
	Phase phase = Phase::Countdown;
	int phaseTicksLeft = 0;
	uint32_t phaseStartTick = 0;
	uint32_t runStartTick = 0;
	int nextTopPlace = 1;
	int nextBottomPlace = 0;
	int winnerIdx = -1;
	uint32_t winnerTick = 0;
	int leaderIdx = -1;
	bool finished = false;
	float finishDir = -1.0f; // -1: finish line is above the spawn line

	Entity create(uint32_t tagBits) {
		Entity e = nextEntity++;
		tags.add(e, Tags{tagBits});
		return e;
	}

	int count() const { return static_cast<int>(competitorEntities.size()); }
	Entity competitor(int i) const { return competitorEntities[static_cast<size_t>(i)]; }
	Body& body(int i) { return bodies.get(competitor(i)); }
	const Body& body(int i) const { return bodies.get(competitor(i)); }
	Contestant& contestant(int i) { return contestants.get(competitor(i)); }
	const Contestant& contestant(int i) const { return contestants.get(competitor(i)); }
	Brain& brain(int i) { return brains.get(competitor(i)); }
	Intent& intent(int i) { return intents.get(competitor(i)); }
	const Stats& stat(int i) const { return stats.get(competitor(i)); }
	int team(int i) const { return teams.get(competitor(i)).id; }
	bool active(int i) const { return contestant(i).status == Status::Active; }

	b2Vec2 platformCenter() const {
		const Marker& m = markers.get(platform);
		return {m.x, m.y};
	}
	float spawnY() const { return markers.get(spawnLine).y; }
	float finishY() const { return markers.get(finishLine).y; }

	bool playing() const { return phase == Phase::Running || phase == Phase::Green || phase == Phase::Red; }

	void emit(EventType type, int a = -1, int b = -1, float value = 0.0f, int extra = 0) {
		Event e;
		e.tick = tick;
		e.type = type;
		e.a = a;
		e.b = b;
		e.value = value;
		e.extra = extra;
		events.push_back(e);
	}

	void want(int i, b2Vec2 desired, float strength) {
		Intent& in = intent(i);
		in.desired = desired;
		in.strength = strength;
		in.active = true;
		in.coast = false;
	}

	void coast(int i) {
		Intent& in = intent(i);
		in.active = true;
		in.coast = true;
	}

	float sizeOf(int i) const { return shapes.get(competitor(i)).radius; }

	int activeCount() const {
		int n = 0;
		for (int i = 0; i < count(); ++i) n += active(i) ? 1 : 0;
		return n;
	}
};

// ------------------------------------------------------------------ shared match actions
void enterPhase(World& w, Phase p, int ticks);
void declareWinnerIfPlaced(World& w);
void finishCompetitor(World& w, int i);
void eliminate(World& w, int i, bool frozen);
void rankRemainingAndCelebrate(World& w);
int nearestActive(const World& w, int i, float maxDist);
void updateWander(Brain& b);

// ------------------------------------------------------------------ setup and systems
void buildWorld(World& w);

void phaseSystem(World& w);
void brainSystem(World& w);
void idleBrakeSystem(World& w);
void steeringSystem(World& w);
void physicsSystem(World& w);
void syncSystem(World& w);
void rulesSystem(World& w);
void leaderSystem(World& w);
void endSystem(World& w);

} // namespace arena::detail
