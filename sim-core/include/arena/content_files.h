#pragma once

// Loads every *.json under a folder into a content::Library. For the CLI, tests and servers; the
// app loads through Godot's file API instead (res:// lives inside the APK).

#include "arena/content.h"

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

namespace arena::content {

inline bool readTextFile(const std::string& path, std::string& out) {
	std::ifstream in(path, std::ios::binary);
	if (!in) return false;
	std::ostringstream ss;
	ss << in.rdbuf();
	out = ss.str();
	return true;
}

// Returns the errors of every file that failed to load. Files are loaded in sorted path order so
// the result never depends on the file system.
inline std::vector<std::string> loadFolder(Library& lib, const std::string& folder, int* loaded = nullptr) {
	namespace fs = std::filesystem;
	std::vector<std::string> errors;
	std::vector<std::string> paths;
	std::error_code ec;
	for (fs::recursive_directory_iterator it(folder, ec), end; !ec && it != end; it.increment(ec))
		if (it->is_regular_file() && it->path().extension() == ".json") paths.push_back(it->path().generic_string());
	if (ec) errors.push_back(folder + ": " + ec.message());
	std::sort(paths.begin(), paths.end());
	int n = 0;
	for (const auto& p : paths) {
		std::string text;
		if (!readTextFile(p, text)) {
			errors.push_back(p + ": cannot read");
			continue;
		}
		AddResult r = lib.add(text, fs::relative(p, folder).generic_string());
		if (r.ok) ++n;
		errors.insert(errors.end(), r.errors.begin(), r.errors.end());
	}
	if (loaded) *loaded = n;
	return errors;
}

} // namespace arena::content
