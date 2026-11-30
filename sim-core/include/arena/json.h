#pragma once

// Small JSON value, parser and writer for content files. No dependencies, no locale: numbers are
// parsed and printed the same way on every platform, objects keep their key order and duplicate
// keys are rejected.

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace arena::json {

class Value {
public:
	enum class Type : uint8_t { Null, Bool, Number, String, Array, Object };
	using Member = std::pair<std::string, Value>;

	Value() = default;
	Value(std::nullptr_t) {}
	Value(bool b) : type_(Type::Bool), bool_(b) {}
	Value(double n) : type_(Type::Number), num_(n) {}
	Value(int n) : type_(Type::Number), num_(n) {}
	Value(int64_t n) : type_(Type::Number), num_(static_cast<double>(n)) {}
	Value(const char* s) : type_(Type::String), str_(s) {}
	Value(std::string s) : type_(Type::String), str_(std::move(s)) {}

	static Value array() {
		Value v;
		v.type_ = Type::Array;
		return v;
	}
	static Value object() {
		Value v;
		v.type_ = Type::Object;
		return v;
	}

	Type type() const { return type_; }
	bool isNull() const { return type_ == Type::Null; }
	bool isBool() const { return type_ == Type::Bool; }
	bool isNumber() const { return type_ == Type::Number; }
	bool isInteger() const;
	bool isString() const { return type_ == Type::String; }
	bool isArray() const { return type_ == Type::Array; }
	bool isObject() const { return type_ == Type::Object; }

	bool asBool(bool def = false) const { return isBool() ? bool_ : def; }
	double asNumber(double def = 0.0) const { return isNumber() ? num_ : def; }
	float asFloat(float def = 0.0f) const { return isNumber() ? static_cast<float>(num_) : def; }
	int64_t asInt(int64_t def = 0) const { return isNumber() ? static_cast<int64_t>(num_) : def; }
	const std::string& asString() const { return str_; }
	std::string asString(const std::string& def) const { return isString() ? str_ : def; }

	// Arrays
	const std::vector<Value>& items() const { return arr_; }
	size_t size() const { return isArray() ? arr_.size() : isObject() ? obj_.size() : 0; }
	const Value& operator[](size_t i) const;
	Value& push(Value v);

	// Objects (insertion order kept)
	const std::vector<Member>& members() const { return obj_; }
	const Value* find(const std::string& key) const;
	Value* find(const std::string& key);
	bool has(const std::string& key) const { return find(key) != nullptr; }
	const Value& operator[](const std::string& key) const; // null Value when missing
	Value& set(const std::string& key, Value v);           // replaces or appends
	bool erase(const std::string& key);

	bool operator==(const Value& o) const;
	bool operator!=(const Value& o) const { return !(*this == o); }

private:
	Type type_ = Type::Null;
	bool bool_ = false;
	double num_ = 0.0;
	std::string str_;
	std::vector<Value> arr_;
	std::vector<Member> obj_;
};

struct ParseError {
	int line = 0;
	int column = 0;
	std::string message;
	std::string str() const;
};

// Parses a whole document. Returns false and fills err on malformed input.
bool parse(const std::string& text, Value& out, ParseError* err = nullptr);

// indent < 0: compact; otherwise pretty-printed with that many spaces.
std::string dump(const Value& v, int indent = -1);

// Shortest decimal that parses back to the same double ("0.45", not "0.45000000000000001").
std::string formatNumber(double n);

} // namespace arena::json
