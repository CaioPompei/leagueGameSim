#include "video_encoder.h"

#include "yuv.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <chrono>
#include <cstring>
#include <string>
#include <vector>

#ifdef __ANDROID__
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <android/native_window.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>
#include <media/NdkMediaMuxer.h>
#include <unistd.h>
#endif

using namespace godot;

namespace {

int64_t now_us() {
	return std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now().time_since_epoch())
			.count();
}

} // namespace

#ifdef __ANDROID__

#ifndef EGL_RECORDABLE_ANDROID
#define EGL_RECORDABLE_ANDROID 0x3142
#endif
#ifndef EGL_OPENGL_ES3_BIT_KHR
#define EGL_OPENGL_ES3_BIT_KHR 0x0040
#endif

namespace {

constexpr const char* kMime = "video/avc";
constexpr int32_t kColorFormatSurface = 0x7F000789;     // MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface
constexpr int32_t kColorFormatYUV420Planar = 19;        // I420
constexpr int32_t kColorFormatYUV420SemiPlanar = 21;    // NV12
constexpr int32_t kAvcProfileHigh = 8;
constexpr int32_t kAvcLevel42 = 0x2000;                 // 1080p at 60 fps
constexpr int64_t kDrainTimeoutUs = 5'000'000;
constexpr const char* kAudioMime = "audio/mp4a-latm";
constexpr int32_t kAacProfileLC = 2;
constexpr int kAudioChunkFrames = 1024;  // one AAC frame per input buffer
constexpr size_t kMaxPendingPackets = 600; // packets held while waiting for the other track's format

// Entry points added after API 24 (the app's minSdk) are resolved at runtime, so the library still
// loads on Android 7 and simply falls back to the buffer path there.
struct MediaApi {
	media_status_t (*create_input_surface)(AMediaCodec*, ANativeWindow**) = nullptr;     // API 26
	media_status_t (*signal_end_of_input_stream)(AMediaCodec*) = nullptr;                // API 26
	AMediaFormat* (*get_input_format)(AMediaCodec*) = nullptr;                           // API 28
	media_status_t (*get_name)(AMediaCodec*, char**) = nullptr;                          // API 28
	void (*release_name)(AMediaCodec*, char*) = nullptr;                                 // API 28
};

const MediaApi& media_api() {
	static MediaApi api = [] {
		MediaApi a;
		void* lib = dlopen("libmediandk.so", RTLD_NOW);
		if (lib) {
			a.create_input_surface = reinterpret_cast<decltype(a.create_input_surface)>(dlsym(lib, "AMediaCodec_createInputSurface"));
			a.signal_end_of_input_stream = reinterpret_cast<decltype(a.signal_end_of_input_stream)>(dlsym(lib, "AMediaCodec_signalEndOfInputStream"));
			a.get_input_format = reinterpret_cast<decltype(a.get_input_format)>(dlsym(lib, "AMediaCodec_getInputFormat"));
			a.get_name = reinterpret_cast<decltype(a.get_name)>(dlsym(lib, "AMediaCodec_getName"));
			a.release_name = reinterpret_cast<decltype(a.release_name)>(dlsym(lib, "AMediaCodec_releaseName"));
		}
		return a;
	}();
	return api;
}

typedef EGLBoolean (*PresentationTimeFn)(EGLDisplay, EGLSurface, int64_t);

const char* kVertexShader = R"(#version 300 es
void main() {
	vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
	gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
}
)";

// Copies the viewport texture 1:1. Row 0 of Godot's render target is the top of the image, while
// gl_FragCoord.y = 0 is the bottom of the encoder surface, hence the flip. With u_rotate the frame
// is stored landscape and rotated back by the MP4 orientation hint (see yuv.h).
const char* kFragmentShader = R"(#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D u_tex;
uniform int u_rotate;
uniform ivec2 u_out;
out vec4 frag;
void main() {
	ivec2 f = ivec2(gl_FragCoord.xy);
	int ex = f.x;
	int ey = u_out.y - 1 - f.y;
	ivec2 src = (u_rotate != 0) ? ivec2(u_out.y - 1 - ey, ex) : ivec2(ex, ey);
	frag = vec4(texelFetch(u_tex, src, 0).rgb, 1.0);
}
)";

GLuint compile_shader(GLenum type, const char* src, std::string& log) {
	GLuint s = glCreateShader(type);
	glShaderSource(s, 1, &src, nullptr);
	glCompileShader(s);
	GLint ok = 0;
	glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
	if (!ok) {
		char buf[1024] = {};
		glGetShaderInfoLog(s, sizeof(buf) - 1, nullptr, buf);
		log = buf;
		glDeleteShader(s);
		return 0;
	}
	return s;
}

struct SavedEgl {
	EGLDisplay display = EGL_NO_DISPLAY;
	EGLContext context = EGL_NO_CONTEXT;
	EGLSurface draw = EGL_NO_SURFACE;
	EGLSurface read = EGL_NO_SURFACE;

