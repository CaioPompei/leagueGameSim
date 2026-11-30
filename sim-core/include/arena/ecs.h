#pragma once

// Minimal Entity Component System for the simulation.
//
// Determinism comes first: an entity is a dense integer handed out in creation order, every pool
// keeps its components sorted by entity, and every iteration walks them in ascending entity
// order. There is no hashing, no pointer ordering and no type erasure, so the same build always
// visits the same components in the same order on every platform.

#include <cstddef>
#include <cstdint>
#include <limits>
#include <vector>

namespace arena::ecs {

using Entity = uint32_t;
constexpr Entity kNull = std::numeric_limits<Entity>::max();

// Sparse set: O(1) lookup by entity, dense storage sorted by entity for iteration.
template <typename T> class Pool {
public:
	T& add(Entity e, T value = T{}) {
		if (e >= sparse_.size()) sparse_.resize(static_cast<size_t>(e) + 1, 0u);
		if (sparse_[e] != 0u) return dense_[sparse_[e] - 1u] = value;
		// Entities are normally created in increasing order, so this is an append. Insertion in the
		// middle keeps the dense arrays sorted anyway.
		size_t pos = entities_.size();
		while (pos > 0 && entities_[pos - 1] > e) --pos;
		entities_.insert(entities_.begin() + static_cast<std::ptrdiff_t>(pos), e);
		dense_.insert(dense_.begin() + static_cast<std::ptrdiff_t>(pos), value);
		for (size_t i = pos; i < entities_.size(); ++i) sparse_[entities_[i]] = static_cast<uint32_t>(i + 1);
		return dense_[pos];
	}

	void remove(Entity e) {
		if (!has(e)) return;
		size_t pos = sparse_[e] - 1u;
		entities_.erase(entities_.begin() + static_cast<std::ptrdiff_t>(pos));
		dense_.erase(dense_.begin() + static_cast<std::ptrdiff_t>(pos));
		sparse_[e] = 0u;
		for (size_t i = pos; i < entities_.size(); ++i) sparse_[entities_[i]] = static_cast<uint32_t>(i + 1);
	}

	bool has(Entity e) const { return e < sparse_.size() && sparse_[e] != 0u; }
	T* find(Entity e) { return has(e) ? &dense_[sparse_[e] - 1u] : nullptr; }
	const T* find(Entity e) const { return has(e) ? &dense_[sparse_[e] - 1u] : nullptr; }
	T& get(Entity e) { return dense_[sparse_[e] - 1u]; }
	const T& get(Entity e) const { return dense_[sparse_[e] - 1u]; }

	size_t size() const { return dense_.size(); }
	Entity entity(size_t i) const { return entities_[i]; }
	T& at(size_t i) { return dense_[i]; }
	const T& at(size_t i) const { return dense_[i]; }

	// fn(Entity, T&) in ascending entity order.
	template <typename Fn> void each(Fn&& fn) {
		for (size_t i = 0; i < dense_.size(); ++i) fn(entities_[i], dense_[i]);
	}
	template <typename Fn> void each(Fn&& fn) const {
		for (size_t i = 0; i < dense_.size(); ++i) fn(entities_[i], dense_[i]);
	}

private:
	std::vector<uint32_t> sparse_; // entity -> dense index + 1 (0 = absent)
	std::vector<Entity> entities_;
	std::vector<T> dense_;
};

} // namespace arena::ecs
