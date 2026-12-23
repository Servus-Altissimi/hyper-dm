// Light baker for compiled Source maps: soft direct light, any number of bounces, bumped lightmaps.
// Usage: bake SCENE OUT [ARRAYS]   or, for pictures, bake SCENE OUT LIGHT CAMERAS SKY
// ARRAYS stand in for those of the scene, such as the lights of another style.
// SCENE holds named arrays (see scene.py). Units are those of the lightmap: 1.0 is a texture at its own brightness.
#include <embree4/rtcore.h>

#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <functional>
#include <map>
#include <string>
#include <thread>
#include <vector>

struct V {
	float x = 0, y = 0, z = 0;
};
static V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
static V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
static V operator*(V a, float s) { return {a.x * s, a.y * s, a.z * s}; }
static V operator*(V a, V b) { return {a.x * b.x, a.y * b.y, a.z * b.z}; }
static void operator+=(V &a, V b) { a = a + b; }
static float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
static float len(V a) { return std::sqrt(dot(a, a)); }
static V unit(V a) { float n = len(a); return n > 0 ? a * (1 / n) : a; }
static float peak(V a) { return std::max(a.x, std::max(a.y, a.z)); }

static std::map<std::string, std::vector<char>> arrays;

template <class T> static const T *get(const char *name, size_t *count = nullptr) {
	auto it = arrays.find(name);
	if (it == arrays.end()) {
		fprintf(stderr, "scene has no %s\n", name);
		exit(1);
	}
	if (count)
		*count = it->second.size() / sizeof(T);
	return reinterpret_cast<const T *>(it->second.data());
}

static void load(const char *path) {
	FILE *f = fopen(path, "rb");
	if (!f) {
		fprintf(stderr, "cannot read %s\n", path);
		exit(1);
	}
	char name[16];
	int64_t size;
	while (fread(name, 16, 1, f) == 1 && fread(&size, 8, 1, f) == 1) {
		auto &body = arrays[name];
		body.resize(size);
		if (size && fread(body.data(), size, 1, f) != 1)
			exit(1);
	}
	fclose(f);
}

struct Rng {
	uint64_t s;
	explicit Rng(uint64_t seed) : s(seed * 0x9E3779B97F4A7C15ull + 0x632BE59BD9B4E019ull) { next(); }
	uint32_t next() {
		s ^= s >> 12;
		s ^= s << 25;
		s ^= s >> 27;
		return uint32_t((s * 0x2545F4914F6CDD1Dull) >> 32);
	}
	float f() { return (next() >> 8) * (1.0f / 16777216.0f); }
};

enum { SKY = 1, SOLID = 2, ALPHA = 4, EMIT = 8, SHOWN = 16 };
// The machine has other work to do.
static const unsigned THREADS = 8;
enum { POINT = 0, SPOT = 1, SUN = 2 };

struct Material {
	int flags, tex, w, h;
	float r, g, b, glow;
};
struct Light {
	int type, pad;
	V at, to, color;
	float inner, outer, exponent, c, l, q, size;
};

static const V *tri_v, *rec_pos, *rec_flat, *rec_n, *rec_ds, *rec_dt, *poly_v;
static const int *tri_mat, *tri_base, *tri_w, *tri_idx, *rec_poly, *rec_kind, *poly;
static const float *tri_uv, *tri_luv, *rec_bump;
static const Material *mats;
static const uint8_t *texels;
static const V *sky;
static const Light *lights;
static size_t tris, recs, light_count;
static int sky_side;
static float linear[256];
static RTCScene scene;
// A style's own bake leaves out what glows by itself.
static bool dark;

static V albedo(const Material &m, int tri, float u, float v, float *alpha) {
	if (alpha)
		*alpha = 1;
	if (m.tex < 0)
		return {m.r, m.g, m.b};
	const float *t = tri_uv + tri * 6;
	float s = t[0] * (1 - u - v) + t[2] * u + t[4] * v, r = t[1] * (1 - u - v) + t[3] * u + t[5] * v;
	int x = int((s - std::floor(s)) * m.w), y = int((r - std::floor(r)) * m.h);
	const uint8_t *p = texels + size_t(m.tex) + 4 * (size_t(std::min(y, m.h - 1)) * m.w + std::min(x, m.w - 1));
	if (alpha)
		*alpha = p[3] / 255.0f;
	return {linear[p[0]] * m.r, linear[p[1]] * m.g, linear[p[2]] * m.b};
}

