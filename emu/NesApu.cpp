#include "NesApu.h"
#include <string.h>

namespace nes_apu {

static const uint8_t LENGTH[32] = {
    10, 254, 20, 2, 40, 4, 80, 6, 160, 8, 60, 10, 14, 12, 26, 14,
    12, 16, 24, 18, 48, 20, 96, 22, 192, 24, 72, 26, 16, 28, 32, 30,
};
static const uint8_t DUTY[4][8] = {
    {0, 1, 0, 0, 0, 0, 0, 0},
    {0, 1, 1, 0, 0, 0, 0, 0},
    {0, 1, 1, 1, 1, 0, 0, 0},
    {1, 0, 0, 1, 1, 1, 1, 1},
};
static const uint8_t TRI[32] = {
    15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0,
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
};
static const uint16_t NOISE_PERIOD[16] = {
    4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068,
};
static const double CPU_HZ = 1789773.0;

struct Envelope {
    bool start = false, loop = false, constant = false;
    uint8_t period = 0, divider = 0, decay = 0;
    void quarter() {
        if (start) { start = false; decay = 15; divider = period; return; }
        if (divider) { divider--; return; }
        divider = period;
        if (decay) decay--;
        else if (loop) decay = 15;
    }
    uint8_t volume() const { return constant ? period : decay; }
};

struct Pulse {
    bool ones;              // pulse 1 negates with ones' complement
    bool enabled = false;
    uint8_t duty = 0, seq = 0, length = 0;
    uint16_t timer = 0, period = 0;
    Envelope env;
    bool sweepOn = false, sweepNeg = false, sweepReload = false;
    uint8_t sweepPeriod = 0, sweepShift = 0, sweepDiv = 0;

