// Unit test for the RGB -> YUV 4:2:0 conversion used by the encoder's buffer input path.
//   c++ -std=c++17 -O2 -I extension/src extension/tests/yuv_test.cpp -o yuv_test && ./yuv_test

#include "yuv.h"

#include <cstdio>
#include <cstdlib>
#include <vector>

using namespace arena_video;

static int failures = 0;

static void check(bool ok, const char* what, int a, int b) {
	if (!ok) {
		std::printf("FAIL %s: got %d, expected %d\n", what, a, b);
		++failures;
	}
}

int main() {
	// Reference colours (BT.601 limited range).
	check(rgb_to_y(255, 255, 255) == 235, "white Y", rgb_to_y(255, 255, 255), 235);
	check(rgb_to_y(0, 0, 0) == 16, "black Y", rgb_to_y(0, 0, 0), 16);
	check(rgb_to_u(128, 128, 128) == 128, "grey U", rgb_to_u(128, 128, 128), 128);
	check(rgb_to_v(128, 128, 128) == 128, "grey V", rgb_to_v(128, 128, 128), 128);
	check(rgb_to_y(255, 0, 0) == 82, "red Y", rgb_to_y(255, 0, 0), 82);
	check(rgb_to_u(255, 0, 0) == 90, "red U", rgb_to_u(255, 0, 0), 90);
	check(rgb_to_v(255, 0, 0) == 240, "red V", rgb_to_v(255, 0, 0), 240);

	// A 4 x 6 portrait source where each pixel's red channel encodes its position and 2x2 blocks
	// share one colour per block, so chroma is exact.
	const int sw = 4, sh = 6;
	for (int bpp : { 3, 4 }) {
		std::vector<uint8_t> src(sw * sh * bpp, 0);
		for (int y = 0; y < sh; ++y) {
			for (int x = 0; x < sw; ++x) {
				uint8_t* p = &src[(y * sw + x) * bpp];
				p[0] = static_cast<uint8_t>(10 * (y * sw + x));
				p[1] = static_cast<uint8_t>(40 * (y / 2));
				p[2] = static_cast<uint8_t>(60 * (x / 2));
				if (bpp == 4) p[3] = 255;
			}
		}
		for (bool rotated : { false, true }) {
			for (bool nv12 : { true, false }) {
				const int ew = encoded_width(sw, sh, rotated), eh = encoded_height(sw, sh, rotated);
				const int stride = ew + 4, slice = eh + 2; // padding like hardware encoders report
				std::vector<uint8_t> dst(yuv420_size(stride, slice), 0xAA);
				rgb_to_yuv420(src.data(), bpp, sw, sh, rotated, nv12, dst.data(), stride, slice);
				for (int ey = 0; ey < eh; ++ey) {
					for (int ex = 0; ex < ew; ++ex) {
						int sx, sy;
						source_pixel(ex, ey, sw, rotated, sx, sy);
						if (rotated) {
							check(sx == sw - 1 - ey && sy == ex, "rotation mapping", sx, sw - 1 - ey);
						}
						const uint8_t* p = &src[(sy * sw + sx) * bpp];
						const int want = rgb_to_y(p[0], p[1], p[2]);
						check(dst[ey * stride + ex] == want, "Y", dst[ey * stride + ex], want);
					}
					check(dst[ey * stride + ew] == 0xAA, "Y padding untouched", dst[ey * stride + ew], 0xAA);
				}
				// Chroma of block (0, 0) is the average of its four source pixels.
				int r = 0, g = 0, b = 0;
				for (int k = 0; k < 4; ++k) {
					int sx, sy;
					source_pixel(k & 1, k >> 1, sw, rotated, sx, sy);
					const uint8_t* p = &src[(sy * sw + sx) * bpp];
					r += p[0]; g += p[1]; b += p[2];
				}
				r = (r + 2) >> 2; g = (g + 2) >> 2; b = (b + 2) >> 2;
				const uint8_t* chroma = dst.data() + stride * slice;
				const int u = chroma[0];
				const int v = nv12 ? chroma[1] : chroma[(stride / 2) * (slice / 2)];
				check(u == rgb_to_u(r, g, b), "U", u, rgb_to_u(r, g, b));
				check(v == rgb_to_v(r, g, b), "V", v, rgb_to_v(r, g, b));
			}
		}
	}
	if (failures) {
		std::printf("yuv_test: %d failures\n", failures);
	} else {
		std::printf("yuv_test: ok\n");
	}
	return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
