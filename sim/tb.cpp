// Test bench for the seam carving engine (top module SCE), for Verilator.
//
//   sce_sim [--seed S] [--count N]          self-made images against the reference model below
//   sce_sim --image in.pgm N [out.pgm]      one 188 x 128 gray image, remove N seams
#include "VSCE.h"
#include "verilated.h"
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <memory>
#include <random>
#include <sstream>
#include <string>
#include <vector>

static const int W = 188, H = 128;
typedef std::vector<uint8_t> Image;  // row by row
typedef std::mt19937 Rng;

static int uniform(Rng& r, int lo, int hi) { return lo + int(r() % unsigned(hi - lo + 1)); }

// ---------------------------------------------------------------- reference model
// Forward energy. The neighbours in the cost wrap around at the image border, the path does not.
// Ties: straight up, then up-left, then up-right. The seam ends at the leftmost minimum of the last row.
static Image carve(Image img, int seams) {
    for (int w = W; w > W - seams; w--) {
        std::vector<int> cost(w, 0), next(w);
        std::vector<std::vector<int>> from(H, std::vector<int>(w, 0));
        for (int y = 1; y < H; y++) {
            const uint8_t *row = &img[y * w], *up = row - w;
            for (int x = 0; x < w; x++) {
                int l = row[(x + w - 1) % w], r = row[(x + 1) % w], u = up[x], c = std::abs(r - l);
                int best = cost[x] + c, d = 0;
                if (x > 0 && cost[x - 1] + c + std::abs(u - l) < best) best = cost[x - 1] + c + std::abs(u - l), d = -1;
                if (x < w - 1 && cost[x + 1] + c + std::abs(u - r) < best) best = cost[x + 1] + c + std::abs(u - r), d = 1;
                next[x] = best;
                from[y][x] = d;
            }
            cost.swap(next);
        }
        int x = int(std::min_element(cost.begin(), cost.end()) - cost.begin());
        std::vector<int> cut(H);
        for (int y = H - 1; y >= 0; y--) cut[y] = x, x += from[y][x];
        Image out;
        out.reserve((w - 1) * H);
        for (int y = 0; y < H; y++)
            for (int i = 0; i < w; i++)
                if (i != cut[y]) out.push_back(img[y * w + i]);
        img.swap(out);
    }
    return img;
}

// ---------------------------------------------------------------- self-made images
static const char* const KINDS[] = {"noise", "flat", "two-level", "gradient", "stripes", "texture", "objects", "ties"};
static const int NKIND = sizeof KINDS / sizeof *KINDS;

static uint8_t clip(double v) { return v < 0 ? 0 : v > 255 ? 255 : uint8_t(v + .5); }

static Image make_image(int kind, Rng& r) {
    Image p(W * H);
    auto fill = [&](auto f) { for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) p[y * W + x] = clip(f(x, y)); };
    auto noise = [&](int a) { return a ? uniform(r, -a, a) : 0; };
    int a = uniform(r, 0, 12), b = uniform(r, 20, 235), s = uniform(r, 2, 30);
    switch (kind) {
    case 0: fill([&](int, int) { return uniform(r, 0, 255); }); break;
    case 1: fill([&](int, int) { return b; }); break;
    case 2: fill([&](int, int) { return uniform(r, 0, 1) ? 255 : 0; }); break;
    case 3: fill([&](int x, int y) { return b + (x - W / 2) * .6 + (y - H / 2) * .4 + noise(a); }); break;
    case 4: fill([&](int x, int y) { return ((x + y * (a % 3) / 2) / s) % 2 ? b + noise(a) : 255 - b + noise(a); }); break;
    case 5: {  // smooth noise in four octaves, close to a natural photo
        std::vector<double> sum(W * H, 128);
        for (int step = 32, amp = 48; step >= 4; step /= 2, amp /= 2) {
            int gw = W / step + 2, gh = H / step + 2;
            std::vector<double> g(gw * gh);
            for (double& v : g) v = uniform(r, -amp, amp);
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++) {
                    int i = x / step, j = y / step;
                    double fx = double(x % step) / step, fy = double(y % step) / step;
                    sum[y * W + x] += (g[j * gw + i] * (1 - fx) + g[j * gw + i + 1] * fx) * (1 - fy) + (g[(j + 1) * gw + i] * (1 - fx) + g[(j + 1) * gw + i + 1] * fx) * fy;
                }
        }
        fill([&](int x, int y) { return sum[y * W + x] + noise(3); });
        break;
    }
    case 6: {  // discs on a soft background
        fill([&](int, int y) { return b * .5 + y * .5 + noise(2); });
        for (int n = uniform(r, 2, 8); n; n--) {
            int cx = uniform(r, 0, W - 1), cy = uniform(r, 0, H - 1), rad = uniform(r, 6, 34), v = uniform(r, 0, 255);
            for (int y = 0; y < H; y++)
                for (int x = 0; x < W; x++)
                    if ((x - cx) * (x - cx) + (y - cy) * (y - cy) < rad * rad) p[y * W + x] = clip(v + noise(a));
        }
        break;
    }
    default: fill([&](int x, int y) { return (x * (1 + a % 3) + y * (a % 4)) % (2 + a % 5) * 20; }); break;  // regular pattern: many equal paths
    }
    return p;
}