static void filter(const RTCFilterFunctionNArguments *a) {
	const RTCHit *h = reinterpret_cast<const RTCHit *>(a->hit);
	const Material &m = mats[tri_mat[h->primID]];
	if (!(m.flags & ALPHA))
		return;
	float alpha;
	albedo(m, h->primID, h->u, h->v, &alpha);
	if (alpha < 0.5f)
		a->valid[0] = 0;
}

struct Hit {
	int tri = -1;
	float u, v, t;
	bool back;
};

static Hit cast(V from, V dir, float far = 1e9f) {
	RTCRayHit r;
	r.ray.org_x = from.x, r.ray.org_y = from.y, r.ray.org_z = from.z;
	r.ray.dir_x = dir.x, r.ray.dir_y = dir.y, r.ray.dir_z = dir.z;
	r.ray.tnear = 0, r.ray.tfar = far, r.ray.mask = ~0u, r.ray.flags = 0, r.ray.time = 0;
	r.hit.geomID = r.hit.primID = RTC_INVALID_GEOMETRY_ID;
	rtcIntersect1(scene, &r);
	Hit h;
	if (r.hit.geomID == RTC_INVALID_GEOMETRY_ID)
		return h;
	h.tri = r.hit.primID, h.u = r.hit.u, h.v = r.hit.v, h.t = r.ray.tfar;
	h.back = dot({r.hit.Ng_x, r.hit.Ng_y, r.hit.Ng_z}, dir) > 0;
	return h;
}

static V sky_light(V d) {
	float ax = std::fabs(d.x), ay = std::fabs(d.y), az = std::fabs(d.z), m, s, t;
	int face;
	if (ax >= ay && ax >= az)
		face = d.x > 0 ? 0 : 1, m = ax, s = d.y, t = d.z;
	else if (ay >= az)
		face = d.y > 0 ? 2 : 3, m = ay, s = d.x, t = d.z;
	else
		face = d.z > 0 ? 4 : 5, m = az, s = d.x, t = d.y;
	int x = std::min(sky_side - 1, int((s / m * 0.5f + 0.5f) * sky_side)), y = std::min(sky_side - 1, int((t / m * 0.5f + 0.5f) * sky_side));
	return sky[(face * sky_side + y) * sky_side + x];
}

static V lookup(const V *light, const Hit &h) {
	int base = tri_base[h.tri];
	if (base < 0)
		return {};
	float a = 1 - h.u - h.v;
	if (!tri_w[h.tri]) {
		const int *i = tri_idx + h.tri * 3;
		return light[i[0]] * a + light[i[1]] * h.u + light[i[2]] * h.v;
	}
	const float *l = tri_luv + h.tri * 6;
	int w = tri_w[h.tri], rows = tri_idx[h.tri * 3];
	float s = std::min(std::max(l[0] * a + l[2] * h.u + l[4] * h.v, 0.0f), w - 1.0f), t = std::min(std::max(l[1] * a + l[3] * h.u + l[5] * h.v, 0.0f), rows - 1.0f);
	int x = std::min(int(s), std::max(0, w - 2)), y = std::min(int(t), std::max(0, rows - 2));
	float fx = s - x, fy = t - y;
	int right = w > 1 ? 1 : 0, down = rows > 1 ? w : 0;
	const V *p = light + base + y * w + x;
	return (p[0] * (1 - fx) + p[right] * fx) * (1 - fy) + (p[down] * (1 - fx) + p[down + right] * fx) * fy;
}

// Glowing surfaces and what the last pass left on the rest.
static V leaving(const V *light, const Hit &h) {
	const Material &m = mats[tri_mat[h.tri]];
	float alpha;
	V c = albedo(m, h.tri, h.u, h.v, &alpha);
	V out = c * lookup(light, h);
	if (m.flags & EMIT && !dark)
		out += c * ((m.flags & SHOWN ? alpha : 1) * m.glow);
	return out;
}

