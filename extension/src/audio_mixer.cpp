#include "audio_mixer.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <deque>

namespace arena_audio {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kSqrt2 = 1.41421356237309504880;
constexpr double kSqrtHalf = 0.70710678118654752440;

uint32_t rd32(const uint8_t* p) { return p[0] | (p[1] << 8) | (p[2] << 16) | (static_cast<uint32_t>(p[3]) << 24); }
uint16_t rd16(const uint8_t* p) { return static_cast<uint16_t>(p[0] | (p[1] << 8)); }
void wr32(std::vector<uint8_t>& v, uint32_t x) { for (int i = 0; i < 4; ++i) v.push_back(static_cast<uint8_t>(x >> (8 * i))); }
void wr16(std::vector<uint8_t>& v, uint16_t x) { v.push_back(static_cast<uint8_t>(x)); v.push_back(static_cast<uint8_t>(x >> 8)); }

float db_to_gain(float db) { return std::pow(10.0f, db / 20.0f); }

struct Biquad {
	double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
	double z1[2] = { 0, 0 }, z2[2] = { 0, 0 };
	double run(double x, int ch) {
		const double y = b0 * x + z1[ch];
		z1[ch] = b1 * x - a1 * y + z2[ch];
		z2[ch] = b2 * x - a2 * y;
		return y;
	}
	static Biquad highpass(double fc, double sr) {
		const double w = 2.0 * kPi * fc / sr, c = std::cos(w), al = std::sin(w) / (2.0 * kSqrtHalf);
		const double a0 = 1.0 + al;
		Biquad q;
		q.b0 = (1.0 + c) / 2.0 / a0;
		q.b1 = -(1.0 + c) / a0;
		q.b2 = (1.0 + c) / 2.0 / a0;
		q.a1 = -2.0 * c / a0;
		q.a2 = (1.0 - al) / a0;
		return q;
	}
};

// Piecewise-linear gain of one music layer, evaluated at increasing sample positions.
struct Ramp {
	std::vector<MusicCue> cues; // sorted by sample, this layer only
	size_t next = 0;
	float from = 0.0f, to = 0.0f;
	int64_t start = 0, len = 0;

	float at(int64_t s) {
		while (next < cues.size() && cues[next].sample <= s) {
			const float cur = value(cues[next].sample);
			from = cur;
			to = cues[next].gain;
			start = cues[next].sample;
			len = cues[next].fade;
			++next;
		}
		return value(s);
	}
	float value(int64_t s) const {
		if (len <= 0 || s >= start + len) return to;
		if (s <= start) return from;
		return from + (to - from) * static_cast<float>(s - start) / static_cast<float>(len);
	}
};

} // namespace

bool parse_wav(const uint8_t* b, size_t size, Clip& out, std::string& error) {
	if (size < 12 || std::memcmp(b, "RIFF", 4) != 0 || std::memcmp(b + 8, "WAVE", 4) != 0) {
		error = "not a RIFF/WAVE file";
		return false;
	}
	int channels = 0, bits = 0;
	uint32_t rate = 0;
	const uint8_t* data = nullptr;
	uint32_t data_len = 0;
	size_t pos = 12;
	while (pos + 8 <= size) {
		const uint32_t len = rd32(b + pos + 4);
		const uint8_t* body = b + pos + 8;
		if (pos + 8 + len > size) {
			error = "truncated chunk";
			return false;
		}
		if (std::memcmp(b + pos, "fmt ", 4) == 0 && len >= 16) {
			if (rd16(body) != 1) {
				error = "only PCM WAV is supported";
				return false;
			}
			channels = rd16(body + 2);
			rate = rd32(body + 4);
			bits = rd16(body + 14);
		} else if (std::memcmp(b + pos, "data", 4) == 0) {
			data = body;
			data_len = len;
		}
		pos += 8 + len + (len & 1u);
	}
	if (!data || channels < 1 || channels > 2 || bits != 16) {
		error = "need 16-bit mono or stereo PCM";
		return false;
	}
	if (rate != static_cast<uint32_t>(kSampleRate)) {
		error = "sample rate must be 48000 Hz";
		return false;
	}
	const size_t count = data_len / 2;
	out.channels = channels;
	out.data.resize(count);
	for (size_t i = 0; i < count; ++i) {
		out.data[i] = static_cast<float>(static_cast<int16_t>(rd16(data + i * 2))) / 32768.0f;
	}
	return true;
}

