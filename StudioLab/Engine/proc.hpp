// Processor contract: descriptor, parameters, smoothing, latency, metering.
#pragma once
#include "dsp.hpp"
#include <functional>
#include <string>
namespace sl {
struct PD { const char *id, *name; float mn, mx, df; const char* unit = ""; int curve = 0; const char* opts = ""; bool adv = false; };  // curve 1 = logarithmic
enum Flags { RT = 1, ANALYZER = 2, KEYED = 4, INSTR = 8, NONLIN = 16 };
struct Desc { const char *id, *name, *cat, *info; int flags; std::vector<PD> ps; };
struct Ctx { double bpm = 120, beat = 0; bool playing = false; const float *kl = nullptr, *kr = nullptr; };
constexpr int MAXP = 48;
struct Proc {
  const Desc* d = nullptr; double sr = 48000; std::atomic<float> tgt[MAXP]; float v0[MAXP] = {}, v1[MAXP] = {}, ov[MAXP] = {}; bool has[MAXP] = {}; bool fresh = true; std::atomic<bool> byp{false}; float bg = 0; int iMix = -1, iOut = -1, np = 0; Delay dl, dr; std::atomic<float> grv{0}; int lat0 = 0; bool jump[MAXP] = {}; Rng rng;
  virtual ~Proc() {}
  virtual void prepare() {}
  virtual void process(float* L, float* R, int n, const Ctx& c) = 0;
  virtual int latency() { return 0; }
  virtual int vis(float*, int) { return 0; }                   // read by the UI thread
  virtual void service() {}                                    // main thread, after a parameter changed
  virtual void setIR(const float*, int, int) {}
  virtual void note(int, float) {}                             // instruments
  virtual void allOff() {}
  virtual float tail() { return 0; }                           // seconds
  void init(const Desc* D, double s) { d = D; sr = s; np = (int)D->ps.size(); for (int i = 0; i < np; i++) { auto& p = D->ps[i]; tgt[i] = p.df; v0[i] = v1[i] = p.df; jump[i] = *p.opts != 0; std::string k = p.id; if (k == "mix") iMix = i; if (k == "out") iOut = i; } for (int i = np; i < MAXP; i++) tgt[i] = 0; prepare(); lat0 = latency(); dl.init(lat0 + 256); dr.init(lat0 + 256); fresh = true; }
  float p(int i) const { return v1[i]; }
  int e(int i) const { return (int)lrintf(v1[i]); }
  float at(int i, int k, int n) const { return v0[i] + (v1[i] - v0[i]) * (k + 1) / n; }
  bool moved(int a, int b) const { for (int i = a; i <= b; i++) if (v0[i] != v1[i]) return true; return false; }
  double beatHz(int sync, float free, double bpm) const { static const double L[] = {0, 4, 2, 1, .5, .25, .125, 4. / 3, 2. / 3, 1. / 3, 1. / 6, 1.5, .75}; return sync <= 0 ? free : bpm / 60. / L[clampv(sync, 0, 12)]; }
  double beatSec(int sync, float ms, double bpm) const { return sync <= 0 ? ms * .001 : 1 / beatHz(sync, 1, bpm); }
  void run(float* L, float* R, int n, const Ctx& c) {
    float a = 1 - expf(-(float)n / (float)(.012 * sr)); for (int i = 0; i < np; i++) { float t = has[i] ? ov[i] : tgt[i].load(std::memory_order_relaxed); v0[i] = fresh ? t : v1[i]; v1[i] = (fresh || jump[i] || std::fabs(t - v1[i]) < 1e-5f * (1 + std::fabs(t))) ? t : v1[i] + (t - v1[i]) * a; } bool first = fresh; fresh = false; (void)first;
    float DL[CHUNK], DR[CHUNK]; for (int i = 0; i < n; i++) { dl.push(L[i]); dr.push(R[i]); DL[i] = dl.at(lat0); DR[i] = dr.at(lat0); }
    float bt = byp.load(std::memory_order_relaxed) ? 1.f : 0.f, b0 = bg; if (bt > bg) bg = std::min(bt, bg + n / (float)(.01 * sr)); else bg = std::max(bt, bg - n / (float)(.01 * sr));
    if (b0 >= 1 && bg >= 1) { memcpy(L, DL, n * 4); memcpy(R, DR, n * 4); grv = 0; return; }
    process(L, R, n, c); bool bad = false;
    for (int i = 0; i < n; i++) { if (iMix >= 0) { float m = at(iMix, i, n) * .01f; L[i] = DL[i] + (L[i] - DL[i]) * m; R[i] = DR[i] + (R[i] - DR[i]) * m; } }
    if (iOut >= 0) { float g0 = db2g(v0[iOut]), g1 = db2g(v1[iOut]); for (int i = 0; i < n; i++) { float g = g0 + (g1 - g0) * (i + 1) / n; L[i] *= g; R[i] *= g; } }
    for (int i = 0; i < n; i++) { float b = b0 + (bg - b0) * (i + 1) / n; if (b > 0) { L[i] += (DL[i] - L[i]) * b; R[i] += (DR[i] - R[i]) * b; } if (!(std::fabs(L[i]) < 64) || !(std::fabs(R[i]) < 64)) { bad = true; } }
    if (bad) { for (int i = 0; i < n; i++) { L[i] = std::isfinite(L[i]) ? clampv(L[i], -8.f, 8.f) : 0; R[i] = std::isfinite(R[i]) ? clampv(R[i], -8.f, 8.f) : 0; } bool nf = false; for (int i = 0; i < n; i++) nf |= !std::isfinite(DL[i]); if (!nf) resetState(); } }
  virtual void resetState() {}                                 // must not allocate
};
struct Entry { int no; Desc d; std::function<Proc*()> make; };
std::vector<Entry>& registry();
int findPlugin(const char* id);
Proc* makePlugin(int idx, double sr);
struct Adder { Adder(int no, Desc d, std::function<Proc*()> f); };
#define SL_CAT2(a, b) a##b
#define SL_CAT(a, b) SL_CAT2(a, b)
#define ADD static Adder SL_CAT(add_, __COUNTER__)
#define MIX(v) {"mix", "Mix", 0, 100, v, "%"}
#define OUT {"out", "Output", -24, 24, 0, "dB"}
template <class T, class... A> std::function<Proc*()> mk(A... a) { return [=] { return (Proc*)new T(a...); }; }
#define SYNC_OPTS "Free|1 bar|1/2|1/4|1/8|1/16|1/32|1/2T|1/4T|1/8T|1/16T|1/4.|1/8."
} // namespace sl