static V nearest(V p, int id) {
	if (id < 0)
		return p;
	int first = poly[id * 2], n = poly[id * 2 + 1];
	V centre;
	for (int i = 0; i < n; i++)
		centre += poly_v[first + i] * (1.0f / n);
	V a = poly_v[first] - centre, b = poly_v[first + 1] - centre, flat = unit(cross(a, b));
	// Two rounds settle a corner, where the first push leaves the point outside the next side.
	for (int round = 0; round < 2; round++)
		for (int i = 0; i < n; i++) {
			V s = poly_v[first + i], e = poly_v[first + (i + 1) % n], in = unit(cross(flat, e - s));
			if (dot(centre - s, in) < 0)
				in = in * -1;
			float d = dot(p - s, in) - 0.1f;
			if (d < 0)
				p += in * -d;
		}
	return p;
}

static V jitter(size_t i, Rng &r, float width) {
	V p = rec_pos[i];
	if (rec_kind[i] & 2)
		return p;
	p += rec_ds[i] * ((r.f() - 0.5f) * width) + rec_dt[i] * ((r.f() - 0.5f) * width);
	return nearest(p, rec_poly[i]) + rec_flat[i] * 0.25f;
}

static void axes(V n, V &a, V &b) {
	a = unit(std::fabs(n.z) < 0.9f ? cross(n, {0, 0, 1}) : cross(n, {1, 0, 0}));
	b = cross(n, a);
}

static bool buried(V p, V n) {
	Hit h = cast(p, n);
	return h.tri >= 0 && h.back && (mats[tri_mat[h.tri]].flags & SOLID);
}

static float reach(const Light &l, V from, V &dir, float &dist) {
	V d = l.at - from;
	dist = len(d);
	dir = d * (1 / std::max(dist, 0.01f));
	float fall = 1 / std::max(l.c + dist * (l.l + dist * l.q), 1e-6f);
	if (l.type == SPOT) {
		float cone = -dot(dir, l.to);
		if (cone <= l.outer)
			return 0;
		fall *= cone;
		if (cone <= l.inner) {
			float edge = std::min(std::max((cone - l.outer) / std::max(l.inner - l.outer, 1e-4f), 0.0f), 1.0f);
			fall *= l.exponent != 0 && l.exponent != 1 ? std::pow(edge, l.exponent) : edge;
		}
	}
	return fall;
}

// out[0] is the flat light, 1 to 3 the bump directions.
static void spread(size_t i, V dir, V light, V *out) {
	float d = dot(dir, rec_n[i]);
	if (d > 0)
		out[0] += light * d;
	if (rec_kind[i] & 1)
		for (int k = 0; k < 3; k++) {
			const float *b = rec_bump + i * 9 + k * 3;
			float e = dir.x * b[0] + dir.y * b[1] + dir.z * b[2];
			if (e > 0)
				out[k + 1] += light * e;
		}
}

static bool direct(size_t i, int samples, V *out) {
	Rng r(i + 1);
	int good = 0;
	for (int s = 0; s < samples; s++) {
		V p = jitter(i, r, 1.0f);
		if (buried(p, rec_flat[i]))
			continue;
		good++;
		for (size_t k = 0; k < light_count; k++) {
			const Light &l = lights[k];
			V dir;
			float dist, fall;
			if (l.type == SUN) {
				V a, b;
				axes(l.to, a, b);
				float turn = 6.2831853f * r.f(), wide = l.size * std::sqrt(r.f());
				dir = unit(l.to * -1 + a * (std::cos(turn) * wide) + b * (std::sin(turn) * wide));
				if (dot(dir, rec_flat[i]) <= 0)
					continue;
				Hit h = cast(p, dir);
				if (h.tri >= 0 && (mats[tri_mat[h.tri]].flags & SKY))
					spread(i, dir, l.color, out);
				continue;
			}
			fall = reach(l, p, dir, dist);
			if (fall * peak(l.color) < 0.0004f)
				continue;
			V to = l.at;
			if (l.size > 0) {
				V a, b;
				axes(dir, a, b);
				float turn = 6.2831853f * r.f(), wide = std::min(l.size, dist * 0.5f) * std::sqrt(r.f());
				to += a * (std::cos(turn) * wide) + b * (std::sin(turn) * wide);
			}
			V way = to - p;
			float far = len(way);
			way = way * (1 / std::max(far, 0.01f));
			if (dot(way, rec_flat[i]) <= 0)
				continue;
			// The last units are free: lamps sit inside their fixtures.
			Hit h = cast(p, way, std::max(far - 2.0f, 0.0f));
			if (h.tri < 0)
				spread(i, dir, l.color * fall, out);
		}
	}
	for (int k = 0; k < 4; k++)
		out[k] = out[k] * (1.0f / std::max(good, 1));
	return good * 4 >= samples;
}