std::vector<uint8_t> make_wav(const std::vector<int16_t>& pcm, int channels, int sample_rate) {
	std::vector<uint8_t> v;
	const uint32_t bytes = static_cast<uint32_t>(pcm.size() * 2);
	v.reserve(44 + bytes);
	v.insert(v.end(), { 'R', 'I', 'F', 'F' });
	wr32(v, 36 + bytes);
	v.insert(v.end(), { 'W', 'A', 'V', 'E', 'f', 'm', 't', ' ' });
	wr32(v, 16);
	wr16(v, 1);
	wr16(v, static_cast<uint16_t>(channels));
	wr32(v, static_cast<uint32_t>(sample_rate));
	wr32(v, static_cast<uint32_t>(sample_rate * channels * 2));
	wr16(v, static_cast<uint16_t>(channels * 2));
	wr16(v, 16);
	v.insert(v.end(), { 'd', 'a', 't', 'a' });
	wr32(v, bytes);
	for (int16_t s : pcm) wr16(v, static_cast<uint16_t>(s));
	return v;
}

bool Bank::add_wav(const std::string& group, const uint8_t* bytes, size_t size, std::string& error) {
	Clip c;
	if (!parse_wav(bytes, size, c, error)) return false;
	add_clip(group, std::move(c));
	return true;
}

const Clip* Bank::get(const std::string& group, uint32_t seed) const {
	auto it = groups_.find(group);
	if (it == groups_.end() || it->second.empty()) return nullptr;
	return &it->second[seed % it->second.size()];
}

int Bank::variants(const std::string& group) const {
	auto it = groups_.find(group);
	return it == groups_.end() ? 0 : static_cast<int>(it->second.size());
}

double integrated_lufs(const float* x, int64_t frames) {
	// K-weighting at 48 kHz (BS.1770-4, table 1 and 2).
	Biquad shelf, hp;
	shelf.b0 = 1.53512485958697; shelf.b1 = -2.69169618940638; shelf.b2 = 1.19839281085285;
	shelf.a1 = -1.69065929318241; shelf.a2 = 0.73248077421585;
	hp.b0 = 1.0; hp.b1 = -2.0; hp.b2 = 1.0;
	hp.a1 = -1.99004745483398; hp.a2 = 0.99007225036621;
	const int64_t step = kSampleRate / 10;            // 100 ms
	const int64_t block = step * 4;                   // 400 ms, 75 % overlap
	if (frames < block) return -100.0;
	std::vector<double> power(static_cast<size_t>(frames / step), 0.0);
	for (int64_t i = 0; i < frames; ++i) {
		double p = 0.0;
		for (int ch = 0; ch < 2; ++ch) {
			const double y = hp.run(shelf.run(x[i * 2 + ch], ch), ch);
			p += y * y;
		}
		const size_t k = static_cast<size_t>(i / step);
		if (k < power.size()) power[k] += p;
	}
	std::vector<double> blocks;
	for (size_t k = 0; k + 4 <= power.size(); ++k) {
		blocks.push_back((power[k] + power[k + 1] + power[k + 2] + power[k + 3]) / static_cast<double>(block));
	}
	auto loud = [](double z) { return -0.691 + 10.0 * std::log10(std::max(z, 1e-20)); };
	double sum = 0.0;
	int count = 0;
	for (double z : blocks) {
		if (loud(z) > -70.0) { sum += z; ++count; }
	}
	if (count == 0) return -100.0;
	const double rel = loud(sum / count) - 10.0;
	sum = 0.0;
	count = 0;
	for (double z : blocks) {
		if (loud(z) > -70.0 && loud(z) > rel) { sum += z; ++count; }
	}
	return count ? loud(sum / count) : -100.0;
}

