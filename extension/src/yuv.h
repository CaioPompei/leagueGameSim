#pragma once
// RGBA8 -> YUV 4:2:0 conversion for the encoder's byte-buffer input (the fallback path when the
// GPU surface path is unavailable). Pure C++, no Godot or Android dependencies, so it can be
// unit-tested on the desktop.

#include <cstddef>
#include <cstdint>

namespace arena_video {

// Size in bytes of one YUV 4:2:0 frame with the given luma stride and slice height.
inline size_t yuv420_size(int stride, int slice_height) {
	return static_cast<size_t>(stride) * static_cast<size_t>(slice_height) * 3 / 2;
}

// Encoded frame size for a source of sw x sh pixels. When rotated, the frame is stored landscape
// (sh x sw) and the MP4 carries a 90 degree orientation hint so players show it upright.
inline int encoded_width(int sw, int sh, bool rotated) { return rotated ? sh : sw; }
inline int encoded_height(int sw, int sh, bool rotated) { return rotated ? sw : sh; }

// Source pixel shown at encoded pixel (ex, ey). A 90 degree clockwise hint displays the stored
// frame rotated clockwise, so the stored frame is the source rotated counter-clockwise:
// stored(ex, ey) = source(sw - 1 - ey, ex).
inline void source_pixel(int ex, int ey, int sw, bool rotated, int& sx, int& sy) {
	if (rotated) {
		sx = sw - 1 - ey;
		sy = ex;
	} else {
		sx = ex;
		sy = ey;
	}
}

// BT.601 limited range, the default every Android H.264 encoder assumes for buffer input.
inline uint8_t rgb_to_y(int r, int g, int b) { return static_cast<uint8_t>(((66 * r + 129 * g + 25 * b + 128) >> 8) + 16); }
inline uint8_t rgb_to_u(int r, int g, int b) { return static_cast<uint8_t>(((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128); }
inline uint8_t rgb_to_v(int r, int g, int b) { return static_cast<uint8_t>(((112 * r - 94 * g - 18 * b + 128) >> 8) + 128); }

// src: tightly packed sw x sh pixels of bpp bytes (4 = RGBA8, 3 = RGB8), row 0 at the top.
// dst: Y plane (stride x slice_height), then either interleaved UV (NV12) or U then V planes
// (I420, chroma stride = stride / 2). Encoded size must have even width and height.
inline void rgb_to_yuv420(const uint8_t* rgba, int bpp, int sw, int sh, bool rotated, bool nv12, uint8_t* dst, int stride,
		int slice_height) {
	const int ew = encoded_width(sw, sh, rotated);
	const int eh = encoded_height(sw, sh, rotated);
	const size_t src_stride = static_cast<size_t>(sw) * bpp;
	uint8_t* y_plane = dst;
	uint8_t* chroma = dst + static_cast<size_t>(stride) * slice_height;
	const int c_stride = nv12 ? stride : stride / 2;
	uint8_t* u_plane = chroma;
	uint8_t* v_plane = chroma + static_cast<size_t>(c_stride) * (slice_height / 2);

	auto px = [&](int ex, int ey) -> const uint8_t* {
		int sx, sy;
		source_pixel(ex, ey, sw, rotated, sx, sy);
		return rgba + static_cast<size_t>(sy) * src_stride + static_cast<size_t>(sx) * bpp;
	};

	for (int ey = 0; ey < eh; ey += 2) {
		uint8_t* y0 = y_plane + static_cast<size_t>(ey) * stride;
		uint8_t* y1 = y0 + stride;
		const size_t crow = static_cast<size_t>(ey / 2) * c_stride;
		for (int ex = 0; ex < ew; ex += 2) {
			const uint8_t* a = px(ex, ey);
			const uint8_t* b = px(ex + 1, ey);
			const uint8_t* c = px(ex, ey + 1);
			const uint8_t* d = px(ex + 1, ey + 1);
			y0[ex] = rgb_to_y(a[0], a[1], a[2]);
			y0[ex + 1] = rgb_to_y(b[0], b[1], b[2]);
			y1[ex] = rgb_to_y(c[0], c[1], c[2]);
			y1[ex + 1] = rgb_to_y(d[0], d[1], d[2]);
			const int r = (a[0] + b[0] + c[0] + d[0] + 2) >> 2;
			const int g = (a[1] + b[1] + c[1] + d[1] + 2) >> 2;
			const int bl = (a[2] + b[2] + c[2] + d[2] + 2) >> 2;
			if (nv12) {
				chroma[crow + ex] = rgb_to_u(r, g, bl);
				chroma[crow + ex + 1] = rgb_to_v(r, g, bl);
			} else {
				u_plane[crow + ex / 2] = rgb_to_u(r, g, bl);
				v_plane[crow + ex / 2] = rgb_to_v(r, g, bl);
			}
		}
	}
}

} // namespace arena_video