static bool gather(size_t i, int samples, const V *light, uint64_t seed, V *out) {
	Rng r(i * 7919 + seed);
	V a, b, n = rec_n[i];
	axes(n, a, b);
	int side = std::max(1, int(std::sqrt(float(samples)))), good = 0;
	bool bumped = rec_kind[i] & 1;
	for (int s = 0; s < side * side; s++) {
		float u = (s % side + r.f()) / side, v = (s / side + r.f()) / side;
		float turn = 6.2831853f * u, wide = std::sqrt(v);
		V dir = a * (std::cos(turn) * wide) + b * (std::sin(turn) * wide) + n * std::sqrt(std::max(0.0f, 1 - v));
		Hit h = cast(jitter(i, r, 1.0f), dir);
		const Material *m = h.tri >= 0 ? &mats[tri_mat[h.tri]] : nullptr;
		if (m && h.back && (m->flags & SOLID) && !(m->flags & SKY))
			continue;
		good++;
		V got = !m ? V{} : m->flags & SKY ? sky_light(dir) : leaving(light, h);
		// A tiny bright spot hit by one ray in a thousand would show as a speck.
		got = got * std::min(1.0f, 6 / std::max(peak(got), 1e-6f));
		out[0] += got;
		if (bumped)
			for (int k = 0; k < 3; k++) {
				const float *q = rec_bump + i * 9 + k * 3;
				// The rays are dense where the flat normal looks, so each is weighed by the bump direction over the flat one.
				float w = std::max(0.0f, dir.x * q[0] + dir.y * q[1] + dir.z * q[2]) / std::max(0.05f, dot(dir, n));
				out[k + 1] += got * w;
			}
	}
	for (int k = 0; k < 4; k++)
		out[k] = out[k] * (1.0f / std::max(good, 1));
	return good * 4 >= side * side;
}

static void each(size_t count, const char *name, const std::function<void(size_t)> &job) {
	std::atomic<size_t> next{0};
	std::vector<std::thread> pool;
	size_t step = 512, marks = 0;
	for (unsigned t = 0; t < THREADS; t++)
		pool.emplace_back([&, t] {
			for (size_t at; (at = next.fetch_add(step)) < count;) {
				for (size_t i = at; i < std::min(count, at + step); i++)
					job(i);
				if (!t && at * 4 / count > marks) {
					marks = at * 4 / count;
					printf("  %s %zu/%zu\n", name, at, count);
					fflush(stdout);
				}
			}
		});
	for (auto &t : pool)
		t.join();
	printf("  %s %zu/%zu\n", name, count, count);
	fflush(stdout);
}

static void save(const char *path, const void *a, size_t an, const void *b = nullptr, size_t bn = 0) {
	FILE *f = fopen(path, "wb");
	fwrite(a, 1, an, f);
	if (b)
		fwrite(b, 1, bn, f);
	fclose(f);
}

struct Camera {
	V at, ahead, right, up;
	int w, h, samples, pad;
};

// Pictures without the game: textures times baked light. Each pixel is colour and distance.
static void view(const char *light_path, const char *out) {
	std::vector<V> light(recs);
	FILE *f = fopen(light_path, "rb");
	if (!f || fread(light.data(), sizeof(V), recs, f) != recs)
		exit(1);
	fclose(f);
	size_t cams;
	const Camera *cam = get<Camera>("cams", &cams);
	std::vector<float> all;
	for (size_t c = 0; c < cams; c++) {
		const Camera &k = cam[c];
		size_t start = all.size();
		all.resize(start + size_t(k.w) * k.h * 4);
		each(size_t(k.w) * k.h, "view", [&](size_t i) {
			Rng r(i + 1);
			V sum;
			float depth = 0;
			for (int s = 0; s < k.samples; s++) {
				float x = (i % k.w + r.f()) / k.w * 2 - 1, y = 1 - (i / k.w + r.f()) / k.h * 2;
				V dir = unit(k.ahead + k.right * x + k.up * y);
				Hit h = cast(k.at, dir);
				bool open = h.tri < 0 || (mats[tri_mat[h.tri]].flags & SKY);
				sum += open ? sky_light(dir) : leaving(light.data(), h);
				depth += open ? 1e5f : h.t;
			}
			float *p = &all[start + i * 4];
			p[0] = sum.x / k.samples, p[1] = sum.y / k.samples, p[2] = sum.z / k.samples, p[3] = depth / k.samples;
		});
	}
	save(out, all.data(), all.size() * 4);
}

