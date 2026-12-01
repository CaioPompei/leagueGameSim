#include "pattern.h"

#include <climits>
#include <functional>
#include <utility>
#include <vector>

namespace arena::schema {

namespace {

struct Node;
using Seq = std::vector<Node>;

struct Node {
	enum class Kind : unsigned char { Char, Class, Any, Group, Start, End };
	Kind kind = Kind::Char;
	char c = 0;
	bool negate = false;
	std::vector<std::pair<unsigned char, unsigned char>> ranges; // Class
	std::vector<Seq> alts;                                       // Group
	int min = 1, max = 1;
};

void addClassEscape(Node& n, char e) {
	switch (e) {
	case 'd': n.ranges.push_back({'0', '9'}); break;
	case 'w':
		n.ranges.push_back({'a', 'z'});
		n.ranges.push_back({'A', 'Z'});
		n.ranges.push_back({'0', '9'});
		n.ranges.push_back({'_', '_'});
		break;
	case 's':
		for (char ws : {' ', '\t', '\n', '\r', '\f', '\v'})
			n.ranges.push_back({static_cast<unsigned char>(ws), static_cast<unsigned char>(ws)});
		break;
	default: n.ranges.push_back({static_cast<unsigned char>(e), static_cast<unsigned char>(e)});
	}
}

class Parser {
public:
	explicit Parser(const std::string& p) : p_(p) {}

	bool parse(std::vector<Seq>& alts, std::string& error) {
		if (!alternation(alts, error)) return false;
		if (i_ != p_.size()) {
			error = "unexpected ')'";
			return false;
		}
		return true;
	}

private:
	const std::string& p_;
	size_t i_ = 0;

	bool alternation(std::vector<Seq>& alts, std::string& error) {
		alts.emplace_back();
		while (i_ < p_.size()) {
			char ch = p_[i_];
			if (ch == ')') return true;
			if (ch == '|') {
				++i_;
				alts.emplace_back();
				continue;
			}
			Node n;
			if (!atom(n, error)) return false;
			if (!quantifier(n, error)) return false;
			alts.back().push_back(std::move(n));
		}
		return true;
	}

	bool atom(Node& n, std::string& error) {
		char ch = p_[i_++];
		switch (ch) {
		case '^': n.kind = Node::Kind::Start; return true;
		case '$': n.kind = Node::Kind::End; return true;
		case '.': n.kind = Node::Kind::Any; return true;
		case '(': {
			n.kind = Node::Kind::Group;
			if (p_.compare(i_, 2, "?:") == 0) i_ += 2;
			if (!alternation(n.alts, error)) return false;
			if (i_ >= p_.size() || p_[i_] != ')') {
				error = "missing ')'";
				return false;
			}
			++i_;
			return true;
		}
		case '[': return charClass(n, error);
		case '\\': {
			if (i_ >= p_.size()) {
				error = "trailing backslash";
				return false;
			}
			char e = p_[i_++];
			if (e == 'd' || e == 'w' || e == 's') {
				n.kind = Node::Kind::Class;
				addClassEscape(n, e);
			} else if (e == 'D' || e == 'W' || e == 'S' || e == 'b' || e == 'B' || (e >= '1' && e <= '9')) {
				error = std::string("unsupported escape \\") + e;
				return false;
			} else {
				n.kind = Node::Kind::Char;
				n.c = e == 'n' ? '\n' : e == 't' ? '\t' : e == 'r' ? '\r' : e;
			}
			return true;
		}
		case '*':
		case '+':
		case '?':
		case '{': error = std::string("nothing to repeat before '") + ch + "'"; return false;
		default: n.kind = Node::Kind::Char; n.c = ch; return true;
		}
	}

	bool charClass(Node& n, std::string& error) {
		n.kind = Node::Kind::Class;
		if (i_ < p_.size() && p_[i_] == '^') {
			n.negate = true;
			++i_;
		}
		bool first = true;
		while (i_ < p_.size() && (p_[i_] != ']' || first)) {
			first = false;
			unsigned char lo = static_cast<unsigned char>(p_[i_++]);
			if (lo == '\\') {
				if (i_ >= p_.size()) break;
				char e = p_[i_++];
				if (e == 'd' || e == 'w' || e == 's') {
					addClassEscape(n, e);
					continue;
				}
				lo = static_cast<unsigned char>(e);
			}
			unsigned char hi = lo;
			if (i_ + 1 < p_.size() && p_[i_] == '-' && p_[i_ + 1] != ']') {
				++i_;
				hi = static_cast<unsigned char>(p_[i_++]);
				if (hi == '\\' && i_ < p_.size()) hi = static_cast<unsigned char>(p_[i_++]);
				if (hi < lo) {
					error = "bad range in character class";
					return false;
				}
			}
			n.ranges.push_back({lo, hi});
		}
		if (i_ >= p_.size()) {
			error = "missing ']'";
			return false;
		}
		++i_; // ]
		return true;
	}

