#pragma once
#include <cmath>
#include <cstdint>
namespace sl {
inline uint16_t scaleMask(int key, int scale) { static const uint16_t S[] = {0xFFF, 0b101010110101, 0b010110101101, 0b100110101101, 0b011010101101, 0b010110101011, 0b011010110101, 0b001010010101, 0b010010101001, 0b010011101001, 0xFFF}; uint16_t m = S[scale < 0 || scale > 10 ? 0 : scale], o = 0; for (int i = 0; i < 12; i++) if (m >> i & 1) o |= 1 << ((i + key) % 12); return o; }
inline double nearestNote(double m, uint16_t mask) { if (!mask) return std::round(m); double b = m, d = 1e9; int c = (int)std::floor(m); for (int n = c - 7; n <= c + 8; n++) if (mask >> (((n % 12) + 12) % 12) & 1) { double q = std::fabs(n - m); if (q < d) d = q, b = n; } return b; }
/// Moves `steps` scale degrees away from a note that is in the scale.
inline double degree(double note, int steps, uint16_t mask) { int n = (int)std::lround(note), s = steps < 0 ? -1 : 1, k = std::abs(steps); if (k == 7) return n + s * 12; while (k > 0) { n += s; if (mask >> (((n % 12) + 12) % 12) & 1) k--; } return n; }
} // namespace sl
