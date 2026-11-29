// Custom Deterministic Civilization V Engine Benchmark Suite (cv5_bench.cpp)
// Targets the exact same 32-bit x86 VC9 ABI + modern x86 CPUs (-march=native / x86-64-v3 / znver5) as CvGameCore_Expansion2.dll.
// Exercises 6 authentic late-game Civ 5 turn kernels with bit-exact checksum validation
// so Genetic Algorithm (GA) optimization mechanically enforces the Zero-Gameplay-Change invariant.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <xmmintrin.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <vector>
#include <algorithm>

#ifndef ASTAR_HEAP_ARITY
#define ASTAR_HEAP_ARITY 2
#endif

#ifndef ASTAR_OPEN_RESERVE
#define ASTAR_OPEN_RESERVE 256
#endif

#ifndef DANGER_SHRINK_CAP
#define DANGER_SHRINK_CAP 16
#endif

#ifndef PLOT_PREFETCH_DIST
#define PLOT_PREFETCH_DIST 0
#endif

// Deterministic xorshift32 PRNG (identical across all builds)
struct Rng {
    unsigned int s;
    explicit Rng(unsigned int seed) : s(seed) {}
    inline unsigned int next() {
        unsigned int x = s;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        s = x;
        return x;
    }
    inline int range(int n) { return (int)(next() % (unsigned int)n); }
};

// FNV-1a 64-bit checksum
static inline unsigned long long fnv_mix(unsigned long long h, unsigned long long v) {
    h ^= v;
    h *= 1099511628211ULL;
    return h;
}

// ============================================================================
// Shared Huge Hex Map Fixture (128 x 80 = 10,240 plots, X-wrapping like Civ 5)
// ============================================================================
static const int MAP_W = 128;
static const int MAP_H = 80;
static const int NUM_PLOTS = MAP_W * MAP_H;
static const int NUM_MAJOR_CIVS = 22;
static const int NUM_MINOR_CIVS = 41;
static const int NUM_CIV_PLAYERS = 63;
static const int NUM_RESOURCES = 45;
static const int NUM_YIELDS = 6;

struct UnitNode {
    int owner;
    int team;
    int unitId;
    int combatStr;
    int rangedStr;
    int hp;
    int plotIdx;
    int domain; // 0=land, 1=sea, 2=air
    int moves;
    int range;
    unsigned char canDefend;
    unsigned char isDead;
    unsigned char isInvisible;
    unsigned char isEmbarked;
    unsigned char isCombat;
    unsigned char canRanged;
    unsigned char inCitadel;
    int nextOnPlot; // intrusive linked list index, -1 = end
};

struct PlotData {
    short x, y;
    int plotIdx;
    int neighbors[6]; // precomputed getNeighborsUnchecked table (-1 if invalid)
    unsigned char terrain;      // 0..4
    unsigned char feature;      // 0=none, 1=forest, 2=jungle, 3=marsh
    unsigned char hills;
    unsigned char mountain;
    unsigned char water;
    unsigned char riverMask;    // 6-bit edge mask
    unsigned char road;         // 0=none, 1=road, 2=rail
    unsigned char isCity;
    unsigned char improvement;
    unsigned char resource;     // 255 = none, 0..44
    unsigned char resourceNum;
    unsigned char resImproved;
    short owner;                // -1 = unowned, 0..62
    short team;                 // -1 = unowned
    short zoneId;
    unsigned int revealedMask;  // bitmask for teams 0..31
    unsigned int visibleMask;   // bitmask for teams 0..31
    int headUnit;               // -1 if empty
};

static PlotData g_plots[NUM_PLOTS];
static std::vector<UnitNode> g_units;
static std::vector<int> g_playerPlots[NUM_CIV_PLAYERS];
static unsigned char g_atWar[NUM_CIV_PLAYERS][NUM_CIV_PLAYERS];

static inline int hex_dist(int x1, int y1, int x2, int y2) {
    int dx = abs(x2 - x1);
    if (dx > MAP_W / 2) dx = MAP_W - dx;
    int dy = abs(y2 - y1);
    int d = (dx > dy) ? dx : dy;
    // Approximate hex metric consistent across runs
    int ax1 = x1 - (y1 >> 1), ax2 = x2 - (y2 >> 1);
    int adx = ax2 - ax1;
    if (adx > MAP_W / 2) adx -= MAP_W;
    if (adx < -MAP_W / 2) adx += MAP_W;
    int ady = y2 - y1;
    int h = (abs(adx) + abs(ady) + abs(adx + ady)) >> 1;
    return h < d ? h : d;
}

