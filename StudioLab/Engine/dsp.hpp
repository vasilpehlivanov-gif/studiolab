// STUDIOLAB audio core: shared DSP building blocks. No allocation after prepare().
#pragma once
#include <algorithm>
#include <atomic>
#include <cmath>
#include <complex>
#include <cstdint>
#include <cstring>
#include <memory>
#include <vector>
namespace sl {
constexpr double PI = 3.14159265358979323846;
constexpr int CHUNK = 128;                       // largest block a processor ever sees
inline float db2g(float d) { return std::pow(10.f, d * .05f); }
inline float g2db(float g) { return 20.f * std::log10(std::max(g, 1e-9f)); }
template <class T> inline T clampv(T v, T a, T b) { return v < a ? a : v > b ? b : v; }
inline float lerp(float a, float b, float t) { return a + (b - a) * t; }
inline double m2f(double m, double ref = 440) { return ref * std::pow(2., (m - 69) / 12); }
inline double f2m(double f, double ref = 440) { return 69 + 12 * std::log2(f / ref); }

struct Rng { uint32_t s = 0x9E3779B9u; uint32_t u() { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return s; }
  float uni() { return (u() >> 8) * (1.f / 16777216.f); } float bi() { return uni() * 2 - 1; } };

struct Biquad { double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, z1[2] = {}, z2[2] = {};
  void clear() { z1[0] = z1[1] = z2[0] = z2[1] = 0; }
  inline float run(int c, float x) { double y = b0 * x + z1[c]; z1[c] = b1 * x - a1 * y + z2[c] + 1e-20; z2[c] = b2 * x - a2 * y; return (float)y; }
  void set(double B0, double B1, double B2, double A0, double A1, double A2) { b0 = B0 / A0; b1 = B1 / A0; b2 = B2 / A0; a1 = A1 / A0; a2 = A2 / A0; }
  enum T { LP, HP, BP, NOTCH, PEAK, LS, HS, AP };
  void design(int t, double sr, double f, double q, double g = 0) {
    f = clampv(f, 5., sr * .49); q = std::max(q, .05);
    double w = 2 * PI * f / sr, c = cos(w), s = sin(w), al = s / (2 * q), A = pow(10, g / 40), r = 2 * sqrt(A) * al;
    switch (t) {
      case LP: set((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + al, -2 * c, 1 - al); break;
      case HP: set((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + al, -2 * c, 1 - al); break;
      case BP: set(al, 0, -al, 1 + al, -2 * c, 1 - al); break;
      case NOTCH: set(1, -2 * c, 1, 1 + al, -2 * c, 1 - al); break;
      case PEAK: set(1 + al * A, -2 * c, 1 - al * A, 1 + al / A, -2 * c, 1 - al / A); break;
      case LS: set(A * ((A + 1) - (A - 1) * c + r), 2 * A * ((A - 1) - (A + 1) * c), A * ((A + 1) - (A - 1) * c - r), (A + 1) + (A - 1) * c + r, -2 * ((A - 1) + (A + 1) * c), (A + 1) + (A - 1) * c - r); break;
      case HS: set(A * ((A + 1) + (A - 1) * c + r), -2 * A * ((A - 1) + (A + 1) * c), A * ((A + 1) + (A - 1) * c - r), (A + 1) - (A - 1) * c + r, 2 * ((A - 1) - (A + 1) * c), (A + 1) - (A - 1) * c - r); break;
      case AP: set(1 - al, -2 * c, 1 + al, 1 + al, -2 * c, 1 - al); break; } }
  double mag(double f, double sr) const { std::complex<double> z = std::polar(1., -2 * PI * f / sr); return std::abs((b0 + b1 * z + b2 * z * z) / (1. + a1 * z + a2 * z * z)); } };

/// Butterworth cascade, 12 to 48 dB/oct, with the last stage's Q lifted for resonance.
struct Slope { Biquad b[4]; int n = 1; void clear() { for (auto& x : b) x.clear(); }
  void design(int t, double sr, double f, int stages, double res = 0) { n = clampv(stages, 1, 4);
    for (int i = 0; i < n; i++) { double q = 1 / (2 * cos(PI * (2 * i + 1) / (4. * n))); if (i == n - 1) q *= 1 + res * 6; b[i].design(t, sr, f, q); } }
  inline float run(int c, float x) { for (int i = 0; i < n; i++) x = b[i].run(c, x); return x; } };

/// Zero-delay state variable filter; safe to sweep every sample.
struct SVF { float g = 0, k = 1, a1 = 1, a2 = 0, a3 = 0, s1[2] = {}, s2[2] = {}, lp = 0, bp = 0, hp = 0;
  void clear() { s1[0] = s1[1] = s2[0] = s2[1] = 0; }
  void set(double sr, float f, float q) { g = (float)tan(PI * clampv((double)f, 8., sr * .47) / sr); k = 1 / std::max(q, .1f); a1 = 1 / (1 + g * (g + k)); a2 = g * a1; a3 = g * a2; }
  inline void run(int c, float x) { float v3 = x - s2[c], v1 = a1 * s1[c] + a2 * v3, v2 = s2[c] + a2 * s1[c] + a3 * v3; s1[c] = 2 * v1 - s1[c] + 1e-20f; s2[c] = 2 * v2 - s2[c]; lp = v2; bp = v1; hp = x - k * v1 - v2; }
  inline float pick(int t) const { return t == 0 ? lp : t == 1 ? hp : t == 2 ? bp * k : lp + hp; } };

struct OnePole { float a = 1, z[2] = {}; void lp(double sr, double f) { a = (float)(1 - exp(-2 * PI * std::min(f, sr * .49) / sr)); } void clear() { z[0] = z[1] = 0; }
  inline float run(int c, float x) { return z[c] += a * (x - z[c]) + 1e-20f; } inline float hi(int c, float x) { return x - run(c, x); } };

/// Linkwitz-Riley 24 dB/oct split. lo + hi is flat (all-pass).
struct LR4 { Biquad l[2], h[2]; void set(double sr, double f) { for (int i = 0; i < 2; i++) { l[i].design(Biquad::LP, sr, f, .70710678); h[i].design(Biquad::HP, sr, f, .70710678); } }
  void clear() { for (int i = 0; i < 2; i++) l[i].clear(), h[i].clear(); }
  inline void run(int c, float x, float& lo, float& hi) { lo = l[1].run(c, l[0].run(c, x)); hi = h[1].run(c, h[0].run(c, x)); } };

struct Env { float a = 0, r = 0, y = 0; static float co(double sr, double ms) { return ms <= 0.001 ? 0.f : (float)exp(-1000. / (ms * sr)); }
  void set(double sr, float at, float re) { a = co(sr, at); r = co(sr, re); }
  inline float run(float x) { float c = x > y ? a : r; return y = x + c * (y - x) + 1e-20f; } };

inline float lfoShape(int t, double ph) { ph -= floor(ph); switch (t) { case 0: return (float)sin(2 * PI * ph); case 1: return (float)(ph < .25 ? 4 * ph : ph < .75 ? 2 - 4 * ph : 4 * ph - 4); case 2: return (float)(2 * ph - 1); case 3: return ph < .5 ? 1.f : -1.f; default: return (float)(1 - 2 * ph); } }

struct Delay { std::vector<float> b; int m = 0, w = 0; void init(int n) { int s = 1; while (s < n + 8) s <<= 1; b.assign(s, 0); m = s - 1; w = 0; } void clear() { std::fill(b.begin(), b.end(), 0.f); }
  inline void push(float x) { b[w = (w + 1) & m] = x; }
  inline float at(int d) const { return b[(w - d) & m]; }
  inline float rd(float d) const { d = clampv(d, 1.f, (float)(m - 3)); int i = (int)d; float f = d - i, y0 = at(i - 1), y1 = at(i), y2 = at(i + 1), y3 = at(i + 2), c1 = .5f * (y2 - y0), c2 = y0 - 2.5f * y1 + 2 * y2 - .5f * y3, c3 = .5f * (y3 - y0) + 1.5f * (y1 - y2); return ((c3 * f + c2) * f + c1) * f + y1; } };

struct FFT { int n = 0; std::vector<std::complex<float>> tw; std::vector<int> rv;
  void init(int N) { n = N; tw.resize(N / 2); rv.resize(N); int lg = 0; while ((1 << lg) < N) lg++; for (int i = 0; i < N / 2; i++) tw[i] = std::polar(1.f, (float)(-2 * PI * i / N)); for (int i = 0; i < N; i++) { int r = 0; for (int j = 0; j < lg; j++) if (i >> j & 1) r |= 1 << (lg - 1 - j); rv[i] = r; } }
  void run(std::complex<float>* x, bool inv = false) const { for (int i = 0; i < n; i++) if (rv[i] > i) std::swap(x[i], x[rv[i]]);
    for (int s = 2; s <= n; s <<= 1) { int h = s / 2, st = n / s; for (int i = 0; i < n; i += s) for (int k = 0; k < h; k++) { auto w = tw[k * st]; float wi = inv ? -w.imag() : w.imag(), wr = w.real(); auto b = x[i + k + h]; float br = b.real() * wr - b.imag() * wi, bi = b.real() * wi + b.imag() * wr; auto a = x[i + k]; x[i + k] = {a.real() + br, a.imag() + bi}; x[i + k + h] = {a.real() - br, a.imag() - bi}; } }
    if (inv) { float k = 1.f / n; for (int i = 0; i < n; i++) x[i] *= k; } } };

/// 4x oversampler, linear phase, exactly 16 samples of latency round trip.
struct OS4 { static constexpr int T = 65, LAT = 16; static const float* taps() { static const std::vector<float> h = [] { std::vector<float> v(T); double s = 0; for (int i = 0; i < T; i++) { double x = i - 32, w = .42 + .5 * cos(PI * x / 33) + .08 * cos(2 * PI * x / 33); v[i] = (float)((x == 0 ? 1. : sin(PI * x / 4.35) / (PI * x / 4.35)) * w); s += v[i]; } for (auto& q : v) q = (float)(q / s); return v; }(); return h.data(); }
  float u[2][32] = {}, d[2][T + 3] = {}; int up_[2] = {}, dp[2] = {}; const float* h = taps(); void clear() { memset(u, 0, sizeof u); memset(d, 0, sizeof d); }
  inline void up(int c, float x, float* y) { int& p = up_[c]; p = (p + 1) & 31; u[c][p] = x; for (int k = 0; k < 4; k++) { float s = 0; for (int i = k, j = 0; i < T; i += 4, j++) s += h[i] * u[c][(p - j) & 31]; y[k] = s * 4; } }
  inline float down(int c, const float* y) { float* b = d[c]; memmove(b, b + 4, sizeof(float) * (T - 1)); for (int k = 0; k < 4; k++) b[T - 1 + k] = y[k]; float s = 0; for (int i = 0; i < T; i++) s += h[i] * b[T - 1 - i]; return s; } };

/// YIN-family fundamental estimator on a 3:1 decimated signal.
struct Yin { double sr = 48000; int D = 3, N = 0, tmax = 0, tmin = 0, W = 0, cnt = 0, hop = 0, dc = 0; std::vector<float> b, x, dd; int w = 0; Slope aa; float acc = 0; double f0 = 0; float clarity = 0, level = 0; bool voiced = false;
  void init(double s, double fmin = 70, double fmax = 1000) { sr = s; D = std::max(1, (int)(s / 15000)); double r = s / D; tmax = (int)(r / fmin) + 2; tmin = std::max(2, (int)(r / fmax)); W = tmax; N = W + tmax + 2; b.assign(N, 0); x.assign(N, 0); dd.assign(tmax + 2, 0); aa.design(Biquad::LP, s, r * .38, 2); hop = (int)(s * .0053); cnt = dc = w = 0; f0 = 0; voiced = false; aa.clear(); }
  bool push(float v) { v = aa.run(0, v); if (++dc >= D) { dc = 0; b[w] = v; if (++w >= N) w = 0; } if (++cnt >= hop) { cnt = 0; calc(); return true; } return false; }
  void calc() { double e = 0; for (int i = 0; i < N; i++) { x[i] = b[(w + i) % N]; e += x[i] * x[i]; } level = (float)sqrt(e / N); if (level < 2e-4f) { voiced = false; clarity = 0; return; }
    double run = 0; int best = -1; dd[0] = 1; float mn = 9; int mi = 0;
    for (int t = 1; t <= tmax; t++) { float s = 0; for (int i = 0; i < W; i++) { float q = x[i] - x[i + t]; s += q * q; } run += s; dd[t] = run > 0 ? (float)(s * t / run) : 1; }
    for (int t = tmin; t < tmax; t++) { if (dd[t] < mn) mn = dd[t], mi = t; if (best < 0 && dd[t] < .14f && dd[t] <= dd[t + 1] && dd[t] <= dd[t - 1]) best = t; }
    if (best < 0) best = mi; clarity = 1 - dd[best]; voiced = dd[best] < .28f; if (!voiced) return;
    float a = dd[std::max(1, best - 1)], c = dd[best + 1], m = dd[best], den = a - 2 * m + c; double t = best + (std::fabs(den) > 1e-9f ? clampv(.5f * (a - c) / den, -.5f, .5f) : 0.f); f0 = sr / D / t; } };

/// Pitch-synchronous overlap-add. Changes pitch and formants independently.
struct Psola { std::vector<float> in, lpv, out, win; int M = 0; int64_t w = 0; double s = 0, a = 0; int Pmax = 0, lat = 0; OnePole l1, l2; bool lastV = false;
  void init(double sr, double fmin) { Pmax = (int)(sr / fmin) + 1; lat = (int)(Pmax * 2.25) + 4; int n = 1; while (n < lat * 3) n <<= 1; M = n - 1; in.assign(n, 0); lpv.assign(n, 0); out.assign(n, 0); win.assign(n, 0); w = n; s = (double)w; a = s; l1.lp(sr, 700); l2.lp(sr, 700); l1.clear(); l2.clear(); un = (int)(sr * .005); }
  int un = 240;
  inline float ip(double p) const { int64_t i = (int64_t)floor(p); float f = (float)(p - i), y0 = in[(i - 1) & M], y1 = in[i & M], y2 = in[(i + 1) & M], y3 = in[(i + 2) & M], c1 = .5f * (y2 - y0), c2 = y0 - 2.5f * y1 + 2 * y2 - .5f * y3, c3 = .5f * (y3 - y0) + 1.5f * (y1 - y2); return ((c3 * f + c2) * f + c1) * f + y1; }
  float push(float x, double period, bool v, double ratio, double fo) { w++; in[w & M] = x; lpv[w & M] = l2.run(0, l1.run(0, x)); out[w & M] = 0; win[w & M] = 0;
    int64_t R = w - lat;
    while (true) { double P = v ? clampv(period, 24., (double)Pmax) : un; if (s > w - P * 1.16 - 3) break;
      double c; if (!v) { c = s; } else { if (!lastV) a = s - P; double k = floor((s - a) / P); c = a + k * P; if (c < s - P * 1.5) c = s;
        int r = std::max(1, (int)(P * .14)); int64_t ci = (int64_t)llround(c), bi = ci; float bv = -9; for (int64_t j = ci - r; j <= ci + r; j++) { float q = lpv[j & M]; if (q > bv) bv = q, bi = j; } c = (double)bi; a = c; }
      lastV = v; double f = v ? fo : 1; int H = (int)(P / std::max(f, 1.)); int64_t s0 = (int64_t)ceil(s - H), s1 = (int64_t)floor(s + H);
      for (int64_t j = std::max(s0, R); j <= s1 && j <= w; j++) { double k = j - s; float wn = .5f + .5f * (float)cos(PI * k / H); int q = j & M; out[q] += wn * ip(c + k * f); win[q] += wn; }
      s += v ? P / clampv(ratio, .25, 4.) : P; }
    int q = R & M; float y = out[q] / std::max(win[q], .35f); return y; } };

/// Click-free polyphonic pitch shifter: two crossfaded delay taps.
struct Shifter { Delay d; double ph = 0; int L = 0; void init(double sr, double ms = 45) { L = (int)(sr * ms / 1000); d.init(L + 16); ph = 0; } void clear() { d.clear(); }
  inline float run(float x, double ratio) { d.push(x); ph += (1 - ratio) / L; ph -= floor(ph); double p2 = ph + .5; if (p2 >= 1) p2 -= 1; float g = (float)(.5 - .5 * cos(2 * PI * ph)); return d.rd((float)(ph * L) + 2) * g + d.rd((float)(p2 * L) + 2) * (1 - g); } };

/// Loudness per ITU-R BS.1770-4 / EBU R128, plus 4x oversampled true peak.
struct Loudness { double sr = 48000; Biquad p, r; double acc = 0; int cnt = 0, hop = 0; double hist[30] = {}; int hi = 0, hn = 0; std::vector<double> blocks; OS4 os; float tp = 0, speak = 0, mom = -120, sht = -120, integ = -120; std::vector<uint32_t> hg; double gsum = 0;
  void init(double s) { sr = s; double f0 = 1681.974450955533, G = 3.999843853973347, Q = .7071752369554196, K = tan(PI * f0 / s), Vh = pow(10, G / 20), Vb = pow(Vh, .4996667741545416), a0 = 1 + K / Q + K * K; p.set(Vh + Vb * K / Q + K * K, 2 * (K * K - Vh), Vh - Vb * K / Q + K * K, a0, 2 * (K * K - 1), 1 - K / Q + K * K);
    f0 = 38.13547087602444; Q = .5003270373238773; K = tan(PI * f0 / s); a0 = 1 + K / Q + K * K; r.set(a0, -2 * a0, a0, a0, 2 * (K * K - 1), 1 - K / Q + K * K); hop = (int)(s / 10); hg.assign(1000, 0); reset(); }
  void reset() { p.clear(); r.clear(); os.clear(); acc = 0; cnt = hi = hn = 0; memset(hist, 0, sizeof hist); tp = speak = 0; mom = sht = integ = -120; std::fill(hg.begin(), hg.end(), 0); }
  static double lk(double e) { return e > 1e-12 ? -.691 + 10 * log10(e) : -120; }
  void push(float L, float R, bool tpk = true) { float x[2] = {L, R}; for (int c = 0; c < 2; c++) { speak = std::max(speak, std::fabs(x[c])); if (tpk) { float y[4]; os.up(c, x[c], y); for (float v : y) tp = std::max(tp, std::fabs(v)); } double k = r.run(c, p.run(c, x[c])); acc += k * k; }
    if (++cnt >= hop) { hist[hi] = acc / hop; hi = (hi + 1) % 30; hn++; acc = 0; cnt = 0; double s4 = 0, s30 = 0; for (int i = 0; i < 30; i++) { double v = hist[(hi - 1 - i + 60) % 30]; if (i < 4) s4 += v; s30 += v; } mom = (float)lk(s4 / 4); sht = (float)lk(s30 / 30); if (hn >= 4) { int b = (int)((mom + 80) * 10); if (b >= 100) hg[std::min(b, 999)]++; gate(); } } }
  void gate() { double s = 0, n = 0; auto en = [](int i) { return pow(10, ((i + .5) / 10. - 80 + .691) / 10); }; for (int i = 100; i < 1000; i++) if (hg[i]) s += hg[i] * en(i), n += hg[i]; if (n == 0) return; double th = lk(s / n) - 10; int t = std::max(100, (int)ceil((th + 80) * 10 - .5)); s = n = 0; for (int i = t; i < 1000; i++) if (hg[i]) s += hg[i] * en(i), n += hg[i]; if (n > 0) integ = (float)lk(s / n); } };
} // namespace sl
