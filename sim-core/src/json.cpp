#include "arena/json.h"

#include <cmath>
#include <locale>
#include <sstream>

namespace arena::json {

namespace {
const Value kNull;
constexpr int kMaxDepth = 64;

double parseDouble(const std::string& s, bool& ok) {
	// The classic locale makes this independent of the device language ("0.5", never "0,5").
	std::istringstream in(s);
	in.imbue(std::locale::classic());
	double d = 0.0;
	in >> d;
	ok = !in.fail() && in.peek() == std::char_traits<char>::eof() && std::isfinite(d);
	return d;
}

class Parser {
public:
	Parser(const std::string& t, ParseError* e) : text_(t), err_(e) {}

	bool document(Value& out) {
		skipWs();
		if (!value(out, 0)) return false;
		skipWs();
		if (pos_ != text_.size()) return fail("unexpected characters after the document");
		return true;
	}

private:
	const std::string& text_;
	ParseError* err_;
	size_t pos_ = 0;

	bool fail(const std::string& msg) {
		if (err_) {
			int line = 1, col = 1;
			for (size_t i = 0; i < pos_ && i < text_.size(); ++i) {
				if (text_[i] == '\n') {
					++line;
					col = 1;
				} else {
					++col;
				}
			}
			err_->line = line;
			err_->column = col;
			err_->message = msg;
		}
		return false;
	}

	bool eof() const { return pos_ >= text_.size(); }
	char peek() const { return eof() ? '\0' : text_[pos_]; }

	void skipWs() {
		while (!eof()) {
			char c = text_[pos_];
			if (c == ' ' || c == '\t' || c == '\n' || c == '\r') ++pos_;
			else break;
		}
	}

	bool literal(const char* word) {
		size_t n = std::char_traits<char>::length(word);
		if (text_.compare(pos_, n, word) != 0) return fail("invalid literal");
		pos_ += n;
		return true;
	}

	bool value(Value& out, int depth) {
		if (depth > kMaxDepth) return fail("document nested too deeply");
		switch (peek()) {
		case '{': return object(out, depth);
		case '[': return array(out, depth);
		case '"': {
			std::string s;
			if (!string(s)) return false;
			out = Value(std::move(s));
			return true;
		}
		case 't':
			out = Value(true);
			return literal("true");
		case 'f':
			out = Value(false);
			return literal("false");
		case 'n':
			out = Value();
			return literal("null");
		default: return number(out);
		}
	}

	bool object(Value& out, int depth) {
		++pos_; // {
		out = Value::object();
		skipWs();
		if (peek() == '}') {
			++pos_;
			return true;
		}
		for (;;) {
			skipWs();
			if (peek() != '"') return fail("expected a key in quotes");
			std::string key;
			if (!string(key)) return false;
			if (out.has(key)) return fail("duplicate key \"" + key + "\"");
			skipWs();
			if (peek() != ':') return fail("expected ':'");
			++pos_;
			skipWs();
			Value v;
			if (!value(v, depth + 1)) return false;
			out.set(key, std::move(v));
			skipWs();
			if (peek() == ',') {
				++pos_;
				continue;
			}
			if (peek() == '}') {
				++pos_;
				return true;
			}
			return fail("expected ',' or '}'");
		}
	}

	bool array(Value& out, int depth) {
		++pos_; // [
		out = Value::array();
		skipWs();
		if (peek() == ']') {
			++pos_;
			return true;
		}
		for (;;) {
			skipWs();
			Value v;
			if (!value(v, depth + 1)) return false;
			out.push(std::move(v));
			skipWs();
			if (peek() == ',') {
				++pos_;
				continue;
			}
			if (peek() == ']') {
				++pos_;
				return true;
			}
			return fail("expected ',' or ']'");
		}
	}

	static void utf8(std::string& s, uint32_t cp) {
		if (cp < 0x80) {
			s += static_cast<char>(cp);
		} else if (cp < 0x800) {
			s += static_cast<char>(0xC0 | (cp >> 6));
			s += static_cast<char>(0x80 | (cp & 0x3F));
		} else if (cp < 0x10000) {
			s += static_cast<char>(0xE0 | (cp >> 12));
			s += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
			s += static_cast<char>(0x80 | (cp & 0x3F));
		} else {
			s += static_cast<char>(0xF0 | (cp >> 18));
			s += static_cast<char>(0x80 | ((cp >> 12) & 0x3F));
			s += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
			s += static_cast<char>(0x80 | (cp & 0x3F));
		}
	}

