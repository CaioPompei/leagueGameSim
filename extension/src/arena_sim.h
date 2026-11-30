#pragma once

#include "arena/simulation.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

#include <memory>

namespace godot {

// GDScript-facing wrapper around arena::Simulation. The config is a Dictionary with the same
// shape as the app's JSON content (see app/scripts/content.gd).
class ArenaSim : public RefCounted {
	GDCLASS(ArenaSim, RefCounted)

public:
	static constexpr int kCompetitorStride = 8; // x, y, angle, vx, vy, status, frozen, place
	static constexpr int kObstacleStride = 3;   // x, y, angle

	bool setup(const Dictionary& config);
	void step(int ticks);
	bool is_ready() const;
	bool is_done() const;
	int get_tick() const;
	int get_phase() const;
	double get_phase_seconds_left() const;
	double get_platform_radius() const;
	PackedFloat32Array get_competitor_states() const;
	PackedFloat32Array get_obstacle_states() const;
	int get_event_count() const;
	Array get_events_since(int cursor) const;
	int get_winner() const;
	int get_leader() const;
	PackedInt32Array get_ranking() const;
	String get_state_hash() const;
	double get_excitement() const;
	Array rank_seeds(const Dictionary& config, int64_t first_seed, int count) const;
	int get_engine_version() const;

protected:
	static void _bind_methods();

private:
	std::unique_ptr<arena::Simulation> sim_;
};

} // namespace godot