	static SavedEgl current() {
		SavedEgl s;
		s.display = eglGetCurrentDisplay();
		s.context = eglGetCurrentContext();
		s.draw = eglGetCurrentSurface(EGL_DRAW);
		s.read = eglGetCurrentSurface(EGL_READ);
		return s;
	}
	void restore() const {
		if (display != EGL_NO_DISPLAY) {
			eglMakeCurrent(display, draw, read, context);
		}
	}
};

} // namespace

struct VideoEncoder::Impl {
	// Requested
	int width = 0;
	int height = 0;
	int fps = 60;
	int bitrate = 0;

	// Chosen
	bool active = false;
	bool surface = false;
	bool rotated = false;
	int enc_w = 0;
	int enc_h = 0;
	int color_format = 0;
	int profile = 0;
	int stride = 0;
	int slice_height = 0;
	std::string codec_name;
	std::string error;

	// Media
	int fd = -1;
	AMediaCodec* codec = nullptr;
	AMediaMuxer* muxer = nullptr;
	ssize_t track = -1;
	bool muxer_started = false;
	bool got_eos = false;
	ANativeWindow* window = nullptr;

	// Packets written before the muxer could start (it needs every track's format first).
	struct Pending {
		bool audio = false;
		std::vector<uint8_t> data;
		AMediaCodecBufferInfo info = {};
	};
	std::vector<Pending> pending;

	// Audio (AAC-LC), from 16-bit interleaved PCM handed over before begin()
	std::vector<int16_t> pcm;
	int audio_rate = 48000;
	int audio_channels = 2;
	int audio_bitrate = 192000;
	AMediaCodec* acodec = nullptr;
	ssize_t atrack = -1;
	bool aeos = false;
	int64_t afed = 0;  // PCM frames queued to the encoder
	int64_t asamples = 0;
	int64_t abytes = 0;
	int32_t aenc_delay = -1;
	std::string audio_error;

	// EGL (surface path)
	EGLDisplay display = EGL_NO_DISPLAY;
	EGLContext context = EGL_NO_CONTEXT;
	EGLSurface egl_surface = EGL_NO_SURFACE;
	GLuint program = 0;
	GLuint vao = 0;
	GLuint sampler = 0;
	GLint loc_tex = -1;
	GLint loc_rotate = -1;
	GLint loc_out = -1;
	PresentationTimeFn presentation_time = nullptr;

	// Stats
	int64_t frames = 0;
	int64_t samples = 0;
	int64_t bytes = 0;
	int64_t push_us = 0;
	int64_t drain_us = 0;
	int64_t finish_us = 0;

	~Impl() { release(); }

	void fail(const std::string& msg) {
		error = msg;
		UtilityFunctions::push_warning(String("VideoEncoder: ") + String(msg.c_str()));
	}