	bool hex4(uint32_t& out) {
		if (pos_ + 4 > text_.size()) return fail("truncated \\u escape");
		out = 0;
		for (int i = 0; i < 4; ++i) {
			char c = text_[pos_++];
			out <<= 4;
			if (c >= '0' && c <= '9') out |= static_cast<uint32_t>(c - '0');
			else if (c >= 'a' && c <= 'f') out |= static_cast<uint32_t>(c - 'a' + 10);
			else if (c >= 'A' && c <= 'F') out |= static_cast<uint32_t>(c - 'A' + 10);
			else return fail("invalid \\u escape");
		}
		return true;
	}

	bool string(std::string& out) {
		++pos_; // "
		for (;;) {
			if (eof()) return fail("unterminated string");
			char c = text_[pos_++];
			if (c == '"') return true;
			if (static_cast<unsigned char>(c) < 0x20) return fail("control character in string");
			if (c != '\\') {
				out += c;
				continue;
			}
			if (eof()) return fail("unterminated string");
			char e = text_[pos_++];
			switch (e) {
			case '"': out += '"'; break;
			case '\\': out += '\\'; break;
			case '/': out += '/'; break;
			case 'b': out += '\b'; break;
			case 'f': out += '\f'; break;
			case 'n': out += '\n'; break;
			case 'r': out += '\r'; break;
			case 't': out += '\t'; break;
			case 'u': {
				uint32_t cp = 0;
				if (!hex4(cp)) return false;
				if (cp >= 0xD800 && cp <= 0xDBFF) {
					uint32_t lo = 0;
					if (text_.compare(pos_, 2, "\\u") != 0) return fail("unpaired surrogate");
					pos_ += 2;
					if (!hex4(lo)) return false;
					if (lo < 0xDC00 || lo > 0xDFFF) return fail("unpaired surrogate");
					cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
				} else if (cp >= 0xDC00 && cp <= 0xDFFF) {
					return fail("unpaired surrogate");
				}
				utf8(out, cp);
				break;
			}
			default: return fail("invalid escape");
			}
		}
	}