static void init_world() {
    Rng rng(0xC1750005U);
    memset(g_atWar, 0, sizeof(g_atWar));
    for (int i = 0; i < NUM_MAJOR_CIVS; i++) {
        for (int j = 0; j < NUM_MAJOR_CIVS; j++) {
            if (i != j && ((i * 7 + j * 13) % 5 == 0)) {
                g_atWar[i][j] = 1;
                g_atWar[j][i] = 1;
            }
        }
    }

    static const int hexX[6] = { 0, 1, 1, 0, -1, -1 };
    static const int hexY[6] = { 1, 0, -1, -1, 0, 1 };

    for (int y = 0; y < MAP_H; y++) {
        for (int x = 0; x < MAP_W; x++) {
            int idx = y * MAP_W + x;
            PlotData& p = g_plots[idx];
            p.x = (short)x;
            p.y = (short)y;
            p.plotIdx = idx;
            for (int d = 0; d < 6; d++) {
                int ny = y + hexY[d];
                if (ny < 0 || ny >= MAP_H) {
                    p.neighbors[d] = -1;
                } else {
                    int ax = x - (y >> 1) + hexX[d] + (ny >> 1);
                    int nx = (ax % MAP_W + MAP_W) % MAP_W;
                    p.neighbors[d] = ny * MAP_W + nx;
                }
            }
            unsigned int r = rng.next();
            // Create continents + oceans (~35% water)
            bool bandWater = (x % 32 < 9) || (y < 3) || (y >= MAP_H - 3);
            p.water = bandWater ? 1 : ((r % 100) < 10 ? 1 : 0);
            p.mountain = (!p.water && (r % 100) < 7) ? 1 : 0;
            p.hills = (!p.water && !p.mountain && ((r >> 8) % 100) < 24) ? 1 : 0;
            p.terrain = (unsigned char)((r >> 16) % 5);
            p.feature = (!p.water && !p.mountain && ((r >> 20) % 100) < 30) ? (unsigned char)(1 + (r % 3)) : 0;
            p.riverMask = (!p.water && ((r >> 4) % 100) < 18) ? (unsigned char)(1 << (r % 6)) : 0;
            p.road = (!p.water && !p.mountain && ((r >> 12) % 100) < 22) ? (unsigned char)(1 + (r & 1)) : 0;
            p.isCity = 0;
            p.improvement = (!p.water && !p.mountain && (r % 100) < 40) ? (unsigned char)(1 + (r % 8)) : 0;
            p.resource = ((r >> 6) % 100 < 15) ? (unsigned char)(r % NUM_RESOURCES) : 255;
            p.resourceNum = (p.resource != 255) ? (unsigned char)(1 + (r % 4)) : 0;
            p.resImproved = (p.resource != 255 && p.improvement != 0) ? 1 : 0;
            p.owner = -1;
            p.team = -1;
            p.zoneId = (short)(1 + ((x / 16) + (y / 16) * 8));
            p.revealedMask = rng.next() | 0xFF0000FFU;
            p.visibleMask = rng.next() & 0x0F0F0F0FU;
            p.headUnit = -1;
        }
    }

    // Assign territories (~100 plots per major civ, ~15 plots per minor civ)
    for (int pId = 0; pId < NUM_CIV_PLAYERS; pId++) {
        g_playerPlots[pId].clear();
        int cx = (pId * 19 + 7) % MAP_W;
        int cy = 6 + ((pId * 11 + 3) % (MAP_H - 12));
        int rad = (pId < NUM_MAJOR_CIVS) ? 6 : 2;
        int centerIdx = cy * MAP_W + cx;
        g_plots[centerIdx].water = 0;
        g_plots[centerIdx].mountain = 0;
        g_plots[centerIdx].isCity = 1;
        for (int dy = -rad; dy <= rad; dy++) {
            for (int dx = -rad; dx <= rad; dx++) {
                int ny = cy + dy;
                if (ny < 0 || ny >= MAP_H) continue;
                int nx = (cx + dx + MAP_W) % MAP_W;
                int idx = ny * MAP_W + nx;
                if (g_plots[idx].owner == -1 && hex_dist(cx, cy, nx, ny) <= rad) {
                    g_plots[idx].owner = (short)pId;
                    g_plots[idx].team = (short)pId;
                    g_playerPlots[pId].push_back(idx);
                }
            }
        }
    }

    // Spawn 600 late-game units across civs
    g_units.clear();
    g_units.reserve(600);
    for (int i = 0; i < 600; i++) {
        UnitNode u;
        u.owner = i % NUM_CIV_PLAYERS;
        u.team = u.owner;
        u.unitId = i + 1;
        u.combatStr = 25 + (rng.range(60));
        u.rangedStr = (i % 3 == 0) ? (30 + rng.range(50)) : 0;
        u.hp = 60 + rng.range(41);
        int pidx = rng.range(NUM_PLOTS);
        while (g_plots[pidx].mountain) pidx = (pidx + 1) % NUM_PLOTS;
        u.plotIdx = pidx;
        u.domain = g_plots[pidx].water ? 1 : ((i % 15 == 0) ? 2 : 0);
        u.moves = 2 + (i % 4);
        u.range = (u.rangedStr > 0) ? 2 : 0;
        u.canDefend = (i % 6 != 0) ? 1 : 0;
        u.isDead = 0;
        u.isInvisible = (i % 25 == 0) ? 1 : 0;
        u.isEmbarked = (u.domain == 0 && g_plots[pidx].water) ? 1 : 0;
        u.isCombat = u.canDefend;
        u.canRanged = (u.rangedStr > 0) ? 1 : 0;
        u.inCitadel = (i % 17 == 0) ? 1 : 0;
        u.nextOnPlot = g_plots[pidx].headUnit;
        g_plots[pidx].headUnit = i;
        g_units.push_back(u);
    }
}

