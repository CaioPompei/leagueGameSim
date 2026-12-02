#pragma once

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace arena {

// Bump whenever simulation behaviour changes. Stored in every match so old replays can be
// reproduced by the matching engine build.
constexpr uint32_t kEngineVersion = 4;

constexpr int kTicksPerSecond = 60;
constexpr float kDt = 1.0f / static_cast<float>(kTicksPerSecond);
constexpr int kSubSteps = 4;

// Coordinates: metres, origin at the arena's top-left corner, x to the right, y down
// (same convention as Godot's 2D space).

enum class ShapeKind : uint8_t { Circle = 0, Box = 1, Triangle = 2 };
enum class ViewKind : uint8_t { TopDown = 0, Side = 1 };
enum class ModeKind : uint8_t { Race = 0, LastStanding = 1, RedLightGreenLight = 2 };
enum class ObstacleKind : uint8_t { Wall = 0, Bumper = 1, Spinner = 2 };

struct Personality {
	float aggression = 0.5f; // 0..1: how much it goes after rivals
	float caution = 0.5f;    // 0..1: how much it avoids danger (edges, red light)
	float reaction = 0.5f;   // 0 = instant, 1 = slow
	float chaos = 0.3f;      // 0..1: randomness in its movement
	float greed = 0.5f;      // 0..1: appetite for items and points (collect modes, V2)
};

// Hook for seasons (memory, opinions, mood). Carried with the competitor but not read by the MVP
// simulation, so it never changes a match yet. Open-ended traits live in `traits`, sorted by name.
struct Character {
	std::string archetype;
	std::vector<std::pair<std::string, float>> traits; // ego, grudge, loyalty, expressiveness...
};

struct CompetitorDef {
	std::string id;
	std::string name;
	ShapeKind shape = ShapeKind::Circle;
	uint32_t color = 0xff5555ffu; // RGBA, render only
	float size = 0.45f;           // radius (circle/triangle) or half-extent (box), metres
	float density = 1.0f;
	float bounce = 0.3f;
	float friction = 0.4f;
	float speed = 3.0f; // max self-propelled speed, m/s
	float accel = 1.0f; // multiplier on steering strength
	int team = -1;      // competitors on the same team never target each other; -1 = own team
	Personality personality;
	Character character;
};

struct ObstacleDef {
	ObstacleKind kind = ObstacleKind::Wall;
	float x = 0.0f, y = 0.0f; // centre
	float w = 1.0f, h = 0.2f; // full size for walls / spinners
	float radius = 0.4f;      // bumpers
	float angle = 0.0f;       // radians
	float spin = 0.0f;        // spinners, rad/s
	float bounce = 0.2f;
	float strength = 1.0f;    // bumpers: multiplier on the kick
};

// Arena pieces that game modes depend on. A mode lists the pieces it needs (a race needs a finish
// line and a spawn line); content validation checks them before a match is ever built.
struct FinishLineDef {
	bool present = false;
	float y = 1.5f; // crossing this line finishes (direction inferred from the spawn line)
};

struct SpawnLineDef {
	bool present = false;
	float y = 14.5f;
	float margin = 0.9f; // distance from the side walls to the outer lanes
};

struct PlatformDef {
	bool present = false;
	float x = 4.5f, y = 8.0f; // centre
	float radius = 4.0f;      // starting radius; falling off the edge eliminates
};

struct ArenaDef {
	float width = 9.0f;
	float height = 16.0f;
	ViewKind view = ViewKind::TopDown;
	float gravity = 0.0f; // m/s^2 along +y (only meaningful for side view)
	bool walls = true;
	std::vector<ObstacleDef> obstacles;
	FinishLineDef finish;
	SpawnLineDef spawn;
	PlatformDef platform;
};

struct ModeParams {
	ModeKind kind = ModeKind::Race;
	bool aiEnabled = true;       // false = pure physics (marble race style)
	float countdownSeconds = 2.0f;
	float maxSeconds = 90.0f;
	float celebrationSeconds = 2.5f;
	float settleSeconds = 4.0f;  // Race/RLGL: time allowed after the winner before ranking the rest

	// Red Light Green Light
	float greenMin = 1.5f, greenMax = 4.0f;
	float redMin = 1.5f, redMax = 3.0f;
	float moveTolerance = 0.35f; // m/s allowed during red
	float redGrace = 0.45f;      // seconds after red before checks start

	// Last Standing (the platform itself is an arena piece)
	float minPlatformRadius = 1.3f;
	float shrinkStartSeconds = 12.0f;
};

struct MatchConfig {
	uint64_t seed = 1;
	ArenaDef arena;
	ModeParams mode;
	std::vector<CompetitorDef> competitors;
};

enum class Phase : uint8_t { Countdown = 0, Running = 1, Green = 2, Red = 3, Celebration = 4, Done = 5 };

enum class Status : uint8_t { Active = 0, Finished = 1, Eliminated = 2 };

struct CompetitorState {
	float x = 0, y = 0, angle = 0;
	float vx = 0, vy = 0;
	Status status = Status::Active;
	bool frozen = false;
	int place = 0; // 1 = winner, 0 = not decided
	uint32_t lastHitTick = 0;
};

struct ObstacleState {
	float x = 0, y = 0, angle = 0;
};

enum class EventType : uint8_t {
	MatchStart = 0,
	PhaseChange = 1, // extra = new Phase
	Collision = 2,   // a, b competitors; value = approach speed; extra bits: 1 a dashed, 2 b dashed,
	                 // 4 a shoved, 8 b shoved
	Bump = 3,        // a competitor, b obstacle; value = approach speed
	Eliminated = 4,  // a competitor; extra = place
	Frozen = 5,      // a competitor (caught moving on red)
	Finished = 6,    // a competitor; extra = place
	Winner = 7,      // a competitor
	LeadChange = 8,  // a new leader, b old leader
	MatchEnd = 9,
	Dash = 10,       // a launches at b (-1 if none); value = dash speed (m/s)
	Shove = 11,      // a lunges at b from close range; value = lunge speed (m/s)
	Block = 12,      // a braced and b's dash bounced off it; value = impact speed (m/s)
	Feint = 13,      // a broke off a dash wind-up at b on purpose
};

struct Event {
	uint32_t tick = 0;
	EventType type = EventType::MatchStart;
	int32_t a = -1;
	int32_t b = -1;
	float value = 0.0f;
	int32_t extra = 0;
};

} // namespace arena