	bool try_configure(bool want_surface, bool rot, int prof, int color) {
		const MediaApi& api = media_api();
		AMediaCodec* c = AMediaCodec_createEncoderByType(kMime);
		if (!c) {
			fail("no H.264 encoder on this device");
			return false;
		}
		const int w = rot ? height : width;
		const int h = rot ? width : height;
		AMediaFormat* f = AMediaFormat_new();
		AMediaFormat_setString(f, "mime", kMime);
		AMediaFormat_setInt32(f, "width", w);
		AMediaFormat_setInt32(f, "height", h);
		AMediaFormat_setInt32(f, "color-format", color);
		AMediaFormat_setInt32(f, "bitrate", bitrate);
		AMediaFormat_setInt32(f, "frame-rate", fps);
		AMediaFormat_setInt32(f, "i-frame-interval", 1);
		if (prof) {
			AMediaFormat_setInt32(f, "profile", prof);
			AMediaFormat_setInt32(f, "level", kAvcLevel42);
		}
		const media_status_t st = AMediaCodec_configure(c, f, nullptr, nullptr, AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
		AMediaFormat_delete(f);
		if (st != AMEDIA_OK) {
			AMediaCodec_delete(c);
			return false;
		}
		if (want_surface) {
			ANativeWindow* win = nullptr;
			if (api.create_input_surface(c, &win) != AMEDIA_OK || !win) {
				AMediaCodec_delete(c);
				return false;
			}
			window = win;
		}
		codec = c;
		surface = want_surface;
		rotated = rot;
		enc_w = w;
		enc_h = h;
		color_format = color;
		profile = prof;
		return true;
	}

	// Tries portrait first, then landscape + orientation hint (some encoders cap the width at
	// 1920 but not every one accepts 1080 x 1920); High profile first, then the encoder default.
	bool open_codec(bool want_surface) {
		static const int kSurfaceColors[] = { kColorFormatSurface };
		static const int kBufferColors[] = { kColorFormatYUV420SemiPlanar, kColorFormatYUV420Planar };
		const int* colors = want_surface ? kSurfaceColors : kBufferColors;
		const int ncolors = want_surface ? 1 : 2;
		for (bool rot : { false, true }) {
			for (int prof : { kAvcProfileHigh, 0 }) {
				for (int i = 0; i < ncolors; ++i) {
					if (try_configure(want_surface, rot, prof, colors[i])) {
						return true;
					}
					if (!error.empty()) {
						return false; // no encoder at all
					}
				}
			}
		}
		return false;
	}

	bool setup_egl() {
		const SavedEgl godot_egl = SavedEgl::current();
		if (godot_egl.display == EGL_NO_DISPLAY || godot_egl.context == EGL_NO_CONTEXT) {
			fail("no current EGL context (the surface path needs the GL Compatibility renderer)");
			return false;
		}
		display = godot_egl.display;
		presentation_time = reinterpret_cast<PresentationTimeFn>(eglGetProcAddress("eglPresentationTimeANDROID"));
		if (!presentation_time) {
			fail("eglPresentationTimeANDROID is missing");
			return false;
		}
		EGLConfig config = nullptr;
		EGLint count = 0;
		for (int alpha : { 8, 0 }) {
			const EGLint attrs[] = {
				EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, alpha,
				EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT_KHR, EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
				EGL_RECORDABLE_ANDROID, 1, EGL_NONE
			};
			if (eglChooseConfig(display, attrs, &config, 1, &count) && count > 0) {
				break;
			}
		}
		if (count <= 0) {
			fail("no recordable EGL config");
			return false;
		}
		const EGLint ctx_attrs[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
		context = eglCreateContext(display, config, godot_egl.context, ctx_attrs);
		if (context == EGL_NO_CONTEXT) {
			fail("eglCreateContext failed: " + std::to_string(eglGetError()));
			return false;
		}
		const EGLint surf_attrs[] = { EGL_NONE };
		egl_surface = eglCreateWindowSurface(display, config, window, surf_attrs);
		if (egl_surface == EGL_NO_SURFACE) {
			fail("eglCreateWindowSurface failed: " + std::to_string(eglGetError()));
			return false;
		}
		if (!eglMakeCurrent(display, egl_surface, egl_surface, context)) {
			fail("eglMakeCurrent failed: " + std::to_string(eglGetError()));
			godot_egl.restore();
			return false;
		}
		std::string log;
		GLuint vs = compile_shader(GL_VERTEX_SHADER, kVertexShader, log);
		GLuint fs = vs ? compile_shader(GL_FRAGMENT_SHADER, kFragmentShader, log) : 0;
		if (vs && fs) {
			program = glCreateProgram();
			glAttachShader(program, vs);
			glAttachShader(program, fs);
			glLinkProgram(program);
			GLint ok = 0;
			glGetProgramiv(program, GL_LINK_STATUS, &ok);
			if (!ok) {
				char buf[1024] = {};
				glGetProgramInfoLog(program, sizeof(buf) - 1, nullptr, buf);
				log = buf;
				glDeleteProgram(program);
				program = 0;
			}
		}
		if (vs) glDeleteShader(vs);
		if (fs) glDeleteShader(fs);
		if (program) {
			loc_tex = glGetUniformLocation(program, "u_tex");
			loc_rotate = glGetUniformLocation(program, "u_rotate");
			loc_out = glGetUniformLocation(program, "u_out");
			glGenVertexArrays(1, &vao);
			// A sampler object keeps Godot's own texture parameters untouched, and NEAREST without
			// mipmaps keeps the texture complete whatever filter Godot last set on it.
			glGenSamplers(1, &sampler);
			glSamplerParameteri(sampler, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
			glSamplerParameteri(sampler, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
			glSamplerParameteri(sampler, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
			glSamplerParameteri(sampler, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
		}
		godot_egl.restore();
		if (!program) {
			fail("blit shader failed: " + log);
			return false;
		}
		return true;
	}

	void release_egl() {
		if (display == EGL_NO_DISPLAY) {
			return;
		}
		if (context != EGL_NO_CONTEXT && (program || vao || sampler)) {
			const SavedEgl godot_egl = SavedEgl::current();
			EGLSurface s = egl_surface != EGL_NO_SURFACE ? egl_surface : EGL_NO_SURFACE;
			if (eglMakeCurrent(display, s, s, context)) {
				if (program) glDeleteProgram(program);
				if (vao) glDeleteVertexArrays(1, &vao);
				if (sampler) glDeleteSamplers(1, &sampler);
			}
			godot_egl.restore();
		}
		program = vao = sampler = 0;
		if (egl_surface != EGL_NO_SURFACE) eglDestroySurface(display, egl_surface);
		if (context != EGL_NO_CONTEXT) eglDestroyContext(display, context);
		egl_surface = EGL_NO_SURFACE;
		context = EGL_NO_CONTEXT;
		display = EGL_NO_DISPLAY;
	}

	void release_codec() {
		if (codec) {
			AMediaCodec_delete(codec);
			codec = nullptr;
		}
		if (window) {
			ANativeWindow_release(window);
			window = nullptr;
		}
	}

	void release_audio() {
		if (acodec) {
			AMediaCodec_stop(acodec);
			AMediaCodec_delete(acodec);
			acodec = nullptr;
		}
	}

	void release() {
		release_egl();
		if (codec) {
			AMediaCodec_stop(codec);
		}
		release_codec();
		release_audio();
		pending.clear();
		if (muxer) {
			if (muxer_started) AMediaMuxer_stop(muxer);
			AMediaMuxer_delete(muxer);
			muxer = nullptr;
		}
		muxer_started = false;
		if (fd >= 0) {
			close(fd);
			fd = -1;
		}
		active = false;
	}

	void read_codec_details() {
		const MediaApi& api = media_api();
		codec_name.clear();
		if (api.get_name && api.release_name) {
			char* name = nullptr;
			if (api.get_name(codec, &name) == AMEDIA_OK && name) {
				codec_name = name;
				api.release_name(codec, name);
			}
		}
		stride = enc_w;
		slice_height = enc_h;
		if (!surface && api.get_input_format) {
			if (AMediaFormat* in = api.get_input_format(codec)) {
				int32_t v = 0;
				if (AMediaFormat_getInt32(in, "stride", &v) && v >= enc_w) stride = v;
				if (AMediaFormat_getInt32(in, "slice-height", &v) && v >= enc_h) slice_height = v;
				AMediaFormat_delete(in);
			}
		}
	}

	bool begin(const std::string& path, int mode) {
		release();
		error.clear();
		frames = samples = bytes = push_us = drain_us = finish_us = 0;
		track = -1;
		got_eos = false;
		atrack = -1;
		aeos = false;
		afed = asamples = abytes = 0;
		aenc_delay = -1;
		audio_error.clear();
		if (width <= 0 || height <= 0 || (width & 1) || (height & 1)) {
			fail("width and height must be positive and even");
			return false;
		}
		fd = open(path.c_str(), O_CREAT | O_TRUNC | O_RDWR | O_CLOEXEC, 0644);
		if (fd < 0) {
			fail("cannot open " + path);
			return false;
		}
		muxer = AMediaMuxer_new(fd, AMEDIAMUXER_OUTPUT_FORMAT_MPEG_4);
		if (!muxer) {
			fail("AMediaMuxer_new failed");
			release();
			return false;
		}

		const MediaApi& api = media_api();
		const bool surface_possible = api.create_input_surface && api.signal_end_of_input_stream &&
				eglGetCurrentContext() != EGL_NO_CONTEXT;
		bool ok = false;
		if (mode != INPUT_BUFFER && surface_possible) {
			ok = open_codec(true) && setup_egl();
			if (!ok) {
				release_egl();
				release_codec();
			}
		}
		if (!ok && mode == INPUT_SURFACE) {
			if (error.empty()) fail(surface_possible ? "surface input rejected by the encoder" : "surface input needs Android 8.0+ and a GL context");
			release();
			return false;
		}
		if (!ok) {
			std::string surface_error = error;
			error.clear();
			ok = open_codec(false);
			if (!ok) {
				if (error.empty()) fail("the encoder rejected every format tried");
				if (!surface_error.empty()) error = surface_error + "; " + error;
				release();
				return false;
			}
		}
		read_codec_details();
		if (rotated) {
			AMediaMuxer_setOrientationHint(muxer, 90);
		}
		if (AMediaCodec_start(codec) != AMEDIA_OK) {
			fail("AMediaCodec_start failed");
			release();
			return false;
		}
		if (!pcm.empty()) open_audio();
		active = true;
		UtilityFunctions::print(String("VideoEncoder: ") + String(codec_name.c_str()) + (surface ? " surface" : " buffer") +
				" " + String::num_int64(enc_w) + "x" + String::num_int64(enc_h) + (rotated ? " (rotated)" : "") +
				" profile " + String::num_int64(profile) + " color " + String::num_int64(color_format) +
				(acodec ? " + AAC " + String::num_int64(audio_rate) + " Hz" : String(audio_error.empty() ? "" : " (no audio: ") +
						String(audio_error.c_str()) + (audio_error.empty() ? "" : ")")));
		return true;
	}

	// Audio failures never stop the export: the video is still written, without sound.
	void audio_failed(const std::string& msg) {
		audio_error = msg;
		UtilityFunctions::push_warning(String("VideoEncoder audio: ") + String(msg.c_str()));
		release_audio();
		atrack = -1;
		std::vector<Pending> keep;
		for (Pending& p : pending) {
			if (!p.audio) keep.push_back(std::move(p));
		}
		pending.swap(keep);
	}

	void open_audio() {
		AMediaCodec* c = AMediaCodec_createEncoderByType(kAudioMime);
		if (!c) {
			audio_failed("no AAC encoder on this device");
			return;
		}
		AMediaFormat* f = AMediaFormat_new();
		AMediaFormat_setString(f, "mime", kAudioMime);
		AMediaFormat_setInt32(f, "sample-rate", audio_rate);
		AMediaFormat_setInt32(f, "channel-count", audio_channels);
		AMediaFormat_setInt32(f, "bitrate", audio_bitrate);
		AMediaFormat_setInt32(f, "aac-profile", kAacProfileLC);
		AMediaFormat_setInt32(f, "max-input-size", kAudioChunkFrames * audio_channels * 2 * 2);
		const media_status_t st = AMediaCodec_configure(c, f, nullptr, nullptr, AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
		AMediaFormat_delete(f);
		if (st != AMEDIA_OK || AMediaCodec_start(c) != AMEDIA_OK) {
			AMediaCodec_delete(c);
			audio_failed("the AAC encoder rejected 48 kHz stereo");
			return;
		}
		acodec = c;
	}

	int64_t audio_total() const { return static_cast<int64_t>(pcm.size()) / audio_channels; }

	// Starts the muxer once every track has its format, then writes what was held back.
	bool maybe_start_muxer() {
		if (muxer_started || track < 0 || (acodec && atrack < 0)) return true;
		if (AMediaMuxer_start(muxer) != AMEDIA_OK) {
			fail("muxer rejected the encoders' output formats");
			return false;
		}
		muxer_started = true;
		for (Pending& p : pending) {
			AMediaMuxer_writeSampleData(muxer, p.audio ? atrack : track, p.data.data(), &p.info);
		}
		pending.clear();
		pending.shrink_to_fit();
		return true;
	}

	void write_packet(bool audio, const uint8_t* buf, const AMediaCodecBufferInfo& info) {
		if (muxer_started) {
			AMediaMuxer_writeSampleData(muxer, audio ? atrack : track, buf, &info);
			return;
		}
		Pending p;
		p.audio = audio;
		p.data.assign(buf + info.offset, buf + info.offset + info.size);
		p.info = info;
		p.info.offset = 0;
		pending.push_back(std::move(p));
		// The audio encoder never announced its format: give up on audio rather than hold the video.
		if (pending.size() > kMaxPendingPackets && acodec && atrack < 0 && track >= 0) {
			audio_failed("the AAC encoder produced no output format");
			maybe_start_muxer();
		}
	}

	bool drain_audio(bool until_eos) {
		if (!acodec) return true;
		const int64_t t0 = now_us();
		while (acodec && !aeos) {
			AMediaCodecBufferInfo info = {};
			const ssize_t idx = AMediaCodec_dequeueOutputBuffer(acodec, &info, until_eos ? 10000 : 0);
			if (idx >= 0) {
				if ((info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG) == 0 && info.size > 0) {
					size_t cap = 0;
					uint8_t* buf = AMediaCodec_getOutputBuffer(acodec, idx, &cap);
					if (buf) {
						write_packet(true, buf, info);
						abytes += info.size;
						++asamples;
					}
				}
				if (acodec) AMediaCodec_releaseOutputBuffer(acodec, idx, false);
				if (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) aeos = true;
			} else if (idx == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
				AMediaFormat* f = AMediaCodec_getOutputFormat(acodec);
				int32_t d = 0;
				if (AMediaFormat_getInt32(f, "encoder-delay", &d)) aenc_delay = d;
				if (!muxer_started) atrack = AMediaMuxer_addTrack(muxer, f);
				AMediaFormat_delete(f);
				if (atrack < 0) {
					audio_failed("muxer rejected the AAC format");
					return maybe_start_muxer();
				}
				if (!maybe_start_muxer()) return false;
			} else if (idx == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) {
				continue;
			} else {
				if (!until_eos) break;
				if (now_us() - t0 > kDrainTimeoutUs) {
					audio_failed("timed out waiting for the AAC encoder to finish");
					return maybe_start_muxer();
				}
			}
		}
		return true;
	}

	// Queues PCM up to frame `until` (exclusive). Non-blocking unless `block`.
	bool feed_audio(int64_t until, bool block) {
		until = std::min(until, audio_total());
		const int64_t t0 = now_us();
		while (acodec && afed < until) {
			const ssize_t idx = AMediaCodec_dequeueInputBuffer(acodec, block ? 2000 : 0);
			if (idx < 0) {
				if (!drain_audio(false)) return false;
				if (!block) break;
				if (now_us() - t0 > kDrainTimeoutUs) {
					audio_failed("timed out waiting for an AAC input buffer");
					return maybe_start_muxer();
				}
				continue;
			}
			size_t cap = 0;
			uint8_t* buf = AMediaCodec_getInputBuffer(acodec, idx, &cap);
			const int64_t frame_bytes = audio_channels * 2;
			const int64_t n = std::min<int64_t>({ until - afed, kAudioChunkFrames, static_cast<int64_t>(cap) / frame_bytes });
			if (!buf || n <= 0) {
				AMediaCodec_queueInputBuffer(acodec, idx, 0, 0, 0, 0);
				audio_failed("AAC input buffer too small");
				return maybe_start_muxer();
			}
			std::memcpy(buf, pcm.data() + afed * audio_channels, static_cast<size_t>(n * frame_bytes));
			const uint64_t pts = static_cast<uint64_t>(afed * 1000000LL / audio_rate);
			AMediaCodec_queueInputBuffer(acodec, idx, 0, static_cast<size_t>(n * frame_bytes), pts, 0);
			afed += n;
			if (!drain_audio(false)) return false;
		}
		return drain_audio(false);
	}

	// Keeps the audio a little ahead of the last video frame so both tracks interleave in the file.
	bool feed_audio_for_frame(int64_t frame_index) {
		if (!acodec) return true;
		const int64_t until = (frame_index + 1) * audio_rate / fps + audio_rate / 10;
		return feed_audio(until, false);
	}

	bool finish_audio(int64_t video_frames) {
		if (!acodec) return true;
		const int64_t until = std::min(audio_total(), video_frames * audio_rate / fps);
		if (!feed_audio(until, true)) return false;
		if (!acodec) return true;
		const int64_t t0 = now_us();
		ssize_t idx = -1;
		while (acodec && (idx = AMediaCodec_dequeueInputBuffer(acodec, 2000)) < 0) {
			if (!drain_audio(false)) return false;
			if (now_us() - t0 > kDrainTimeoutUs) {
				audio_failed("timed out signalling the end of the audio");
				return maybe_start_muxer();
			}
		}
		if (!acodec) return true;
		AMediaCodec_queueInputBuffer(acodec, idx, 0, 0, static_cast<uint64_t>(afed * 1000000LL / audio_rate),
				AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
		return true;
	}

	// Moves finished packets from the encoder to the muxer. Non-blocking unless waiting for EOS.
	bool drain(bool until_eos) {
		const int64_t t0 = now_us();
		while (true) {
			AMediaCodecBufferInfo info = {};
			const ssize_t idx = AMediaCodec_dequeueOutputBuffer(codec, &info, until_eos ? 10000 : 0);
			if (idx >= 0) {
				if ((info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG) == 0 && info.size > 0) {
					if (track < 0) {
						fail("encoder produced data before its output format");
						AMediaCodec_releaseOutputBuffer(codec, idx, false);
						return false;
					}
					size_t cap = 0;
					uint8_t* buf = AMediaCodec_getOutputBuffer(codec, idx, &cap);
					if (buf) {
						write_packet(false, buf, info);
						bytes += info.size;
						++samples;
					}
				}
				AMediaCodec_releaseOutputBuffer(codec, idx, false);
				if (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) {
					got_eos = true;
					break;
				}
			} else if (idx == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
				AMediaFormat* f = AMediaCodec_getOutputFormat(codec);
				track = muxer_started ? -1 : AMediaMuxer_addTrack(muxer, f);
				AMediaFormat_delete(f);
				if (track < 0) {
					fail("muxer rejected the encoder's output format");
					return false;
				}
				// The AAC encoder only announces its format after its first input.
				if (acodec && atrack < 0 && !feed_audio(audio_rate / 10, false)) return false;
				if (!maybe_start_muxer()) return false;
			} else if (idx == AMEDIACODEC_INFO_OUTPUT_BUFFERS_CHANGED) {
				continue;
			} else {
				if (!until_eos) break;
				if (now_us() - t0 > kDrainTimeoutUs) {
					fail("timed out waiting for the encoder to finish");
					return false;
				}
			}
		}
		drain_us += now_us() - t0;
		return true;
	}

	bool push_texture(GLuint tex, int64_t frame_index) {
		const SavedEgl godot_egl = SavedEgl::current();
		// Godot's commands for this frame must reach the GPU before our context samples the texture.
		GLsync fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
		glFlush();
		if (!eglMakeCurrent(display, egl_surface, egl_surface, context)) {
			if (fence) glDeleteSync(fence);
			fail("eglMakeCurrent failed: " + std::to_string(eglGetError()));
			return false;
		}
		if (fence) {
			glWaitSync(fence, 0, GL_TIMEOUT_IGNORED);
			glDeleteSync(fence);
		}
		glViewport(0, 0, enc_w, enc_h);
		glUseProgram(program);
		glBindVertexArray(vao);
		glActiveTexture(GL_TEXTURE0);
		glBindTexture(GL_TEXTURE_2D, tex);
		glBindSampler(0, sampler);
		glUniform1i(loc_tex, 0);
		glUniform1i(loc_rotate, rotated ? 1 : 0);
		glUniform2i(loc_out, enc_w, enc_h);
		glDrawArrays(GL_TRIANGLES, 0, 3);
		glBindTexture(GL_TEXTURE_2D, 0);
		presentation_time(display, egl_surface, frame_index * 1000000000LL / fps);
		const bool swapped = eglSwapBuffers(display, egl_surface);
		const EGLint swap_err = swapped ? EGL_SUCCESS : eglGetError();
		godot_egl.restore();
		if (!swapped) {
			fail("eglSwapBuffers failed: " + std::to_string(swap_err));
			return false;
		}
		return drain(false) && feed_audio_for_frame(frame_index);
	}

	bool push_image(const uint8_t* data, int bpp, int64_t frame_index) {
		size_t need = arena_video::yuv420_size(stride, slice_height);
		const int64_t t0 = now_us();
		ssize_t idx = -1;
		while ((idx = AMediaCodec_dequeueInputBuffer(codec, 2000)) < 0) {
			if (!drain(false)) return false;
			if (now_us() - t0 > kDrainTimeoutUs) {
				fail("timed out waiting for an encoder input buffer");
				return false;
			}
		}
		size_t cap = 0;
		uint8_t* buf = AMediaCodec_getInputBuffer(codec, idx, &cap);
		if (buf && cap < need && arena_video::yuv420_size(enc_w, enc_h) <= cap) {
			stride = enc_w;
			slice_height = enc_h;
			need = arena_video::yuv420_size(stride, slice_height);
		}
		if (!buf || cap < need) {
			fail("encoder input buffer too small (" + std::to_string(cap) + " < " + std::to_string(need) + ")");
			AMediaCodec_queueInputBuffer(codec, idx, 0, 0, 0, 0);
			return false;
		}
		arena_video::rgb_to_yuv420(data, bpp, width, height, rotated, color_format == kColorFormatYUV420SemiPlanar, buf,
				stride, slice_height);
		const uint64_t pts_us = static_cast<uint64_t>(frame_index * 1000000LL / fps);
		if (AMediaCodec_queueInputBuffer(codec, idx, 0, need, pts_us, 0) != AMEDIA_OK) {
			fail("queueInputBuffer failed");
			return false;
		}
		return drain(false) && feed_audio_for_frame(frame_index);
	}

	bool finish() {
		const int64_t t0 = now_us();
		bool ok = true;
		if (surface) {
			ok = media_api().signal_end_of_input_stream(codec) == AMEDIA_OK;
		} else {
			ssize_t idx = -1;
			while (ok && (idx = AMediaCodec_dequeueInputBuffer(codec, 2000)) < 0) {
				ok = drain(false) && now_us() - t0 < kDrainTimeoutUs;
			}
			if (ok) {
				AMediaCodec_queueInputBuffer(codec, idx, 0, 0, static_cast<uint64_t>(frames * 1000000LL / fps),
						AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM);
			}
		}
		if (!ok && error.empty()) fail("could not signal end of stream");
		if (ok) ok = finish_audio(frames);
		if (ok) ok = drain(true);
		if (ok) ok = drain_audio(true);
		if (ok && !muxer_started) {
			fail("the muxer never started");
			ok = false;
		}
		if (ok && samples == 0) {
			fail("no frames were encoded");
			ok = false;
		}
		release();
		finish_us = now_us() - t0;
		return ok;
	}
};

#else // !__ANDROID__

struct VideoEncoder::Impl {
	int width = 0, height = 0, fps = 60, bitrate = 0;
	bool active = false, surface = false, rotated = false;
	int enc_w = 0, enc_h = 0, color_format = 0, profile = 0, stride = 0, slice_height = 0;
	std::string codec_name, error;
	int64_t frames = 0, samples = 0, bytes = 0, push_us = 0, drain_us = 0, finish_us = 0;
	std::vector<int16_t> pcm;
	int audio_rate = 48000, audio_channels = 2, audio_bitrate = 192000;
	void* acodec = nullptr;
	int64_t asamples = 0, abytes = 0;
	int32_t aenc_delay = -1;
	std::string audio_error;

	bool begin(const std::string&, int) {
		error = "the native encoder is only available on Android";
		return false;
	}
	bool push_texture(unsigned int, int64_t) { return false; }
	bool push_image(const uint8_t*, int, int64_t) { return false; }
	bool finish() { return false; }
};

#endif // __ANDROID__

VideoEncoder::VideoEncoder() : impl_(std::make_unique<Impl>()) {}
VideoEncoder::~VideoEncoder() = default;

bool VideoEncoder::is_supported() const {
#ifdef __ANDROID__
	return true;
#else
	return false;
#endif
}

bool VideoEncoder::begin(const String& path, int width, int height, int fps, int bitrate, int input_mode) {
	impl_->width = width;
	impl_->height = height;
	impl_->fps = fps > 0 ? fps : 60;
	impl_->bitrate = bitrate > 0 ? bitrate : 12'000'000;
	return impl_->begin(std::string(path.utf8().get_data()), input_mode);
}

bool VideoEncoder::set_audio(const PackedByteArray& pcm, int sample_rate, int channels, int bitrate) {
	if (impl_->active) {
		impl_->error = "set_audio must be called before begin";
		return false;
	}
	if (channels < 1 || channels > 2 || sample_rate <= 0 || (pcm.size() % (2 * channels)) != 0) {
		impl_->error = "audio must be 16-bit PCM, mono or stereo";
		return false;
	}
	impl_->pcm.resize(static_cast<size_t>(pcm.size() / 2));
	if (!impl_->pcm.empty()) std::memcpy(impl_->pcm.data(), pcm.ptr(), impl_->pcm.size() * 2);
	impl_->audio_rate = sample_rate;
	impl_->audio_channels = channels;
	impl_->audio_bitrate = bitrate > 0 ? bitrate : 192000;
	return true;
}

void VideoEncoder::clear_audio() {
	impl_->pcm.clear();
	impl_->pcm.shrink_to_fit();
}

bool VideoEncoder::push_texture(int64_t gl_texture, int64_t frame_index) {
	if (!impl_->active || !impl_->surface) {
		impl_->error = impl_->active ? "push_texture needs surface input" : "encoder is not running";
		return false;
	}
	const int64_t t0 = now_us();
	const bool ok = impl_->push_texture(static_cast<unsigned int>(gl_texture), frame_index);
	impl_->push_us += now_us() - t0;
	if (ok) ++impl_->frames;
	return ok;
}

bool VideoEncoder::push_image(const Ref<Image>& image, int64_t frame_index) {
	if (!impl_->active || impl_->surface) {
		impl_->error = impl_->active ? "push_image needs buffer input" : "encoder is not running";
		return false;
	}
	if (image.is_null() || image->get_width() != impl_->width || image->get_height() != impl_->height) {
		impl_->error = "image size does not match the encoder";
		return false;
	}
	int bpp = 0;
	if (image->get_format() == Image::FORMAT_RGBA8) {
		bpp = 4;
	} else if (image->get_format() == Image::FORMAT_RGB8) {
		bpp = 3;
	} else {
		impl_->error = "image must be RGBA8 or RGB8";
		return false;
	}
	const int64_t t0 = now_us();
	const PackedByteArray data = image->get_data();
	const bool ok = impl_->push_image(data.ptr(), bpp, frame_index);
	impl_->push_us += now_us() - t0;
	if (ok) ++impl_->frames;
	return ok;
}

Dictionary VideoEncoder::finish() {
	Dictionary info = get_info();
	const bool ok = impl_->active && impl_->finish();
	info["ok"] = ok;
	info["error"] = String(impl_->error.c_str());
	info["samples"] = impl_->samples;
	info["bytes"] = impl_->bytes;
	info["finish_ms"] = impl_->finish_us / 1000.0;
	info["audio_samples"] = impl_->asamples;
	info["audio_bytes"] = impl_->abytes;
	info["audio_encoder_delay"] = impl_->aenc_delay;
	info["audio_error"] = String(impl_->audio_error.c_str());
	return info;
}

bool VideoEncoder::is_active() const { return impl_->active; }
bool VideoEncoder::uses_surface() const { return impl_->active && impl_->surface; }
String VideoEncoder::get_last_error() const { return String(impl_->error.c_str()); }

Dictionary VideoEncoder::get_info() const {
	Dictionary d;
	d["codec"] = String(impl_->codec_name.c_str());
	d["input"] = impl_->surface ? "surface" : "buffer";
	d["width"] = impl_->enc_w;
	d["height"] = impl_->enc_h;
	d["rotated"] = impl_->rotated;
	d["fps"] = impl_->fps;
	d["bitrate"] = impl_->bitrate;
	d["profile"] = impl_->profile;
	d["color_format"] = impl_->color_format;
	d["stride"] = impl_->stride;
	d["slice_height"] = impl_->slice_height;
	d["frames"] = impl_->frames;
	d["samples"] = impl_->samples;
	d["bytes"] = impl_->bytes;
	d["push_ms"] = impl_->push_us / 1000.0;
	d["drain_ms"] = impl_->drain_us / 1000.0;
	d["audio"] = impl_->acodec != nullptr || impl_->asamples > 0;
	d["audio_rate"] = impl_->audio_rate;
	d["audio_channels"] = impl_->audio_channels;
	d["audio_bitrate"] = impl_->audio_bitrate;
	return d;
}

void VideoEncoder::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_supported"), &VideoEncoder::is_supported);
	ClassDB::bind_method(D_METHOD("begin", "path", "width", "height", "fps", "bitrate", "input_mode"), &VideoEncoder::begin,
			DEFVAL(60), DEFVAL(12000000), DEFVAL(0));
	ClassDB::bind_method(D_METHOD("set_audio", "pcm", "sample_rate", "channels", "bitrate"), &VideoEncoder::set_audio,
			DEFVAL(48000), DEFVAL(2), DEFVAL(192000));
	ClassDB::bind_method(D_METHOD("clear_audio"), &VideoEncoder::clear_audio);
	ClassDB::bind_method(D_METHOD("push_texture", "gl_texture", "frame_index"), &VideoEncoder::push_texture);
	ClassDB::bind_method(D_METHOD("push_image", "image", "frame_index"), &VideoEncoder::push_image);
	ClassDB::bind_method(D_METHOD("finish"), &VideoEncoder::finish);
	ClassDB::bind_method(D_METHOD("is_active"), &VideoEncoder::is_active);
	ClassDB::bind_method(D_METHOD("uses_surface"), &VideoEncoder::uses_surface);
	ClassDB::bind_method(D_METHOD("get_last_error"), &VideoEncoder::get_last_error);
	ClassDB::bind_method(D_METHOD("get_info"), &VideoEncoder::get_info);
	BIND_CONSTANT(INPUT_AUTO);
	BIND_CONSTANT(INPUT_SURFACE);
	BIND_CONSTANT(INPUT_BUFFER);
}