// ============================================================================
// K1: CvAStar Hex Pathfinding (1D 64B-aligned node pool + d-ary open heap)
// ============================================================================
struct AStarNode {
    int totalCost;
    int knownCost;
    int heurCost;
    int parentIdx;
    int openIdx;
    int generation;
    int plotIdx;
    int pad; // 32 bytes aligned
};

static AStarNode* g_astarPool = NULL;
static int g_astarGen = 1;

static inline bool node_is_worse(const AStarNode* a, const AStarNode* b) {
    if (a->totalCost != b->totalCost) return a->totalCost > b->totalCost;
    if (a->knownCost != b->knownCost) return a->knownCost > b->knownCost;
    return a->plotIdx > b->plotIdx; // strict total order => identical output for ANY heap arity!
}

static inline void heap_sift_up(std::vector<AStarNode*>& heap, int idx) {
    AStarNode* node = heap[idx];
    while (idx > 0) {
#if ASTAR_HEAP_ARITY == 4
        int parent = (idx - 1) >> 2;
#elif ASTAR_HEAP_ARITY == 8
        int parent = (idx - 1) >> 3;
#else
        int parent = (idx - 1) >> 1;
#endif
        AStarNode* p = heap[parent];
        if (!node_is_worse(p, node)) break;
        heap[idx] = p;
        p->openIdx = idx;
        idx = parent;
    }
    heap[idx] = node;
    node->openIdx = idx;
}

static inline void heap_sift_down(std::vector<AStarNode*>& heap, int idx) {
    const int sz = (int)heap.size();
    AStarNode* node = heap[idx];
    while (true) {
#if ASTAR_HEAP_ARITY == 4
        int first = (idx << 2) + 1;
        if (first >= sz) break;
        int best = first;
        int end = first + 4;
        if (end > sz) end = sz;
        for (int c = first + 1; c < end; c++) {
            if (node_is_worse(heap[best], heap[c])) best = c;
        }
#elif ASTAR_HEAP_ARITY == 8
        int first = (idx << 3) + 1;
        if (first >= sz) break;
        int best = first;
        int end = first + 8;
        if (end > sz) end = sz;
        for (int c = first + 1; c < end; c++) {
            if (node_is_worse(heap[best], heap[c])) best = c;
        }
#else
        int best = (idx << 1) + 1;
        if (best >= sz) break;
        if (best + 1 < sz && node_is_worse(heap[best], heap[best + 1])) best++;
#endif
        if (!node_is_worse(node, heap[best])) break;
        heap[idx] = heap[best];
        heap[idx]->openIdx = idx;
        idx = best;
    }
    heap[idx] = node;
    node->openIdx = idx;
}

