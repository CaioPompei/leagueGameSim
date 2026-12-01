#pragma once

// Tiny regular expression matcher for JSON Schema "pattern" (search semantics, like
// std::regex_search). It replaces std::regex, which goes through std::locale: on Linux the
// extension's static C++ runtime and the system one can both be loaded, and mixing their locale
// objects crashes. This one touches no locale and no allocation-heavy machinery.
//
// Supported: literals, \-escapes (\d \w \s and escaped punctuation), '.', [classes] with ranges
// and negation, groups (...), alternation |, quantifiers ? * + {n} {n,} {n,m}, anchors ^ $.

#include <memory>
#include <string>

namespace arena::schema {

class Pattern {
public:
	Pattern();
	~Pattern();
	Pattern(Pattern&&) noexcept;
	Pattern& operator=(Pattern&&) noexcept;

	// False (with a message) when the pattern uses syntax this matcher does not support.
	bool compile(const std::string& pattern, std::string* error = nullptr);
	bool search(const std::string& subject) const;

private:
	struct Impl;
	std::unique_ptr<Impl> impl_;
};

} // namespace arena::schema