	bool number(Value& out) {
		size_t start = pos_;
		if (peek() == '-') ++pos_;
		if (peek() == '0') {
			++pos_;
		} else if (peek() >= '1' && peek() <= '9') {
			while (peek() >= '0' && peek() <= '9') ++pos_;
		} else {
			return fail("unexpected character");
		}
		if (peek() == '.') {
			++pos_;
			if (!(peek() >= '0' && peek() <= '9')) return fail("expected digits after '.'");
			while (peek() >= '0' && peek() <= '9') ++pos_;
		}
		if (peek() == 'e' || peek() == 'E') {
			++pos_;
			if (peek() == '+' || peek() == '-') ++pos_;
			if (!(peek() >= '0' && peek() <= '9')) return fail("expected exponent digits");
			while (peek() >= '0' && peek() <= '9') ++pos_;
		}
		bool ok = false;
		double d = parseDouble(text_.substr(start, pos_ - start), ok);
		if (!ok) return fail("number out of range");
		out = Value(d);
		return true;
	}
};

void escape(std::string& out, const std::string& s) {
	out += '"';
	for (char c : s) {
		switch (c) {
		case '"': out += "\\\""; break;
		case '\\': out += "\\\\"; break;
		case '\n': out += "\\n"; break;
		case '\r': out += "\\r"; break;
		case '\t': out += "\\t"; break;
		case '\b': out += "\\b"; break;
		case '\f': out += "\\f"; break;
		default:
			if (static_cast<unsigned char>(c) < 0x20) {
				static const char* hex = "0123456789abcdef";
				out += "\\u00";
				out += hex[(c >> 4) & 0xF];
				out += hex[c & 0xF];
			} else {
				out += c;
			}
		}
	}
	out += '"';
}

void write(std::string& out, const Value& v, int indent, int level) {
	auto newline = [&](int lvl) {
		if (indent < 0) return;
		out += '\n';
		out.append(static_cast<size_t>(indent * lvl), ' ');
	};
	switch (v.type()) {
	case Value::Type::Null: out += "null"; break;
	case Value::Type::Bool: out += v.asBool() ? "true" : "false"; break;
	case Value::Type::Number: out += formatNumber(v.asNumber()); break;
	case Value::Type::String: escape(out, v.asString()); break;
	case Value::Type::Array:
		if (v.items().empty()) {
			out += "[]";
			break;
		}
		out += '[';
		for (size_t i = 0; i < v.items().size(); ++i) {
			if (i) out += ',';
			newline(level + 1);
			write(out, v.items()[i], indent, level + 1);
		}
		newline(level);
		out += ']';
		break;
	case Value::Type::Object:
		if (v.members().empty()) {
			out += "{}";
			break;
		}
		out += '{';
		for (size_t i = 0; i < v.members().size(); ++i) {
			if (i) out += ',';
			newline(level + 1);
			escape(out, v.members()[i].first);
			out += indent < 0 ? ":" : ": ";
			write(out, v.members()[i].second, indent, level + 1);
		}
		newline(level);
		out += '}';
		break;
	}
}

} // namespace

bool Value::isInteger() const {
	return isNumber() && std::floor(num_) == num_ && std::fabs(num_) <= 9007199254740992.0;
}

const Value& Value::operator[](size_t i) const { return isArray() && i < arr_.size() ? arr_[i] : kNull; }

Value& Value::push(Value v) {
	if (type_ != Type::Array) *this = array();
	arr_.push_back(std::move(v));
	return arr_.back();
}

const Value* Value::find(const std::string& key) const {
	if (!isObject()) return nullptr;
	for (const auto& m : obj_)
		if (m.first == key) return &m.second;
	return nullptr;
}

Value* Value::find(const std::string& key) {
	if (!isObject()) return nullptr;
	for (auto& m : obj_)
		if (m.first == key) return &m.second;
	return nullptr;
}

const Value& Value::operator[](const std::string& key) const {
	const Value* v = find(key);
	return v ? *v : kNull;
}

Value& Value::set(const std::string& key, Value v) {
	if (type_ != Type::Object) *this = object();
	if (Value* existing = find(key)) return *existing = std::move(v);
	obj_.emplace_back(key, std::move(v));
	return obj_.back().second;
}

bool Value::erase(const std::string& key) {
	for (size_t i = 0; i < obj_.size(); ++i) {
		if (obj_[i].first == key) {
			obj_.erase(obj_.begin() + static_cast<std::ptrdiff_t>(i));
			return true;
		}
	}
	return false;
}

bool Value::operator==(const Value& o) const {
	if (type_ != o.type_) return false;
	switch (type_) {
	case Type::Null: return true;
	case Type::Bool: return bool_ == o.bool_;
	case Type::Number: return num_ == o.num_;
	case Type::String: return str_ == o.str_;
	case Type::Array: return arr_ == o.arr_;
	case Type::Object: {
		if (obj_.size() != o.obj_.size()) return false;
		for (const auto& m : obj_) {
			const Value* other = o.find(m.first);
			if (!other || !(*other == m.second)) return false;
		}
		return true;
	}
	}
	return false;
}

std::string ParseError::str() const {
	return "line " + std::to_string(line) + ", column " + std::to_string(column) + ": " + message;
}

bool parse(const std::string& text, Value& out, ParseError* err) {
	Parser p(text, err);
	Value v;
	if (!p.document(v)) return false;
	out = std::move(v);
	return true;
}

std::string dump(const Value& v, int indent) {
	std::string out;
	write(out, v, indent, 0);
	return out;
}

std::string formatNumber(double n) {
	if (!std::isfinite(n)) return "null";
	if (std::floor(n) == n && std::fabs(n) < 1e15) {
		std::ostringstream o;
		o.imbue(std::locale::classic());
		o << static_cast<long long>(n);
		return o.str();
	}
	for (int precision = 1; precision <= 17; ++precision) {
		std::ostringstream o;
		o.imbue(std::locale::classic());
		o.precision(precision);
		o << n;
		bool ok = false;
		if (parseDouble(o.str(), ok) == n && ok) return o.str();
	}
	std::ostringstream o;
	o.imbue(std::locale::classic());
	o.precision(17);
	o << n;
	return o.str();
}

} // namespace arena::json