static unsigned long long bench_k1_astar() {
    std::vector<AStarNode*> open;
    open.reserve(ASTAR_OPEN_RESERVE);
    unsigned long long hash = 1469598103934665603ULL;
    Rng rng(0xA57A4001U);

    for (int q = 0; q < 180; q++) {
        int startIdx = rng.range(NUM_PLOTS);
        while (g_plots[startIdx].mountain || g_plots[startIdx].water) startIdx = (startIdx + 1) % NUM_PLOTS;
        int dx = rng.range(36) - 18;
        int dy = rng.range(24) - 12;
        int gx = (g_plots[startIdx].x + dx + MAP_W) % MAP_W;
        int gy = g_plots[startIdx].y + dy;
        if (gy < 3) gy = 3;
        if (gy >= MAP_H - 3) gy = MAP_H - 4;
        int goalIdx = gy * MAP_W + gx;
        while (g_plots[goalIdx].mountain || g_plots[goalIdx].water) goalIdx = (goalIdx + 1) % NUM_PLOTS;

        const int goalX = g_plots[goalIdx].x;
        const int goalY = g_plots[goalIdx].y;
        const int gen = ++g_astarGen;
        open.clear();

        AStarNode* sNode = &g_astarPool[startIdx];
        sNode->knownCost = 0;
        sNode->heurCost = hex_dist(g_plots[startIdx].x, g_plots[startIdx].y, goalX, goalY) * 60;
        sNode->totalCost = sNode->heurCost;
        sNode->parentIdx = -1;
        sNode->generation = gen;
        sNode->openIdx = 0;
        open.push_back(sNode);

        int foundCost = -1;
        int expanded = 0;
        while (!open.empty() && expanded < 1600) {
            AStarNode* cur = open[0];
            cur->openIdx = -2; // closed
            AStarNode* back = open.back();
            open.pop_back();
            if (!open.empty()) {
                open[0] = back;
                back->openIdx = 0;
                heap_sift_down(open, 0);
            }
            expanded++;
            if (cur->plotIdx == goalIdx) {
                foundCost = cur->knownCost;
                break;
            }
            const PlotData& cp = g_plots[cur->plotIdx];
            for (int d = 0; d < 6; d++) {
                int nIdx = cp.neighbors[d];
                if (nIdx < 0) continue;
                const PlotData& np = g_plots[nIdx];
                if (np.mountain || np.water) continue;

                // Movement cost (road, hills, forest/jungle, river, ZOC)
                int stepCost;
                if (cp.road && np.road) {
                    stepCost = (cp.road == 2 && np.road == 2) ? 18 : 30;
                } else {
                    stepCost = 60;
                    if (np.hills) stepCost += 60;
                    if (np.feature == 1 || np.feature == 2) stepCost += 60;
                    else if (np.feature == 3) stepCost += 120;
                    if ((cp.riverMask & (1 << d)) != 0) stepCost += 60;
                }
                if (np.headUnit >= 0 && g_units[np.headUnit].team != 0) stepCost += 45;

                int newKnown = cur->knownCost + stepCost;
                AStarNode* nb = &g_astarPool[nIdx];
                if (nb->generation != gen) {
                    nb->generation = gen;
                    nb->knownCost = newKnown;
                    nb->heurCost = hex_dist(np.x, np.y, goalX, goalY) * 18;
                    nb->totalCost = newKnown + nb->heurCost;
                    nb->parentIdx = cur->plotIdx;
                    nb->openIdx = (int)open.size();
                    open.push_back(nb);
                    heap_sift_up(open, nb->openIdx);
                } else if (nb->openIdx >= 0 && newKnown < nb->knownCost) {
                    nb->knownCost = newKnown;
                    nb->totalCost = newKnown + nb->heurCost;
                    nb->parentIdx = cur->plotIdx;
                    heap_sift_up(open, nb->openIdx);
                }
            }
        }
        hash = fnv_mix(hash, (unsigned long long)(foundCost + 1000000));
        hash = fnv_mix(hash, (unsigned long long)expanded);
    }
    return hash;
}

// ============================================================================
// K2: CvTacticalAnalysisMap (Visibility table + inverted military strengths)
// ============================================================================
struct ZoneStats {
    int zoneId;
    int cityPlotIdx;
    int isWater;
    int enemyMelee, enemyRanged, enemyNaval;
    int friendlyMelee, friendlyRanged, friendlyNaval;
    int neutralStr;
};