int main(int argc, char **argv) {
	if (argc < 3)
		return 1;
	load(argv[1]);
	for (int i = argc > 4 ? 4 : 3; i < argc; i++)
		load(argv[i]);
	dark = arrays.count("dark");
	for (int i = 0; i < 256; i++)
		linear[i] = std::pow(i / 255.0f, 2.2f);
	tri_v = get<V>("tri_v", &tris), tris /= 3;
	tri_mat = get<int>("tri_mat"), tri_base = get<int>("tri_base"), tri_w = get<int>("tri_w"), tri_idx = get<int>("tri_idx");
	tri_uv = get<float>("tri_uv"), tri_luv = get<float>("tri_luv");
	mats = get<Material>("mats"), texels = get<uint8_t>("texels"), lights = get<Light>("lights", &light_count);
	rec_pos = get<V>("rec_pos", &recs), rec_flat = get<V>("rec_flat"), rec_n = get<V>("rec_n"), rec_ds = get<V>("rec_ds"), rec_dt = get<V>("rec_dt");
	rec_poly = get<int>("rec_poly"), rec_kind = get<int>("rec_kind"), rec_bump = get<float>("rec_bump");
	poly = get<int>("poly"), poly_v = get<V>("poly_v");
	size_t texel_count;
	sky = get<V>("sky", &texel_count), sky_side = int(std::sqrt(texel_count / 6.0) + 0.5);
	const int *set = get<int>("set");
	int samples = set[0], shadows = set[1], bounces = set[2];

	RTCDevice device = rtcNewDevice(nullptr);
	scene = rtcNewScene(device);
	rtcSetSceneFlags(scene, RTC_SCENE_FLAG_ROBUST);
	RTCGeometry g = rtcNewGeometry(device, RTC_GEOMETRY_TYPE_TRIANGLE);
	rtcSetSharedGeometryBuffer(g, RTC_BUFFER_TYPE_VERTEX, 0, RTC_FORMAT_FLOAT3, tri_v, 0, 12, tris * 3);
	auto *index = static_cast<unsigned *>(rtcSetNewGeometryBuffer(g, RTC_BUFFER_TYPE_INDEX, 0, RTC_FORMAT_UINT3, 12, tris));
	for (size_t i = 0; i < tris * 3; i++)
		index[i] = unsigned(i);
	rtcSetGeometryIntersectFilterFunction(g, filter);
	rtcCommitGeometry(g);
	rtcAttachGeometry(scene, g);
	rtcCommitScene(scene);
	printf("  %zu triangles, %zu points, %zu lights\n", tris, recs, light_count);
	if (argc > 4) {
		view(argv[3], argv[2]);
		return 0;
	}

	std::vector<V> first(recs * 4), last(recs), now(recs), final(recs * 4);
	std::vector<uint8_t> valid(recs, 1);
	each(recs, "direct", [&](size_t i) {
		if (!(rec_kind[i] & 2))
			valid[i] = direct(i, shadows, &first[i * 4]);
		last[i] = first[i * 4];
	});
	for (int b = 0; b < bounces; b++) {
		each(recs, ("bounce " + std::to_string(b + 1)).c_str(), [&](size_t i) {
			// The cubes light no surface.
			if (rec_kind[i] & 2)
				return;
			V out[4];
			gather(i, 100, last.data(), 101 + b, out);
			now[i] = first[i * 4] + out[0];
		});
		last = now;
	}
	each(recs, "gather", [&](size_t i) {
		V out[4];
		bool good = gather(i, samples, last.data(), 7, out);
		valid[i] = valid[i] && good;
		for (int k = 0; k < 4; k++)
			final[i * 4 + k] = first[i * 4 + k] + out[k];
	});
	save(argv[2], final.data(), final.size() * sizeof(V), valid.data(), recs);
	return 0;
}