	bool number(int& out) {
		size_t start = i_;
		long v = 0;
		while (i_ < p_.size() && p_[i_] >= '0' && p_[i_] <= '9' && v < 100000) v = v * 10 + (p_[i_++] - '0');
		out = static_cast<int>(v);
		return i_ > start;
	}

	bool quantifier(Node& n, std::string& error) {
		if (i_ >= p_.size()) return true;
		char q = p_[i_];
		if (q == '?' || q == '*' || q == '+') {
			if (n.kind == Node::Kind::Start || n.kind == Node::Kind::End) {
				error = "cannot repeat an anchor";
				return false;
			}
			++i_;
			n.min = q == '+' ? 1 : 0;
			n.max = q == '?' ? 1 : INT_MAX;
		} else if (q == '{') {
			++i_;
			if (!number(n.min)) {
				error = "bad {n,m} quantifier";
				return false;
			}
			n.max = n.min;
			if (i_ < p_.size() && p_[i_] == ',') {
				++i_;
				if (!number(n.max)) n.max = INT_MAX;
			}
			if (i_ >= p_.size() || p_[i_] != '}' || n.max < n.min) {
				error = "bad {n,m} quantifier";
				return false;
			}
			++i_;
		} else {
			return true;
		}
		if (i_ < p_.size() && (p_[i_] == '?' || p_[i_] == '+')) {
			error = "lazy and possessive quantifiers are not supported";
			return false;
		}
		return true;
	}
};

class Matcher {
public:
	explicit Matcher(const std::string& s) : s_(s) {}

	using Cont = std::function<bool(size_t)>;

	bool alts(const std::vector<Seq>& alternatives, size_t pos, const Cont& k) const {
		for (const Seq& seq : alternatives)
			if (seqFrom(seq, 0, pos, k)) return true;
		return false;
	}

private:
	const std::string& s_;

	bool single(const Node& n, size_t pos, const Cont& k) const {
		switch (n.kind) {
		case Node::Kind::Char: return pos < s_.size() && s_[pos] == n.c && k(pos + 1);
		case Node::Kind::Any: return pos < s_.size() && s_[pos] != '\n' && k(pos + 1);
		case Node::Kind::Class: {
			if (pos >= s_.size()) return false;
			unsigned char ch = static_cast<unsigned char>(s_[pos]);
			bool in = false;
			for (const auto& r : n.ranges) in = in || (ch >= r.first && ch <= r.second);
			return in != n.negate && k(pos + 1);
		}
		case Node::Kind::Group: return alts(n.alts, pos, k);
		case Node::Kind::Start: return pos == 0 && k(pos);
		case Node::Kind::End: return pos == s_.size() && k(pos);
		}
		return false;
	}

	// Greedy repetition with backtracking.
	bool repeat(const Node& n, int count, size_t pos, const Cont& k) const {
		if (count < n.max) {
			bool more = single(n, pos, [&](size_t next) {
				if (next == pos && count >= n.min) return false; // an empty match would loop forever
				return repeat(n, count + 1, next, k);
			});
			if (more) return true;
		}
		return count >= n.min && k(pos);
	}

	bool seqFrom(const Seq& seq, size_t idx, size_t pos, const Cont& k) const {
		if (idx == seq.size()) return k(pos);
		const Node& n = seq[idx];
		Cont next = [&](size_t p) { return seqFrom(seq, idx + 1, p, k); };
		if (n.min == 1 && n.max == 1) return single(n, pos, next);
		return repeat(n, 0, pos, next);
	}
};

} // namespace

struct Pattern::Impl {
	std::vector<Seq> alts;
};

Pattern::Pattern() = default;
Pattern::~Pattern() = default;
Pattern::Pattern(Pattern&&) noexcept = default;
Pattern& Pattern::operator=(Pattern&&) noexcept = default;

bool Pattern::compile(const std::string& pattern, std::string* error) {
	auto impl = std::make_unique<Impl>();
	std::string err;
	Parser parser(pattern);
	if (!parser.parse(impl->alts, err)) {
		if (error) *error = err;
		return false;
	}
	impl_ = std::move(impl);
	return true;
}

bool Pattern::search(const std::string& subject) const {
	if (!impl_) return false;
	Matcher m(subject);
	for (size_t start = 0; start <= subject.size(); ++start)
		if (m.alts(impl_->alts, start, [](size_t) { return true; })) return true;
	return false;
}

} // namespace arena::schema