static unsigned long long bench_k2_tactical_map() {
    static unsigned char vis[NUM_PLOTS];
    ZoneStats zones[40];
    for (int z = 0; z < 40; z++) {
        zones[z].zoneId = z + 1;
        zones[z].cityPlotIdx = (z * 251 + 17) % NUM_PLOTS;
        zones[z].isWater = (z % 4 == 0) ? 1 : 0;
        zones[z].enemyMelee = zones[z].enemyRanged = zones[z].enemyNaval = 0;
        zones[z].friendlyMelee = zones[z].friendlyRanged = zones[z].friendlyNaval = 0;
        zones[z].neutralStr = 0;
    }

    unsigned long long hash = 1469598103934665603ULL;
    for (int player = 0; player < 12; player++) {
        memset(vis, 0, sizeof(vis));
        const unsigned int teamBit = 1U << (player & 31);
        for (int i = 0; i < NUM_PLOTS; i++) {
#if PLOT_PREFETCH_DIST > 0
            if (i + PLOT_PREFETCH_DIST < NUM_PLOTS)
                _mm_prefetch((const char*)&g_plots[i + PLOT_PREFETCH_DIST], _MM_HINT_T0);
#endif
            if (g_plots[i].visibleMask & teamBit) {
                vis[i] = 1;
                if (g_plots[i].team != player) {
                    const int* nb = g_plots[i].neighbors;
                    for (int d = 0; d < 6; d++) {
                        if (nb[d] >= 0) vis[nb[d]] = 1;
                    }
                }
            }
        }

        const int iMaxDist = 8;
        const int iCenterRad = 3;
        for (size_t ui = 0; ui < g_units.size(); ui++) {
            const UnitNode& u = g_units[ui];
            if (u.isDead || (!u.isCombat && !u.canRanged)) continue;
            const PlotData& up = g_plots[u.plotIdx];
            const bool bEnemy = g_atWar[player][u.owner] != 0;
            const bool bFriendly = (u.team == player);
            const bool bVis = vis[u.plotIdx] != 0;
            bool computed = false;
            int baseStr = 0, baseRng = 0, baseMod = 0;
            bool embOrHid = false;

            for (int z = 0; z < 40; z++) {
                const PlotData& cp = g_plots[zones[z].cityPlotIdx];
                int dist = hex_dist(up.x, up.y, cp.x, cp.y);
                if (dist <= iMaxDist || up.zoneId == zones[z].zoneId) {
                    bool zMatch = (u.domain == 2) || (u.domain == 0 && !zones[z].isWater) || (u.domain == 1 && zones[z].isWater);
                    if (!zMatch && !u.canRanged) continue;
                    if (!computed) {
                        computed = true;
                        baseStr = u.combatStr * 100;
                        baseRng = u.rangedStr * 100;
                        embOrHid = (u.isEmbarked != 0) || !bVis;
                        baseMod = ((u.moves > 2 || u.range > 2) ? 50 : 0) + (u.inCitadel ? 100 : 0);
                    }
                    int mod = baseMod + ((embOrHid || !zMatch) ? -50 : 0) + ((dist <= iCenterRad) ? 50 : 0);
                    int s = baseStr + (baseStr * mod) / 100;
                    int r = baseRng + (baseRng * mod) / 100;
                    if (bEnemy) {
                        if (u.domain == 1) zones[z].enemyNaval += s;
                        else { zones[z].enemyMelee += s; zones[z].enemyRanged += r; }
                    } else if (bFriendly) {
                        if (u.domain == 1) zones[z].friendlyNaval += s;
                        else { zones[z].friendlyMelee += s; zones[z].friendlyRanged += r; }
                    } else {
                        zones[z].neutralStr += s;
                    }
                }
            }
        }
    }
    for (int z = 0; z < 40; z++) {
        hash = fnv_mix(hash, (unsigned long long)(zones[z].enemyMelee + zones[z].friendlyMelee + zones[z].neutralStr));
        hash = fnv_mix(hash, (unsigned long long)(zones[z].enemyRanged + zones[z].friendlyRanged + zones[z].enemyNaval));
    }
    return hash;
}

// ============================================================================
// K3: CvDangerPlots (Reset + Ring-2/3 Fog & Unit Danger Propagation)
// ============================================================================
struct DangerTile {
    int fogCount;
    int plotDamage;
    std::vector<int> units;
    inline void reset() {
        fogCount = 0;
        plotDamage = 0;
        units.clear();
        if (units.capacity() > DANGER_SHRINK_CAP) {
            std::vector<int>().swap(units);
            units.reserve(8);
        }
    }
};

static std::vector<DangerTile> g_danger;

