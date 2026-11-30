#pragma once

#include <cstdint>

namespace arena {

// PCG32 (O'Neill). Integer-only state transitions, so the sequence is identical on every
// platform. Floats are built from the top 24 bits, which converts exactly.
class Pcg32 {
public:
	Pcg32() = default;
	Pcg32(uint64_t seed, uint64_t stream) {
		state_ = 0u;
		inc_ = (stream << 1u) | 1u;
		next();
		state_ += seed;
		next();
	}

	uint32_t next() {
		uint64_t old = state_;
		state_ = old * 6364136223846793005ULL + inc_;
		uint32_t xorshifted = static_cast<uint32_t>(((old >> 18u) ^ old) >> 27u);
		uint32_t rot = static_cast<uint32_t>(old >> 59u);
		return (xorshifted >> rot) | (xorshifted << ((32u - rot) & 31u));
	}

	// [0, 1)
	float unit() { return static_cast<float>(next() >> 8) * (1.0f / 16777216.0f); }
	// [-1, 1)
	float signedUnit() { return unit() * 2.0f - 1.0f; }
	float range(float lo, float hi) { return lo + (hi - lo) * unit(); }
	int rangeInt(int lo, int hiInclusive) {
		uint32_t span = static_cast<uint32_t>(hiInclusive - lo + 1);
		return lo + static_cast<int>(next() % span);
	}

private:
	uint64_t state_ = 0x853c49e6748fea9bULL;
	uint64_t inc_ = 0xda3e39cb94b95bdbULL;
};

} // namespace arena
