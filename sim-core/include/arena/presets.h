#pragma once

// Built-in example configs written in code. The golden hashes in tests/golden_hashes.txt are
// recorded from these, so they must never change. Real content lives in app/content/*.json.

#include "arena/types.h"

namespace arena {

inline CompetitorDef makeCompetitor(int i) {
	static const char* names[] = {"Red", "Blue", "Green", "Pink", "Purple", "Orange", "Yellow", "Cyan"};
	static const uint32_t colors[] = {0xe5484dffu, 0x3e7bfaffu, 0x30a46cffu, 0xf76ab4ffu,
	                                  0x8e4ec6ffu, 0xf76b15ffu, 0xffc53dffu, 0x00a2c7ffu};
	CompetitorDef c;
	const int k = i % 8;
	c.id = "cmp_" + std::to_string(i);
	c.name = names[k];
	c.color = colors[k];
	c.shape = ShapeKind::Circle;
	// small, deterministic variety
	c.personality.aggression = 0.2f + 0.1f * static_cast<float>((i * 3) % 7);
	c.personality.caution = 0.2f + 0.1f * static_cast<float>((i * 5) % 7);
	c.personality.reaction = 0.2f + 0.1f * static_cast<float>((i * 2) % 7);
	c.personality.chaos = 0.2f + 0.1f * static_cast<float>((i * 4) % 6);
	return c;
}

inline MatchConfig makePreset(ModeKind kind, int competitors, uint64_t seed) {
	MatchConfig cfg;
	cfg.seed = seed;
	cfg.mode.kind = kind;
	for (int i = 0; i < competitors; ++i) cfg.competitors.push_back(makeCompetitor(i));

	switch (kind) {
	case ModeKind::Race: {
		cfg.arena.spawn = {true, 14.5f, 0.9f};
		cfg.arena.finish = {true, 1.5f};
		cfg.mode.maxSeconds = 60.0f;
		ObstacleDef bumper;
		bumper.kind = ObstacleKind::Bumper;
		bumper.radius = 0.45f;
		const float bx[] = {2.2f, 6.8f, 4.5f, 1.8f, 7.2f};
		const float by[] = {11.0f, 11.0f, 8.6f, 6.0f, 6.0f};
		for (int k = 0; k < 5; ++k) {
			bumper.x = bx[k];
			bumper.y = by[k];
			cfg.arena.obstacles.push_back(bumper);
		}
		ObstacleDef spinner;
		spinner.kind = ObstacleKind::Spinner;
		spinner.w = 2.6f;
		spinner.h = 0.25f;
		spinner.x = 4.5f;
		spinner.y = 4.0f;
		spinner.spin = 2.2f;
		cfg.arena.obstacles.push_back(spinner);
		break;
	}
	case ModeKind::LastStanding: {
		cfg.arena.walls = false;
		cfg.arena.platform = {true, cfg.arena.width * 0.5f, cfg.arena.height * 0.5f, 4.0f};
		cfg.mode.maxSeconds = 50.0f;
		cfg.mode.shrinkStartSeconds = 6.0f;
		for (auto& c : cfg.competitors) c.bounce = 0.6f;
		ObstacleDef spinner;
		spinner.kind = ObstacleKind::Spinner;
		spinner.w = 3.4f;
		spinner.h = 0.3f;
		spinner.x = cfg.arena.width * 0.5f;
		spinner.y = cfg.arena.height * 0.5f;
		spinner.spin = 1.6f;
		spinner.bounce = 0.6f;
		cfg.arena.obstacles.push_back(spinner);
		break;
	}
	case ModeKind::RedLightGreenLight: {
		cfg.arena.spawn = {true, 14.0f, 0.9f};
		cfg.arena.finish = {true, 3.0f};
		cfg.mode.maxSeconds = 90.0f;
		break;
	}
	}
	return cfg;
}

} // namespace arena