static unsigned long long bench_k3_danger_plots() {
    if ((int)g_danger.size() != NUM_PLOTS) g_danger.resize(NUM_PLOTS);
    unsigned long long hash = 1469598103934665603ULL;

    for (int pass = 0; pass < 6; pass++) {
        for (int i = 0; i < NUM_PLOTS; i++) g_danger[i].reset();
        const unsigned int teamBit = 1U << (pass & 31);

        // Plot terrain + citadel damage scan
        for (int i = 0; i < NUM_PLOTS; i++) {
#if PLOT_PREFETCH_DIST > 0
            if (i + PLOT_PREFETCH_DIST < NUM_PLOTS)
                _mm_prefetch((const char*)&g_plots[i + PLOT_PREFETCH_DIST], _MM_HINT_T0);
#endif
            const PlotData& p = g_plots[i];
            if (!(p.revealedMask & teamBit)) continue;
            int dmg = (p.feature == 3) ? 5 : 0;
            if (p.improvement == 7) { // citadel
                for (int d = 0; d < 6; d++) {
                    int nb = p.neighbors[d];
                    if (nb >= 0) g_danger[nb].plotDamage += 30;
                }
            }
            g_danger[i].plotDamage += dmg;
        }

        // Unit danger & ring-2 fog propagation
        for (size_t ui = 0; ui < g_units.size(); ui += 3) {
            const UnitNode& u = g_units[ui];
            const PlotData& orig = g_plots[u.plotIdx];
            for (int d1 = 0; d1 < 6; d1++) {
                int p1 = orig.neighbors[d1];
                if (p1 < 0) continue;
                g_danger[p1].units.push_back(u.unitId);
                if (!(g_plots[p1].visibleMask & teamBit)) {
                    const int* nb2 = g_plots[p1].neighbors;
                    for (int d2 = 0; d2 < 6; d2++) {
                        int p2 = nb2[d2];
                        if (p2 >= 0 && g_plots[p2].water == orig.water)
                            g_danger[p2].fogCount++;
                    }
                }
            }
        }
    }
    for (int i = 0; i < NUM_PLOTS; i++) {
        hash = fnv_mix(hash, (unsigned long long)(g_danger[i].fogCount * 31 + g_danger[i].plotDamage + (int)g_danger[i].units.size()));
    }
    return hash;
}

// ============================================================================
// K4: CvPlot Hot Visibility, Unit-List & 6-Neighbor Adjacency Queries
// ============================================================================
static unsigned long long bench_k4_plot_queries() {
    unsigned long long hash = 1469598103934665603ULL;
    Rng rng(0x91074444U);
    int hits = 0;
    for (int q = 0; q < 120000; q++) {
        int pidx = rng.range(NUM_PLOTS);
        int player = q % NUM_MAJOR_CIVS;
        unsigned int tbit = 1U << (player & 31);
        const PlotData& p = g_plots[pidx];

        // Fast empty-plot check + cheap-flag ordering
        int bestStr = 0;
        if (p.headUnit >= 0 && (p.visibleMask & tbit)) {
            int un = p.headUnit;
            while (un >= 0) {
                const UnitNode& u = g_units[un];
                un = u.nextOnPlot;
                if (u.owner != player && !u.isDead && u.canDefend && g_atWar[player][u.owner] && !u.isInvisible) {
                    if (u.combatStr > bestStr) bestStr = u.combatStr;
                }
            }
        }
        // Adjacent enemy / friendly check via precomputed neighbor table
        int adjFriendly = 0;
        for (int d = 0; d < 6; d++) {
            int nb = p.neighbors[d];
            if (nb < 0) continue;
            int un = g_plots[nb].headUnit;
            while (un >= 0) {
                const UnitNode& u = g_units[un];
                un = u.nextOnPlot;
                if (u.team == player && u.isCombat) { adjFriendly = 1; break; }
            }
            if (adjFriendly) break;
        }
        hits += (bestStr > 0 ? 1 : 0) + adjFriendly;
        if ((q & 255) == 0) hash = fnv_mix(hash, (unsigned long long)(hits + bestStr));
    }
    hash = fnv_mix(hash, (unsigned long long)hits);
    return hash;
}

// ============================================================================
// K5: CvCity Citizen Scoring & Non-Tooltip Yield Evaluation
// ============================================================================
struct YieldList {
    int y[NUM_YIELDS];
};

