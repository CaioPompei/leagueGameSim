#pragma once

// JSON Schema validator for content files. It implements the subset of draft 2020-12 that the
// schemas in sim-core/schemas use, and refuses to load a schema with any other keyword, so a
// keyword is never silently ignored.
//
// Supported: $id $schema $defs $comment title description default examples $ref (local
// "#/..." and "<other>.schema.json#/..."), type, enum, const, required, properties,
// additionalProperties, propertyNames, minProperties, maxProperties, items, minItems, maxItems,
// uniqueItems, minimum, maximum, exclusiveMinimum, exclusiveMaximum, multipleOf, minLength,
// maxLength, pattern, allOf, anyOf, oneOf, not, if/then/else.

#include "arena/json.h"

#include <map>
#include <memory>
#include <string>
#include <vector>

namespace arena::schema {

class Registry {
public:
	Registry();
	~Registry();
	Registry(const Registry&) = delete;
	Registry& operator=(const Registry&) = delete;

	// Registers a schema under `id` (normally its file name, e.g. "arena.schema.json").
	bool add(const std::string& id, const std::string& text, std::string* error = nullptr);
	bool has(const std::string& id) const { return schemas_.count(id) != 0; }
	const json::Value* get(const std::string& id) const;

	// Every violation as "<json pointer>: <message>" ("/pieces/2/radius: must be >= 0.05").
	// Empty when the document is valid.
	std::vector<std::string> validate(const std::string& id, const json::Value& doc) const;

private:
	struct Cache;
	std::map<std::string, json::Value> schemas_;
	std::unique_ptr<Cache> cache_;

	void check(const json::Value& schema, const std::string& base, const json::Value& v, const std::string& path,
	           std::vector<std::string>& errors, int depth) const;
	const json::Value* resolve(const std::string& base, const std::string& ref, std::string& newBase) const;
};

} // namespace arena::schema
