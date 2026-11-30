#pragma once

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

#include <memory>

namespace godot {

// Hardware H.264 encoder that writes an MP4 file, fed one rendered frame at a time.
//
// Android: MediaCodec + MediaMuxer through the NDK. Two input paths:
//   - surface: the encoder's input Surface is wrapped in an EGL window surface on a context shared
//     with Godot's, and push_texture() copies the viewport's GL texture into it on the GPU. No
//     pixels pass through the CPU. Needs Android 8.0 (API 26) and the GL Compatibility renderer.
//   - buffer: push_image() converts an RGBA Image to YUV 4:2:0 on the CPU and queues it. Slower,
//     used when the surface path cannot start.
// Other platforms: is_supported() returns false (the app falls back to ffmpeg on desktop).
//
// Frames must be pushed from the thread that owns Godot's GL context (the main thread on Android).
class VideoEncoder : public RefCounted {
	GDCLASS(VideoEncoder, RefCounted)

public:
	enum InputMode {
		INPUT_AUTO = 0,
		INPUT_SURFACE = 1,
		INPUT_BUFFER = 2,
	};

	VideoEncoder();
	~VideoEncoder() override;

	bool is_supported() const;
	bool begin(const String& path, int width, int height, int fps, int bitrate, int input_mode);
	bool push_texture(int64_t gl_texture, int64_t frame_index);
	bool push_image(const Ref<Image>& image, int64_t frame_index);
	Dictionary finish();
	bool is_active() const;
	bool uses_surface() const;
	String get_last_error() const;
	Dictionary get_info() const;

	struct Impl;

protected:
	static void _bind_methods();

private:
	std::unique_ptr<Impl> impl_;
};

} // namespace godot