std::vector<int16_t> render(const Bank& bank, const Plan& plan, int64_t frames, const MixSettings& st, MixStats* stats) {
	MixStats local;
	MixStats& s = stats ? *stats : local;
	s = MixStats();
	if (frames <= 0) return {};
	std::vector<float> sfx(static_cast<size_t>(frames) * 2, 0.0f);
	std::vector<float> music(static_cast<size_t>(frames) * 2, 0.0f);

	// ---- effects: each cue starts exactly at tick * 800
	for (const Cue& c : plan.cues) {
		if (!st.sfx && c.group.rfind("jingle", 0) != 0) continue;
		if (!st.music && c.group.rfind("jingle", 0) == 0) continue;
		const Clip* clip = bank.get(c.group, c.seed);
		if (!clip) {
			if (!c.voice) ++s.cues_missing;
			continue;
		}
		const int64_t start = static_cast<int64_t>(c.tick) * kSamplesPerTick;
		if (start >= frames) continue;
		++s.cues_played;
		const float g = db_to_gain(c.gain_db + (c.group.rfind("jingle", 0) == 0 ? st.music_db + 6.0f : st.sfx_db));
		const float ang = (std::clamp(c.pan, -1.0f, 1.0f) + 1.0f) * static_cast<float>(kPi) / 4.0f;
		const float gl = g * std::cos(ang) * static_cast<float>(kSqrt2);
		const float gr = g * std::sin(ang) * static_cast<float>(kSqrt2);
		const size_t n = clip->frames();
		const int ch = clip->channels;
		const double rate = c.rate > 0.05f ? c.rate : 1.0;
		const int64_t out_len = static_cast<int64_t>(std::floor(static_cast<double>(n - 1) / rate)) + 1;
		for (int64_t i = 0; i < out_len && start + i < frames; ++i) {
			const double pos = static_cast<double>(i) * rate;
			const size_t i0 = static_cast<size_t>(pos);
			const float fr = static_cast<float>(pos - static_cast<double>(i0));
			const size_t i1 = std::min(i0 + 1, n - 1);
			float l, r;
			if (ch == 1) {
				l = r = clip->data[i0] + (clip->data[i1] - clip->data[i0]) * fr;
			} else {
				l = clip->data[i0 * 2] + (clip->data[i1 * 2] - clip->data[i0 * 2]) * fr;
				r = clip->data[i0 * 2 + 1] + (clip->data[i1 * 2 + 1] - clip->data[i0 * 2 + 1]) * fr;
			}
			const size_t o = static_cast<size_t>(start + i) * 2;
			sfx[o] += l * gl;
			sfx[o + 1] += r * gr;
		}
	}

	// ---- music: stems looped from their origin, gains from the layer ramps
	Ramp ramps[LAYER_COUNT];
	for (const MusicCue& m : plan.music) {
		if (m.layer >= 0 && m.layer < LAYER_COUNT) ramps[m.layer].cues.push_back(m);
	}
	for (Ramp& r : ramps) {
		std::stable_sort(r.cues.begin(), r.cues.end(), [](const MusicCue& a, const MusicCue& b) { return a.sample < b.sample; });
	}
	const float music_gain = db_to_gain(st.music_db);
	for (int l = LAYER_PRE; l <= LAYER_CLIMAX && st.music; ++l) {
		const Clip* stem = bank.get(layer_group(l), 0);
		if (!stem || stem->frames() == 0) continue;
		const int64_t origin = l == LAYER_PRE ? 0 : plan.music_origin;
		if (origin < 0) continue;
		const int64_t len = static_cast<int64_t>(stem->frames());
		Ramp r = ramps[l];
		for (int64_t i = 0; i < frames; ++i) {
			const float g = r.at(i);
			if (g <= 0.0f || i < origin) continue;
			const int64_t k = (i - origin) % len;
			const size_t o = static_cast<size_t>(i) * 2;
			if (stem->channels == 2) {
				music[o] += stem->data[static_cast<size_t>(k) * 2] * g;
				music[o + 1] += stem->data[static_cast<size_t>(k) * 2 + 1] * g;
			} else {
				music[o] += stem->data[static_cast<size_t>(k)] * g;
				music[o + 1] += stem->data[static_cast<size_t>(k)] * g;
			}
		}
	}
	// Bus gain and ducks, then sum.
	std::vector<Duck> ducks = plan.ducks;
	std::sort(ducks.begin(), ducks.end(), [](const Duck& a, const Duck& b) { return a.sample < b.sample; });
	const int64_t duck_in = kSampleRate * 20 / 1000, duck_out = kSampleRate * 150 / 1000;
	Ramp bus = ramps[LAYER_BUS];
	if (bus.cues.empty()) bus.to = bus.from = 1.0f;
	size_t dk = 0;
	std::vector<float> mix(static_cast<size_t>(frames) * 2);
	for (int64_t i = 0; i < frames; ++i) {
		while (dk < ducks.size() && ducks[dk].sample + ducks[dk].hold + duck_in + duck_out < i) ++dk;
		float duck_db = 0.0f;
		for (size_t j = dk; j < ducks.size() && ducks[j].sample <= i; ++j) {
			const Duck& d = ducks[j];
			const int64_t t = i - d.sample;
			float k;
			if (t < duck_in) k = static_cast<float>(t) / static_cast<float>(duck_in);
			else if (t < duck_in + d.hold) k = 1.0f;
			else k = 1.0f - std::min(1.0f, static_cast<float>(t - duck_in - d.hold) / static_cast<float>(duck_out));
			duck_db = std::min(duck_db, d.depth_db * k);
		}
		const float g = music_gain * bus.at(i) * (duck_db < 0.0f ? db_to_gain(duck_db) : 1.0f);
		const size_t o = static_cast<size_t>(i) * 2;
		mix[o] = sfx[o] + music[o] * g;
		mix[o + 1] = sfx[o + 1] + music[o + 1] * g;
	}
	sfx.clear();
	sfx.shrink_to_fit();
	music.clear();
	music.shrink_to_fit();

	// ---- high-pass (phone speakers cannot play the sub-bass anyway; it only eats headroom)
	Biquad hp = Biquad::highpass(st.highpass_hz, kSampleRate);
	for (int64_t i = 0; i < frames; ++i) {
		for (int ch = 0; ch < 2; ++ch) {
			const size_t o = static_cast<size_t>(i) * 2 + static_cast<size_t>(ch);
			mix[o] = static_cast<float>(hp.run(mix[o], ch));
		}
	}

	// ---- loudness
	s.lufs_before = integrated_lufs(mix.data(), frames);
	float gain = 1.0f;
	if (st.normalize && s.lufs_before > -70.0) {
		s.gain_db = std::min(static_cast<double>(st.max_gain_db), st.target_lufs - s.lufs_before);
		gain = db_to_gain(static_cast<float>(s.gain_db));
	}

	// ---- look-ahead limiter. need[i] is the gain that keeps sample i under the ceiling; m is its
	// minimum over the next L samples and the applied gain is m averaged over the previous L, which
	// is never above need[i] (every average term's window contains i) and has no steps.
	const float ceiling = db_to_gain(st.ceiling_db);
	const int64_t L = kSampleRate * 5 / 1000;
	std::vector<float> fin(static_cast<size_t>(frames) * 2);
	auto limit = [&](float gain) {
		std::vector<float> need(static_cast<size_t>(frames));
		for (int64_t i = 0; i < frames; ++i) {
			const size_t o = static_cast<size_t>(i) * 2;
			const float pk = std::max(std::fabs(mix[o]), std::fabs(mix[o + 1])) * gain;
			need[static_cast<size_t>(i)] = pk > ceiling ? ceiling / pk : 1.0f;
		}
		std::vector<float> m(static_cast<size_t>(frames));
		std::deque<int64_t> q; // sliding-window minimum over [i, i + L]
		int64_t pushed = 0;
		for (int64_t i = 0; i < frames; ++i) {
			while (pushed <= std::min(i + L, frames - 1)) {
				while (!q.empty() && need[static_cast<size_t>(q.back())] >= need[static_cast<size_t>(pushed)]) q.pop_back();
				q.push_back(pushed++);
			}
			while (q.front() < i) q.pop_front();
			m[static_cast<size_t>(i)] = need[static_cast<size_t>(q.front())];
		}
		const float release = std::exp(-1.0f / (0.08f * kSampleRate)); // 80 ms
		double acc = 0.0;
		float g_prev = 1.0f;
		int64_t limited = 0;
		double peak = 0.0;
		for (int64_t i = 0; i < frames; ++i) {
			acc += m[static_cast<size_t>(i)];
			if (i - L - 1 >= 0) acc -= m[static_cast<size_t>(i - L - 1)];
			const int64_t cnt = std::min<int64_t>(i + 1, L + 1);
			// Before the first L samples the average is padded with 1.0 (no reduction yet).
			const float avg = static_cast<float>((acc + static_cast<double>(L + 1 - cnt)) / static_cast<double>(L + 1));
			const float target = std::min(avg, need[static_cast<size_t>(i)]);
			float g = std::min(target, g_prev * release + (1.0f - release));
			g_prev = g;
			if (g < 0.891f) ++limited; // > 1 dB reduction
			for (int ch = 0; ch < 2; ++ch) {
				const size_t o = static_cast<size_t>(i) * 2 + static_cast<size_t>(ch);
				float y = mix[o] * gain * g;
				y = std::clamp(y, -ceiling, ceiling);
				fin[o] = y;
				peak = std::max(peak, static_cast<double>(std::fabs(y)));
			}
		}
		s.peak_db = peak > 0.0 ? 20.0 * std::log10(peak) : -100.0;
		s.limited_ms = 1000.0 * static_cast<double>(limited) / kSampleRate;
		s.lufs_after = integrated_lufs(fin.data(), frames);
	};
	limit(gain);
	// The limiter lowers the loudness a little when there are many hot transients: make up for it.
	for (int pass = 0; pass < 2 && st.normalize && s.lufs_after > -70.0; ++pass) {
		const double missing = st.target_lufs - s.lufs_after;
		if (missing < 0.3 || s.gain_db >= st.max_gain_db) break;
		s.gain_db = std::min(static_cast<double>(st.max_gain_db), s.gain_db + missing);
		limit(db_to_gain(static_cast<float>(s.gain_db)));
	}
	std::vector<int16_t> out(fin.size());
	for (size_t i = 0; i < fin.size(); ++i) out[i] = static_cast<int16_t>(std::lround(std::clamp(fin[i], -1.0f, 1.0f) * 32767.0f));
	return out;
}

} // namespace arena_audio