    uint16_t target() const {
        uint16_t c = period >> sweepShift;
        if (sweepNeg) return (uint16_t)(period - c - (ones ? 1 : 0));
        return (uint16_t)(period + c);
    }
    bool muted() const { return period < 8 || (!sweepNeg && target() > 0x7FF); }
    void tick() {   // every APU cycle (two CPU cycles)
        if (timer == 0) { timer = period; seq = (seq + 1) & 7; }
        else timer--;
    }
    void half() {
        if (length && !env.loop) length--;
        if (sweepDiv == 0 && sweepOn && sweepShift && !muted()) period = target();
        if (sweepDiv == 0 || sweepReload) { sweepDiv = sweepPeriod; sweepReload = false; }
        else sweepDiv--;
    }
    uint8_t out() const {
        if (!length || muted() || !DUTY[duty][seq]) return 0;
        return env.volume();
    }
};

struct Triangle {
    bool enabled = false, control = false, reload = false;
    uint8_t length = 0, linear = 0, linearLoad = 0, seq = 0;
    uint16_t timer = 0, period = 0;
    void tick() {   // every CPU cycle
        if (timer == 0) {
            timer = period;
            if (length && linear && period >= 2) seq = (seq + 1) & 31;
        } else timer--;
    }
    void quarter() {
        if (reload) linear = linearLoad;
        else if (linear) linear--;
        if (!control) reload = false;
    }
    void half() { if (length && !control) length--; }
    uint8_t out() const { return TRI[seq]; }
};

struct Noise {
    bool enabled = false, mode = false;
    uint8_t length = 0;
    uint16_t timer = 0, period = 4, shift = 1;
    Envelope env;
    void tick() {   // every CPU cycle
        if (timer == 0) {
            timer = period;
            uint16_t bit = (uint16_t)((shift ^ (shift >> (mode ? 6 : 1))) & 1);
            shift = (uint16_t)((shift >> 1) | (bit << 14));
        } else timer--;
    }
    void half() { if (length && !env.loop) length--; }
    uint8_t out() const { return (!length || (shift & 1)) ? 0 : env.volume(); }
};

static Pulse    s_p1{true}, s_p2{false};
static Triangle s_tri;
static Noise    s_noise;
static uint8_t  s_dmc = 0;

static bool     s_fiveStep = false;
static uint32_t s_frameCycle = 0;
static bool     s_odd = false;

static uint32_t s_outRate = 44100;
static double   s_cyclesPerSample = CPU_HZ / 44100.0;
static double   s_sampleAcc = 0;
static float    s_sum = 0;
static uint32_t s_sumN = 0;
static float    s_hpPrevIn = 0, s_hpPrevOut = 0;

static int16_t  s_out[4096];
static size_t   s_outN = 0;

static float PULSE_TABLE[31];
static float TND_TABLE[203];

void begin(uint32_t outRate) {
    s_p1 = Pulse{true};
    s_p2 = Pulse{false};
    s_tri = Triangle{};
    s_noise = Noise{};
    s_dmc = 0;
    s_fiveStep = false;
    s_frameCycle = 0;
    s_odd = false;
    s_outRate = outRate ? outRate : 44100;
    s_cyclesPerSample = CPU_HZ / (double)s_outRate;
    s_sampleAcc = 0;
    s_sum = 0;
    s_sumN = 0;
    s_hpPrevIn = s_hpPrevOut = 0;
    s_outN = 0;
    PULSE_TABLE[0] = 0;
    for (int i = 1; i < 31; i++) PULSE_TABLE[i] = 95.52f / (8128.0f / (float)i + 100.0f);
    TND_TABLE[0] = 0;
    for (int i = 1; i < 203; i++) TND_TABLE[i] = 163.67f / (24329.0f / (float)i + 100.0f);
}

static void quarterFrame() {
    s_p1.env.quarter();
    s_p2.env.quarter();
    s_noise.env.quarter();
    s_tri.quarter();
}
static void halfFrame() {
    s_p1.half();
    s_p2.half();
    s_tri.half();
    s_noise.half();
}

static void writePulse(Pulse &p, uint16_t reg, uint8_t v) {
    switch (reg) {
        case 0:
            p.duty = v >> 6;
            p.env.loop = (v & 0x20) != 0;
            p.env.constant = (v & 0x10) != 0;
            p.env.period = v & 0x0F;
            break;
        case 1:
            p.sweepOn = (v & 0x80) != 0;
            p.sweepPeriod = (v >> 4) & 7;
            p.sweepNeg = (v & 0x08) != 0;
            p.sweepShift = v & 7;
            p.sweepReload = true;
            break;
        case 2:
            p.period = (uint16_t)((p.period & 0x700) | v);
            break;
        case 3:
            p.period = (uint16_t)((p.period & 0xFF) | ((v & 7) << 8));
            if (p.enabled) p.length = LENGTH[v >> 3];
            p.seq = 0;
            p.env.start = true;
            break;
    }
}

void write(uint16_t addr, uint8_t v) {
    if (addr >= 0x4000 && addr <= 0x4003) { writePulse(s_p1, addr - 0x4000, v); return; }
    if (addr >= 0x4004 && addr <= 0x4007) { writePulse(s_p2, addr - 0x4004, v); return; }
    switch (addr) {
        case 0x4008:
            s_tri.control = (v & 0x80) != 0;
            s_tri.linearLoad = v & 0x7F;
            break;
        case 0x400A:
            s_tri.period = (uint16_t)((s_tri.period & 0x700) | v);
            break;
        case 0x400B:
            s_tri.period = (uint16_t)((s_tri.period & 0xFF) | ((v & 7) << 8));
            if (s_tri.enabled) s_tri.length = LENGTH[v >> 3];
            s_tri.reload = true;
            break;
        case 0x400C:
            s_noise.env.loop = (v & 0x20) != 0;
            s_noise.env.constant = (v & 0x10) != 0;
            s_noise.env.period = v & 0x0F;
            break;
        case 0x400E:
            s_noise.mode = (v & 0x80) != 0;
            s_noise.period = NOISE_PERIOD[v & 0x0F];
            break;
        case 0x400F:
            if (s_noise.enabled) s_noise.length = LENGTH[v >> 3];
            s_noise.env.start = true;
            break;
        case 0x4011:
            s_dmc = v & 0x7F;
            break;
        case 0x4015:
            s_p1.enabled = (v & 1) != 0;    if (!s_p1.enabled) s_p1.length = 0;
            s_p2.enabled = (v & 2) != 0;    if (!s_p2.enabled) s_p2.length = 0;
            s_tri.enabled = (v & 4) != 0;   if (!s_tri.enabled) s_tri.length = 0;
            s_noise.enabled = (v & 8) != 0; if (!s_noise.enabled) s_noise.length = 0;
            break;
        case 0x4017:
            s_fiveStep = (v & 0x80) != 0;
            s_frameCycle = 0;
            if (s_fiveStep) { quarterFrame(); halfFrame(); }
            break;
        default:
            break;   // $4009, $400D, $4010, $4012, $4013: DMC playback not emulated
    }
}

uint8_t readStatus() {
    return (uint8_t)((s_p1.length ? 1 : 0) | (s_p2.length ? 2 : 0) |
                     (s_tri.length ? 4 : 0) | (s_noise.length ? 8 : 0));
}

static inline float mix() {
    float p = PULSE_TABLE[s_p1.out() + s_p2.out()];
    float t = TND_TABLE[3 * s_tri.out() + 2 * s_noise.out() + s_dmc];
    return p + t;
}

static void emit(float v) {
    // One-pole high-pass (about 37 Hz at 44.1 kHz) removes the DC offset.
    float out = v - s_hpPrevIn + 0.995f * s_hpPrevOut;
    s_hpPrevIn = v;
    s_hpPrevOut = out;
    float s = out * 32767.0f;
    if (s > 32767.0f) s = 32767.0f;
    if (s < -32768.0f) s = -32768.0f;
    if (s_outN < sizeof(s_out) / sizeof(s_out[0])) s_out[s_outN++] = (int16_t)s;
}

void clock(int cpuCycles) {
    for (int c = 0; c < cpuCycles; c++) {
        s_tri.tick();
        s_noise.tick();
        s_odd = !s_odd;
        if (s_odd) { s_p1.tick(); s_p2.tick(); }

        s_frameCycle++;
        if (!s_fiveStep) {
            switch (s_frameCycle) {
                case 7457: quarterFrame(); break;
                case 14913: quarterFrame(); halfFrame(); break;
                case 22371: quarterFrame(); break;
                case 29829: quarterFrame(); halfFrame(); break;
                case 29830: s_frameCycle = 0; break;
            }
        } else {
            switch (s_frameCycle) {
                case 7457: quarterFrame(); break;
                case 14913: quarterFrame(); halfFrame(); break;
                case 22371: quarterFrame(); break;
                case 37281: quarterFrame(); halfFrame(); break;
                case 37282: s_frameCycle = 0; break;
            }
        }

        s_sum += mix();
        s_sumN++;
        s_sampleAcc += 1.0;
        if (s_sampleAcc >= s_cyclesPerSample) {
            s_sampleAcc -= s_cyclesPerSample;
            emit(s_sum / (float)s_sumN);
            s_sum = 0;
            s_sumN = 0;
        }
    }
}

size_t take(int16_t *out, size_t max) {
    size_t n = s_outN < max ? s_outN : max;
    memcpy(out, s_out, n * sizeof(int16_t));
    s_outN = 0;
    return n;
}

}  // namespace nes_apu
