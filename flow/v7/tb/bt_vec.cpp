// g++ -O2 -std=c++17 bt_vec.cpp -o bt_vec
// ./bt_vec IMG00.raw IMG01.raw ... > bt.vec
#include <bits/stdc++.h>

// Collect the model's own plan line on the *next* pass, before w[t] changes.
// No independent reimplementation of TPOL, margins, or the shift-only test.
static int shrink, mask_f, mask_g;
static bool shift_only;
static int log_plan(const char *, int t, int f, int g, const char *suffix) {
    shrink = t; mask_f = f; mask_g = g; shift_only = *suffix != 0;
    return 0;
}
static int log_plan(const char *fmt, ...) {
    if (!strncmp(fmt, " REPLAY", 7)) return 0;
    va_list ap;
    va_start(ap, fmt);
    int n = vfprintf(stderr, fmt, ap);
    va_end(ap);
    return n;
}
static int log_line(const char *s) { return *s ? fprintf(stderr, "%s\n", s) : 0; }
#define main arch_main
#define printf log_plan
#define puts log_line
#include "../model/arch.cpp"
#undef puts
#undef printf
#undef main

static int pos(Pos p) { return (p.s << 5) | p.l; }
static int dir(int v) { return v < 0 ? 1 : v > 0 ? 2 : 0; }
static int pair_code(int a, int b) {
    assert(a != 2 || b != 1);
    return std::min(7, 3*a + b);
}

static void dump(Sce &a) {
    unsigned long long width = 0;
    for (int s = 0; s < NS; ++s)
        width |= (unsigned long long)a.w[s] << (5*s);
    const int k = pos(a.d[64]);
    const int kd = dir(pos(a.d[63]) - k);
    int expected[H];
    for (int i = 0; i < H; ++i) expected[i] = pos(a.d[i]);
    unsigned char ram[H*NS][5];
    for (int i = 0; i < H; ++i) for (int s = 0; s < NS; ++s) {
        auto d = [&](int l) { return l < a.w[s] ? dir(a.ptr[i][s][l]) : 0; };
        for (int g = 0; g < 5; ++g) {
            int l = 5*g;
            ram[i*NS+s][(g+i)%5] = pair_code(d(l), d(l+1))
                | (pair_code(d(l+2), d(l+3)) << 3) | (d(l+4) << 6);
        }
    }
    shrink = -1;
    a.pass(false);
    assert(shrink >= 0);
    printf("%010llx %02x %x %x %x %x %x\n",
           width, k, kd, shrink, mask_f, mask_g, shift_only);
    for (int i = H-1; i >= 0; --i) printf("%02x", expected[i]);
    putchar('\n');
    for (auto &word : ram) {
        for (int b = 4; b >= 0; --b) printf("%02x", word[b]);
        putchar('\n');
    }
}

int main(int argc, char **argv) {
    MARG = 12; MINW = 6; HL = 12; QD = 2; TPOL = 1; verbose = 1;
    if (argc < 2) return 1;
    for (int n = 1; n < argc; ++n) {
        std::ifstream file(argv[n], std::ios::binary);
        unsigned char bytes[H][W0];
        if (!file.read((char *)bytes, sizeof bytes)) {
            fprintf(stderr, "Cannot read %s\n", argv[n]);
            return 1;
        }
        VV p;
        for (auto &row : bytes) p.emplace_back(row, row+W0);
        Sce a{};
        a.load(p);
        a.pass(true);
        for (int j = 0; j < 32; ++j) dump(a);
    }
}
