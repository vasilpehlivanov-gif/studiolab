// The mixer graph. The UI builds an immutable Graph and swaps it in at a block boundary; the audio thread never allocates or locks.
#pragma once
#include "proc.hpp"
#include <map>
#include <mutex>
namespace sl {
struct Media { const float* d; int64_t n; int ch; double sr; };
struct Sampler : Proc { static constexpr int PP = 13, NV = 32; struct Pad { std::atomic<Media*> media; std::atomic<float> v[PP]; } pads[16]; struct Vx { bool on = false, rel = false, kill = false; Media* m = nullptr; int pad = 0; float vel = 0, env = 0, kg = 1; double pos = 0, rt = 1, s = 0, e = 0; SVF f; } v[NV]; int ck = 0, keyN = -1; std::atomic<int> hit[16] = {}; Sampler(); void trig(int k, float vel, double semis); void note(int n, float vel) override; void allOff() override; void process(float* L, float* R, int n, const Ctx&) override; };
int makeDrum(int kind, int kit, double sr, float* o, int max);
struct Clip { double start; int64_t off, len; Media* m; float gain; int64_t fi, fo; int curve; int64_t loop; };           // start in beats, the rest in frames
struct Ev { double b; int n; float v; float prob; double end; };
struct Lane { int type; Proc* p; int par; std::vector<std::pair<double, float>> pts; std::vector<int> hold; };         // type 0 gain dB, 1 pan, 2 plugin parameter, 3 mute, 4 send
struct Strip { int id = 0; std::atomic<float> gain{0}, pan{0}, pol{0}; std::atomic<bool> mute{false}, solo{false}, mon{false}; float cg = 0, cl = 1, cr = 1; bool init = false; std::atomic<float> pk[2] = {}, rms{0}, ppk[2] = {}; float ms = 0; Delay in[2]; };
struct Edge { int to; bool pre; std::shared_ptr<std::atomic<float>> lvl; float cur = -1; int dly = 0; std::shared_ptr<Delay> dl, dr; };
struct Node { std::shared_ptr<Strip> s; int kind = 0; bool safe = false; std::vector<std::shared_ptr<Proc>> fx; std::vector<int> key; std::shared_ptr<Proc> ins; std::vector<Clip> clips; std::vector<Ev> on; std::vector<std::pair<double, int>> off; std::vector<Lane> lanes; std::vector<Edge> out; int lat = 0, inLat = 0; float L[CHUNK], R[CHUNK], KL[CHUNK], KR[CHUNK]; };
struct Graph { std::vector<std::unique_ptr<Node>> n; std::vector<int> order; int master = -1; double bpm = 120; int num = 4; bool anySolo = false; int lat = 0; };
struct Cmd { int t; double a; int b, c; float v; };
struct Engine { double sr; std::atomic<Graph*> next{nullptr}; std::atomic<Graph*> cur{nullptr}; std::vector<std::pair<std::unique_ptr<Graph>, int>> own; std::unique_ptr<Graph> build; std::map<int, std::shared_ptr<Strip>> strips; std::map<int, std::shared_ptr<Proc>> insts; std::map<int, std::shared_ptr<std::atomic<float>>> sends; std::map<int, std::unique_ptr<Media>> media; std::map<std::pair<int, int>, std::pair<std::shared_ptr<Delay>, std::shared_ptr<Delay>>> eds; int bus_ = 0; std::mutex mu; std::atomic<uint64_t> epoch{0};
  Cmd q[1024]; std::atomic<unsigned> qh{0}, qt{0}; void post(Cmd c) { unsigned h = qh.load(std::memory_order_relaxed); if (h - qt.load(std::memory_order_acquire) >= 1024) return; q[h & 1023] = c; qh.store(h + 1, std::memory_order_release); }
  // transport, owned by the audio thread
  bool play = false, loop = false, metro = false, rec = false; double beat = 0, ls = 0, le = 0; int64_t count = 0; int cbeats = 0; double cb = 0; std::atomic<double> aBeat{0}; std::atomic<bool> aPlay{false}; std::atomic<int> aCount{0}; std::atomic<float> load{0}, metroLvl{-8}; std::atomic<int> xr{0}; std::atomic<bool> liveSafe{false};
  float ck = 0, ckf = 0; double ckp = 0; Loudness mlu; std::atomic<float> mm[6] = {}; std::atomic<bool> luReset{false};
  // live input and take recording
  std::vector<float> ring; std::atomic<unsigned> rh{0}, rt{0}; double rpos = 0; std::atomic<double> inRate{48000}; std::atomic<int> inMode{0}; std::atomic<float> inGain{0}, inPk[2] = {}; std::vector<float> rr; std::atomic<unsigned> wh{0}, wt{0}; std::atomic<double> recStart{-1}; std::atomic<int> lost{0};
  float IL[CHUNK], IR[CHUNK]; std::vector<float> scope; std::atomic<unsigned> sw{0};
  explicit Engine(double s); ~Engine(); void render(float* L, float* R, int n); void chunk(Graph* g, float* L, float* R, int n); void pushIn(const float* L, const float* R, int n, double rate); void pull(int n); void commit(); void collect(); void allOff(Graph* g); };
} // namespace sl
