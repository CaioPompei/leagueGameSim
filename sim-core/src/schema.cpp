#include "arena/schema.h"

#include "pattern.h"

#include <cmath>
#include <set>

namespace arena::schema {

struct Registry::Cache {
	std::map<std::string, Pattern> patterns;
};

namespace {

const std::set<std::string> kKeywords = {
	"$id", "$schema", "$defs", "$comment", "title", "description", "default", "examples", "$ref",
	"type", "enum", "const", "required", "properties", "additionalProperties", "propertyNames",
	"minProperties", "maxProperties", "items", "minItems", "maxItems", "uniqueItems", "minimum",
	"maximum", "exclusiveMinimum", "exclusiveMaximum", "multipleOf", "minLength", "maxLength",
	"pattern", "allOf", "anyOf", "oneOf", "not", "if", "then", "else",
};

constexpr int kMaxDepth = 64;

std::string typeName(const json::Value& v) {
	switch (v.type()) {
	case json::Value::Type::Null: return "null";
	case json::Value::Type::Bool: return "boolean";
	case json::Value::Type::Number: return v.isInteger() ? "integer" : "number";
	case json::Value::Type::String: return "string";
	case json::Value::Type::Array: return "array";
	case json::Value::Type::Object: return "object";
	}
	return "?";
}

bool isType(const json::Value& v, const std::string& t) {
	if (t == "null") return v.isNull();
	if (t == "boolean") return v.isBool();
	if (t == "number") return v.isNumber();
	if (t == "integer") return v.isInteger();
	if (t == "string") return v.isString();
	if (t == "array") return v.isArray();
	if (t == "object") return v.isObject();
	return false;
}

size_t utf8Length(const std::string& s) {
	size_t n = 0;
	for (unsigned char c : s) n += (c & 0xC0) != 0x80 ? 1 : 0;
	return n;
}

std::string num(double d) { return json::formatNumber(d); }

std::string pointerEscape(const std::string& key) {
	std::string out;
	for (char c : key) {
		if (c == '~') out += "~0";
		else if (c == '/') out += "~1";
		else out += c;
	}
	return out;
}

// Checks a schema's keywords recursively, so typos in schemas fail at load time.
bool lint(const json::Value& s, const std::string& path, std::string& error) {
	if (s.isBool()) return true;
	if (!s.isObject()) {
		error = path + ": a schema must be an object or a boolean";
		return false;
	}
	for (const auto& m : s.members()) {
		if (!kKeywords.count(m.first)) {
			error = path + ": unsupported keyword \"" + m.first + "\"";
			return false;
		}
	}
	if (const json::Value* p = s.find("pattern")) {
		Pattern compiled;
		std::string why;
		if (!p->isString() || !compiled.compile(p->asString(), &why)) {
			error = path + "/pattern: " + (why.empty() ? "must be a string" : why);
			return false;
		}
	}
	for (const char* key : {"properties", "$defs"}) {
		if (const json::Value* map = s.find(key)) {
			for (const auto& m : map->members())
				if (!lint(m.second, path + "/" + key + "/" + m.first, error)) return false;
		}
	}
	for (const char* key : {"additionalProperties", "items", "not", "if", "then", "else", "propertyNames"}) {
		if (const json::Value* sub = s.find(key))
			if (!lint(*sub, path + "/" + key, error)) return false;
	}
	for (const char* key : {"allOf", "anyOf", "oneOf"}) {
		if (const json::Value* list = s.find(key)) {
			for (size_t i = 0; i < list->size(); ++i)
				if (!lint((*list)[i], path + "/" + key + "/" + std::to_string(i), error)) return false;
		}
	}
	return true;
}

} // namespace

Registry::Registry() : cache_(std::make_unique<Cache>()) {}
Registry::~Registry() = default;

bool Registry::add(const std::string& id, const std::string& text, std::string* error) {
	json::Value v;
	json::ParseError pe;
	if (!json::parse(text, v, &pe)) {
		if (error) *error = id + ": " + pe.str();
		return false;
	}
	std::string lintError;
	if (!lint(v, id + "#", lintError)) {
		if (error) *error = lintError;
		return false;
	}
	schemas_[id] = std::move(v);
	return true;
}

const json::Value* Registry::get(const std::string& id) const {
	auto it = schemas_.find(id);
	return it == schemas_.end() ? nullptr : &it->second;
}

std::vector<std::string> Registry::validate(const std::string& id, const json::Value& doc) const {
	std::vector<std::string> errors;
	const json::Value* s = get(id);
	if (!s) {
		errors.push_back("unknown schema " + id);
		return errors;
	}
	check(*s, id, doc, "", errors, 0);
	return errors;
}

const json::Value* Registry::resolve(const std::string& base, const std::string& ref, std::string& newBase) const {
	size_t hash = ref.find('#');
	std::string file = hash == std::string::npos ? ref : ref.substr(0, hash);
	std::string pointer = hash == std::string::npos ? "" : ref.substr(hash + 1);
	newBase = file.empty() ? base : file;
	const json::Value* node = get(newBase);
	if (!node) return nullptr;
	size_t pos = 0;
	while (node && pos < pointer.size()) {
		if (pointer[pos] != '/') return nullptr;
		size_t next = pointer.find('/', pos + 1);
		std::string token = pointer.substr(pos + 1, next == std::string::npos ? std::string::npos : next - pos - 1);
		std::string key;
		for (size_t i = 0; i < token.size(); ++i) {
			if (token[i] == '~' && i + 1 < token.size()) {
				key += token[i + 1] == '1' ? '/' : '~';
				++i;
			} else {
				key += token[i];
			}
		}
		node = node->find(key);
		pos = next == std::string::npos ? pointer.size() : next;
	}
	return node;
}

void Registry::check(const json::Value& s, const std::string& base, const json::Value& v, const std::string& path,
                     std::vector<std::string>& errors, int depth) const {
	const std::string where = path.empty() ? "/" : path;
	auto fail = [&](const std::string& msg) { errors.push_back(where + ": " + msg); };
	if (depth > kMaxDepth) {
		fail("schema nested too deeply");
		return;
	}
	if (s.isBool()) {
		if (!s.asBool()) fail("is not allowed");
		return;
	}

	if (const json::Value* ref = s.find("$ref")) {
		std::string newBase;
		const json::Value* target = resolve(base, ref->asString(), newBase);
		if (!target) fail("schema reference not found: " + ref->asString());
		else check(*target, newBase, v, path, errors, depth + 1);
	}

	if (const json::Value* t = s.find("type")) {
		bool ok = false;
		std::string expected;
		if (t->isString()) {
			ok = isType(v, t->asString());
			expected = t->asString();
		} else {
			for (const auto& option : t->items()) {
				ok = ok || isType(v, option.asString());
				expected += (expected.empty() ? "" : " or ") + option.asString();
			}
		}
		if (!ok) {
			fail("must be " + expected + ", got " + typeName(v));
			return; // the remaining keywords would only repeat the same problem
		}
	}

	if (const json::Value* e = s.find("enum")) {
		bool ok = false;
		std::string options;
		for (const auto& option : e->items()) {
			ok = ok || option == v;
			options += (options.empty() ? "" : ", ") + json::dump(option);
		}
		if (!ok) fail("must be one of " + options);
	}
	if (const json::Value* c = s.find("const")) {
		if (!(*c == v)) fail("must be " + json::dump(*c));
	}

	if (v.isNumber()) {
		const double d = v.asNumber();
		if (const json::Value* k = s.find("minimum"); k && d < k->asNumber()) fail("must be >= " + num(k->asNumber()));
		if (const json::Value* k = s.find("maximum"); k && d > k->asNumber()) fail("must be <= " + num(k->asNumber()));
		if (const json::Value* k = s.find("exclusiveMinimum"); k && d <= k->asNumber())
			fail("must be > " + num(k->asNumber()));
		if (const json::Value* k = s.find("exclusiveMaximum"); k && d >= k->asNumber())
			fail("must be < " + num(k->asNumber()));
		if (const json::Value* k = s.find("multipleOf"); k && k->asNumber() > 0.0) {
			double q = d / k->asNumber();
			if (std::fabs(q - std::round(q)) > 1e-9) fail("must be a multiple of " + num(k->asNumber()));
		}
	}

	if (v.isString()) {
		const size_t len = utf8Length(v.asString());
		if (const json::Value* k = s.find("minLength"); k && len < static_cast<size_t>(k->asInt()))
			fail("must have at least " + std::to_string(k->asInt()) + " characters");
		if (const json::Value* k = s.find("maxLength"); k && len > static_cast<size_t>(k->asInt()))
			fail("must have at most " + std::to_string(k->asInt()) + " characters");
		if (const json::Value* k = s.find("pattern")) {
			auto it = cache_->patterns.find(k->asString());
			if (it == cache_->patterns.end()) {
				Pattern compiled;
				compiled.compile(k->asString()); // checked when the schema was added
				it = cache_->patterns.emplace(k->asString(), std::move(compiled)).first;
			}
			if (!it->second.search(v.asString())) fail("must match " + k->asString());
		}
	}

	if (v.isArray()) {
		const auto& items = v.items();
		if (const json::Value* k = s.find("minItems"); k && items.size() < static_cast<size_t>(k->asInt()))
			fail("must have at least " + std::to_string(k->asInt()) + " items");
		if (const json::Value* k = s.find("maxItems"); k && items.size() > static_cast<size_t>(k->asInt()))
			fail("must have at most " + std::to_string(k->asInt()) + " items");
		if (const json::Value* k = s.find("uniqueItems"); k && k->asBool()) {
			for (size_t i = 0; i < items.size(); ++i)
				for (size_t j = i + 1; j < items.size(); ++j)
					if (items[i] == items[j]) {
						fail("items " + std::to_string(i) + " and " + std::to_string(j) + " are repeated");
						i = items.size();
						break;
					}
		}
		if (const json::Value* k = s.find("items"))
			for (size_t i = 0; i < items.size(); ++i)
				check(*k, base, items[i], path + "/" + std::to_string(i), errors, depth + 1);
	}

	if (v.isObject()) {
		const json::Value* props = s.find("properties");
		if (const json::Value* req = s.find("required"))
			for (const auto& key : req->items())
				if (!v.has(key.asString())) fail("missing required property \"" + key.asString() + "\"");
		if (const json::Value* k = s.find("minProperties"); k && v.size() < static_cast<size_t>(k->asInt()))
			fail("must have at least " + std::to_string(k->asInt()) + " properties");
		if (const json::Value* k = s.find("maxProperties"); k && v.size() > static_cast<size_t>(k->asInt()))
			fail("must have at most " + std::to_string(k->asInt()) + " properties");
		const json::Value* additional = s.find("additionalProperties");
		const json::Value* names = s.find("propertyNames");
		for (const auto& m : v.members()) {
			const std::string sub = path + "/" + pointerEscape(m.first);
			if (names) check(*names, base, json::Value(m.first), sub, errors, depth + 1);
			const json::Value* ps = props ? props->find(m.first) : nullptr;
			if (ps) check(*ps, base, m.second, sub, errors, depth + 1);
			else if (additional && additional->isBool() && !additional->asBool())
				errors.push_back(sub + ": unknown property");
			else if (additional && additional->isObject())
				check(*additional, base, m.second, sub, errors, depth + 1);
		}
	}

	if (const json::Value* all = s.find("allOf"))
		for (const auto& sub : all->items()) check(sub, base, v, path, errors, depth + 1);

	auto branchErrors = [&](const json::Value& sub) {
		std::vector<std::string> e;
		check(sub, base, v, path, e, depth + 1);
		return e;
	};
	if (const json::Value* any = s.find("anyOf")) {
		std::vector<std::string> best;
		bool ok = false;
		for (const auto& sub : any->items()) {
			auto e = branchErrors(sub);
			if (e.empty()) {
				ok = true;
				break;
			}
			if (best.empty() || e.size() < best.size()) best = e;
		}
		if (!ok) errors.insert(errors.end(), best.begin(), best.end());
	}
	if (const json::Value* one = s.find("oneOf")) {
		int matches = 0;
		std::vector<std::string> best;
		for (const auto& sub : one->items()) {
			auto e = branchErrors(sub);
			if (e.empty()) ++matches;
			else if (best.empty() || e.size() < best.size()) best = e;
		}
		if (matches == 0) errors.insert(errors.end(), best.begin(), best.end());
		else if (matches > 1) fail("matches more than one allowed shape");
	}
	if (const json::Value* n = s.find("not")) {
		if (branchErrors(*n).empty()) fail("matches a shape that is not allowed");
	}
	if (const json::Value* cond = s.find("if")) {
		if (branchErrors(*cond).empty()) {
			if (const json::Value* t = s.find("then")) check(*t, base, v, path, errors, depth + 1);
		} else if (const json::Value* e = s.find("else")) {
			check(*e, base, v, path, errors, depth + 1);
		}
	}
}

} // namespace arena::schema