// ---------------------------------------------------------------- design under test
struct Run { Image out; long cycles = 0; bool ok = false; };

class Dut {
    std::unique_ptr<VerilatedContext> ctx{new VerilatedContext};
    std::unique_ptr<VSCE> top;
    void clock(int v) { top->i_clk = v; top->eval(); }

public:
    explicit Dut(int seed) {
        ctx->randReset(2);  // registers and memories start with random values
        ctx->randSeed(seed);
        top.reset(new VSCE{ctx.get()});
        top->i_rst = 1;
        clock(0);
    }
    // gaps: the sender pauses at random. cycles: from the end of reset to the last output word.
    Run run(const Image& in, int seams, bool gaps, Rng& r) {
        Run res;
        const size_t words = in.size() / 4, want = size_t(W - seams) * H;
        size_t sent = 0;
        bool offer = true;
        auto drive = [&] {
            top->i_in_valid = offer && sent < words;
            const uint8_t* p = &in[4 * std::min(sent, words - 1)];
            top->i_in_data = top->i_in_valid ? p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3] : r();  // first pixel in the top byte
        };
        top->i_rst = 1; top->i_in_valid = 0; top->i_seam_num = seams;
        for (int i = 0; i < 3; i++) clock(1), clock(0);
        clock(1); top->i_rst = 0; top->eval(); clock(0);
        drive(); top->eval();
        while (res.cycles < 1000000) {
            bool take = top->o_in_ready && top->i_in_valid;
            if (top->o_out_valid)
                for (int b = 24; b >= 0; b -= 8) res.out.push_back(uint8_t(top->o_out_data >> b));
            clock(1);
            sent += take;
            if (gaps && (take || !offer)) offer = r() % 3 != 0;
            drive(); top->eval(); clock(0);
            if (res.out.size() >= want) break;
            res.cycles++;
        }
        res.ok = res.out.size() == want;
        for (int i = 0; i < 40; i++) { res.ok &= !top->o_out_valid; clock(1); clock(0); }  // nothing may follow
        return res;
    }
};

// ---------------------------------------------------------------- files and main
static bool read_pgm(const char* name, Image& p) {
    std::ifstream f(name, std::ios::binary);
    std::string tok[4];
    for (auto& t : tok)
        while (f >> t && t[0] == '#') std::getline(f, t);
    if (tok[0] != "P5" || tok[1] != std::to_string(W) || tok[2] != std::to_string(H) || tok[3] != "255") return false;
    f.get();
    p.resize(W * H);
    return bool(f.read(reinterpret_cast<char*>(p.data()), p.size()));
}
static bool write_pgm(const char* name, const Image& p, int w) {
    std::ofstream f(name, std::ios::binary);
    f << "P5\n" << w << " " << H << "\n255\n";
    f.write(reinterpret_cast<const char*>(p.data()), p.size());
    f.close();
    return bool(f);
}

int main(int argc, char** argv) {
    int seed = 1, count = 64;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--seed" && i + 1 < argc) seed = atoi(argv[++i]);
        else if (a == "--count" && i + 1 < argc) count = atoi(argv[++i]);
        else if (a == "--image" && i + 2 < argc) {
            Image in;
            int n = atoi(argv[i + 2]);
            if (!read_pgm(argv[i + 1], in) || n < 8 || n > 32) { fprintf(stderr, "need a binary PGM of 188 x 128 pixels and 8 to 32 seams\n"); return 2; }
            Rng r(seed);
            Run res = Dut(seed).run(in, n, false, r);
            bool good = res.ok && res.out == carve(in, n);
            if (good && i + 3 < argc && !write_pgm(argv[i + 3], res.out, W - n)) { fprintf(stderr, "cannot write %s\n", argv[i + 3]); return 2; }
            printf("%s  %d seams  %ld cycles\n", good ? "PASS" : "FAIL", n, res.cycles);
            return !good;
        } else { fprintf(stderr, "usage: %s [--seed S] [--count N] | --image in.pgm SEAMS [out.pgm]\n", argv[0]); return 2; }
    }
    int failed = 0;
    Dut dut(seed);  // one chip for all images: every run starts from the state the last one left behind
    for (int i = 0; i < count; i++) {
        Rng r(unsigned(seed) * 100003u + i);
        int kind = i % NKIND, seams = i < 2 * NKIND ? (i < NKIND ? 32 : 8) : uniform(r, 8, 32);
        bool gaps = i % 4 == 3;
        Image in = make_image(kind, r);
        Run res = dut.run(in, seams, gaps, r);
        bool good = res.ok && res.out == carve(in, seams);
        failed += !good;
        printf("%s  %-9s  %2d seams  %6ld cycles%s\n", good ? "PASS" : "FAIL", KINDS[kind], seams, res.cycles, gaps ? "  (input with gaps)" : "");
    }
    printf("%d of %d images correct\n", count - failed, count);
    return failed != 0;
}