static inline int score_yield_change(const YieldList& yc, int netFoodNow, int netGoldNow, bool buildingSettler, const int* weights) {
    int val = 0;
    int extraProdFromFood = 0;
    for (int i = 0; i < NUM_YIELDS; i++) {
        int y100 = yc.y[i];
        if (i == 1) y100 += extraProdFromFood;
        if (i == 0) {
            int thenFood = netFoodNow + y100;
            if (buildingSettler) {
                int diff = (thenFood > 0 ? thenFood : 0) - (netFoodNow > 0 ? netFoodNow : 0);
                extraProdFromFood += diff;
                thenFood = thenFood < 0 ? thenFood : 0;
                netFoodNow = netFoodNow < 0 ? netFoodNow : 0;
            }
            int starving = (thenFood < 0 ? thenFood : 0) - (netFoodNow < 0 ? netFoodNow : 0);
            int normal = (thenFood - netFoodNow) - starving;
            val += starving * (weights[0] * 4) + normal * weights[0];
        } else if (i == 2) {
            int thenGold = netGoldNow + y100;
            int inDebt = (thenGold < 0 ? thenGold : 0) - (netGoldNow < 0 ? netGoldNow : 0);
            int ok = y100 - inDebt;
            if (inDebt != 0) val += inDebt * (weights[2] * 3);
            if (ok != 0) val += ok * weights[2];
        } else {
            val += y100 * weights[i];
        }
    }
    return val;
}

static unsigned long long bench_k5_city_yields() {
    unsigned long long hash = 1469598103934665603ULL;
    const int weights[NUM_YIELDS] = { 12, 11, 7, 14, 10, 8 };
    for (int city = 0; city < 400; city++) {
        int bestTile = -1, bestScore = -1000000000;
        int basePlot = (city * 23 + 11) % NUM_PLOTS;
        for (int ring = 0; ring < 36; ring++) {
            const PlotData& p = g_plots[(basePlot + ring * 7) % NUM_PLOTS];
            YieldList yc;
            yc.y[0] = (p.water ? 100 : (p.hills ? 0 : 200)) + (p.improvement == 1 ? 100 : 0);
            yc.y[1] = (p.hills ? 200 : (p.feature == 1 ? 100 : 0)) + (p.improvement == 2 ? 200 : 0);
            yc.y[2] = (p.riverMask ? 100 : 0) + (p.resource != 255 ? 200 : 0);
            yc.y[3] = (p.feature == 2 ? 200 : 0) + (p.improvement == 5 ? 100 : 0);
            yc.y[4] = (p.improvement == 6 ? 200 : 0);
            yc.y[5] = (p.resource != 255 && (p.resource & 3) == 0) ? 100 : 0;
            int sc = score_yield_change(yc, (city % 7) * 100 - 200, (city % 5) * 100 - 100, (city % 9) == 0, weights);
            if (sc > bestScore) { bestScore = sc; bestTile = ring; }
        }
        hash = fnv_mix(hash, (unsigned long long)(bestScore * 64 + bestTile));
    }
    return hash;
}

// ============================================================================
// K6: CvPlayer End-of-Turn Resource Verification + CS Yield Table + Conquest Stats
// ============================================================================
static unsigned long long bench_k6_player_eot() {
    unsigned long long hash = 1469598103934665603ULL;
    int cntImp[NUM_RESOURCES];
    int cntUnimp[NUM_RESOURCES];
    int expAlly[2][NUM_YIELDS];

    for (int rep = 0; rep < 20; rep++) {
        for (int pId = 0; pId < NUM_MAJOR_CIVS; pId++) {
            memset(cntImp, 0, sizeof(cntImp));
            memset(cntUnimp, 0, sizeof(cntUnimp));
            const std::vector<int>& owned = g_playerPlots[pId];
            for (size_t i = 0; i < owned.size(); i++) {
                const PlotData& p = g_plots[owned[i]];
                if (p.owner != pId) continue;
                if (p.resource < NUM_RESOURCES) {
                    int qty = p.resourceNum;
                    if (p.resImproved) {
                        qty = (qty * 125) / 100;
                        cntImp[p.resource] += qty;
                    } else {
                        cntUnimp[p.resource] += qty;
                    }
                }
            }
            for (int r = 0; r < NUM_RESOURCES; r++) {
                hash = fnv_mix(hash, (unsigned long long)(cntImp[r] * 17 + cntUnimp[r]));
            }

            // Precomputed CS alliance yield table [isCapital][yield]
            int alliedMinors[NUM_MINOR_CIVS];
            int nAllied = 0;
            for (int m = NUM_MAJOR_CIVS; m < NUM_CIV_PLAYERS; m++) {
                if (((m + pId) % 7) == 0) alliedMinors[nAllied++] = m;
            }
            for (int cap = 0; cap < 2; cap++) {
                for (int y = 0; y < NUM_YIELDS; y++) {
                    int tot = cap ? (nAllied * 200) : 0;
                    for (int k = 0; k < nAllied; k++) tot += ((alliedMinors[k] + y) & 3) * 100 * (cap ? 2 : 1);
                    expAlly[cap][y] = tot;
                }
            }
            // Verify across 12 cities
            for (int c = 0; c < 12; c++) {
                int cap = (c == 0) ? 1 : 0;
                for (int y = 0; y < NUM_YIELDS; y++)
                    hash = fnv_mix(hash, (unsigned long long)expAlly[cap][y]);
            }
        }
    }
    return hash;
}

static double now_ms(LARGE_INTEGER freq) {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return (double)t.QuadPart * 1000.0 / (double)freq.QuadPart;
}

int main(int argc, char** argv) {
    int iters = (argc > 1) ? atoi(argv[1]) : 5;
    if (iters < 1) iters = 1;
    // Pin to Zen 5 P-core 2 (LP 4, mask 0x10) so we don't disturb running Civ 5 Core 0 / Core 1
    DWORD_PTR mask = (argc > 2) ? (DWORD_PTR)strtoul(argv[2], NULL, 0) : 0x10;
    SetThreadAffinityMask(GetCurrentThread(), mask);
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);

    g_astarPool = (AStarNode*)_aligned_malloc(sizeof(AStarNode) * NUM_PLOTS, 64);
    for (int i = 0; i < NUM_PLOTS; i++) {
        g_astarPool[i].generation = 0;
        g_astarPool[i].plotIdx = i;
    }
    init_world();

    LARGE_INTEGER freq;
    QueryPerformanceFrequency(&freq);

    // 1 warmup pass
    unsigned long long c1 = bench_k1_astar();
    unsigned long long c2 = bench_k2_tactical_map();
    unsigned long long c3 = bench_k3_danger_plots();
    unsigned long long c4 = bench_k4_plot_queries();
    unsigned long long c5 = bench_k5_city_yields();
    unsigned long long c6 = bench_k6_player_eot();
    unsigned long long checksum = fnv_mix(fnv_mix(fnv_mix(fnv_mix(fnv_mix(c1, c2), c3), c4), c5), c6);

    std::vector<double> t1, t2, t3, t4, t5, t6, tW;
    for (int it = 0; it < iters; it++) {
        double a, b;
        a = now_ms(freq); unsigned long long h1 = bench_k1_astar();        b = now_ms(freq); t1.push_back(b - a);
        a = now_ms(freq); unsigned long long h2 = bench_k2_tactical_map(); b = now_ms(freq); t2.push_back(b - a);
        a = now_ms(freq); unsigned long long h3 = bench_k3_danger_plots(); b = now_ms(freq); t3.push_back(b - a);
        a = now_ms(freq); unsigned long long h4 = bench_k4_plot_queries(); b = now_ms(freq); t4.push_back(b - a);
        a = now_ms(freq); unsigned long long h5 = bench_k5_city_yields();  b = now_ms(freq); t5.push_back(b - a);
        a = now_ms(freq); unsigned long long h6 = bench_k6_player_eot();   b = now_ms(freq); t6.push_back(b - a);
        unsigned long long h = fnv_mix(fnv_mix(fnv_mix(fnv_mix(fnv_mix(h1, h2), h3), h4), h5), h6);
        if (h != checksum) {
            printf("CHECKSUM_MISMATCH\n");
            return 2;
        }
        // Weighted composite matching real late-game Civ 5 turn CPU profile
        double w = 0.35 * t1.back() + 0.20 * t2.back() + 0.15 * t3.back() + 0.12 * t4.back() + 0.10 * t5.back() + 0.08 * t6.back();
        tW.push_back(w);
    }

    auto med = [](std::vector<double>& v) {
        std::sort(v.begin(), v.end());
        return v[v.size() / 2];
    };
    double m1 = med(t1), m2 = med(t2), m3 = med(t3), m4 = med(t4), m5 = med(t5), m6 = med(t6), mW = med(tW);
    double total = m1 + m2 + m3 + m4 + m5 + m6;
    printf("BENCH_OK checksum=%016llx total_ms=%.3f weighted_ms=%.3f k1_astar=%.3f k2_tact=%.3f k3_danger=%.3f k4_plot=%.3f k5_city=%.3f k6_player=%.3f\n",
           checksum, total, mW, m1, m2, m3, m4, m5, m6);

    _aligned_free(g_astarPool);
    return 0;
}
