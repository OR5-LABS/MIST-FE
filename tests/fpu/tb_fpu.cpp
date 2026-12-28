// tb_fpu.cpp - checks the floating-point units against vectors of Berkeley TestFloat
// (generated with the RISC-V rules: canonical NaN, tininess after rounding).
//
//   tb_fpu tf <operation> <rm 0..4>   testfloat_gen output on stdin
//   tb_fpu vec                        stored vectors on stdin: "<operation> <rm> <operands> <result> <flags>"
//   tb_fpu misc <count>               min, max, classify, sign injection against a model
//
// Fused operations: f32_fmadd, f32_fmsub, f32_fnmsub, f32_fnmadd take f32_mulAdd vectors; the
// operand signs are changed so that the expected result still applies.
// FAULT=1 flips one result bit in every 1000th operation; the run must then fail.
#include "Vfpu_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <map>
#include <string>
typedef uint32_t u32;
enum { ADD, SUB, MUL, MIN, MAX, SGNJ, SGNJN, SGNJX, EQ, LT, LE, CLASS, TO_W, TO_WU, FROM_W, FROM_WU, DIV, SQRT, MADD, MSUB, NMADD, NMSUB };
struct Op { int op, n; char kind; };   // n operands; kind f: float result, i: integer or truth value
static const std::map<std::string, Op> OPS = {
  {"f32_add",{ADD,2,'f'}}, {"f32_sub",{SUB,2,'f'}}, {"f32_mul",{MUL,2,'f'}}, {"f32_div",{DIV,2,'f'}}, {"f32_sqrt",{SQRT,1,'f'}},
  {"f32_fmadd",{MADD,3,'f'}}, {"f32_fmsub",{MSUB,3,'f'}}, {"f32_fnmsub",{NMSUB,3,'f'}}, {"f32_fnmadd",{NMADD,3,'f'}},
  {"f32_eq",{EQ,2,'i'}}, {"f32_lt",{LT,2,'i'}}, {"f32_le",{LE,2,'i'}},
  {"f32_to_i32",{TO_W,1,'i'}}, {"f32_to_ui32",{TO_WU,1,'i'}}, {"i32_to_f32",{FROM_W,1,'f'}}, {"ui32_to_f32",{FROM_WU,1,'f'}} };
struct Count { uint64_t n = 0, value = 0, flags = 0; int lmin = 9999, lmax = 0; };
static Vfpu_top *d; static bool fault; static uint64_t nfault, shown;
static u32 rs = 0x1234567; static u32 rnd() { rs ^= rs << 13; rs ^= rs >> 17; rs ^= rs << 5; return rs; }
static void tick() { d->clk = 0; d->eval(); d->clk = 1; d->eval(); }

static int run(int op, int rm, u32 a, u32 b, u32 c, u32 &y, int &f) {   // returns cycles from the start to the result
  int n = 0;
  if (op == DIV || op == SQRT) {
    d->a = a; d->b = b; d->rm = rm; d->is_sqrt = op == SQRT; d->start = 1; tick(); d->start = 0;
    d->a = rnd(); d->b = rnd(); d->rm = rnd() % 5;                      // operands are latched at the start
    for (n = 1; !d->done && n < 500; n++) tick();
    y = d->dy; f = d->dflags;
  } else {
    d->op = op; d->rm = rm; d->a = a; d->b = b; d->c = c; d->load = 1; tick(); d->load = 0; n = d->cycles;
    d->op = rnd() % 22; d->rm = rnd() % 5; d->a = rnd(); d->b = rnd(); d->c = rnd();      // the operands are registered
    for (int i = 1; i < n; i++) tick();                                                   // cycle n: the result is there
    y = d->y; f = d->flags;
  }
  if (fault && ++nfault % 1000 == 0) y ^= 1;
  return n;
}
static void check(const char *name, const Op &o, int rm, const u32 *x, u32 ey, int ef, Count &k) {
  u32 a = x[0], b = o.n > 1 ? x[1] : rnd(), c = o.n > 2 ? x[2] : rnd(), y; int f;
  if (o.op == MSUB || o.op == NMADD) c ^= 0x80000000u;
  if (o.op == NMSUB || o.op == NMADD) a ^= 0x80000000u;
  int n = run(o.op, rm, a, b, c, y, f);
  k.n++; if (n < k.lmin) k.lmin = n; if (n > k.lmax) k.lmax = n;
  if (y != ey) k.value++; else if (f != ef) k.flags++; else return;
  if (shown++ < 3) printf("  %s rm%d a=%08x b=%08x c=%08x got %08x/%02x expected %08x/%02x\n", name, rm, a, b, c, y, f, ey, ef);
}
static bool report(const char *name, int rm, const Count &k) {
  bool ok = k.n && !k.value && !k.flags;
  printf("%s %-11s rm%d vectors %8lu wrong value %lu wrong flags only %lu", ok ? "ok   " : "WRONG", name, rm,
         (unsigned long)k.n, (unsigned long)k.value, (unsigned long)k.flags);
  if (k.lmax) printf(" cycles %d to %d", k.lmin, k.lmax);
  printf("\n"); return ok;
}

static bool tf(const char *name, int rm) {
  auto it = OPS.find(name); if (it == OPS.end()) { printf("unknown operation %s\n", name); return false; }
  char l[128]; Count k;
  while (fgets(l, sizeof l, stdin)) {
    u32 v[5]; char *p = l; for (int i = 0; i < it->second.n + 2; i++) v[i] = strtoul(p, &p, 16);
    check(name, it->second, rm, v, v[it->second.n], v[it->second.n + 1], k);
  }
  return report(name, rm, k);
}
static bool vec() {
  char l[160], name[32]; int rm, used; std::map<std::string, std::map<int, Count>> r; bool ok = true;
  while (fgets(l, sizeof l, stdin)) {
    if (sscanf(l, "%31s %d%n", name, &rm, &used) != 2) continue;
    auto it = OPS.find(name); if (it == OPS.end()) { printf("unknown operation %s\n", name); return false; }
    u32 v[5]; char *p = l + used; for (int i = 0; i < it->second.n + 2; i++) v[i] = strtoul(p, &p, 16);
    check(name, it->second, rm, v, v[it->second.n], v[it->second.n + 1], r[name][rm]);
  }
  for (auto &o : r) for (auto &m : o.second) ok &= report(o.first.c_str(), m.first, m.second);
  return ok && r.size() == OPS.size();
}
static bool misc(long count) {
  static const u32 sp[] = {0, 1, 0x7fffff, 0x800000, 0x3f800000, 0x3f800001, 0x7f7fffff, 0x7f800000, 0x7f800001, 0x7fbfffff, 0x7fc00000, 0x7fffffff};
  static const char *nm[] = {"min", "max", "class", "sgnj", "sgnjn", "sgnjx"}; static const int ops[] = {MIN, MAX, CLASS, SGNJ, SGNJN, SGNJX};
  Count k[6]; bool ok = true;
  for (long i = 0; i < count; i++) {
    u32 a = rnd() & 3 ? sp[rnd() % 12] | (rnd() & 0x80000000u) : rnd(), b = rnd() & 3 ? sp[rnd() % 12] | (rnd() & 0x80000000u) : rnd();
    if (!(rnd() & 7)) b = a;
    int j = i % 6; u32 ma = a & 0x7fffffff, mb = b & 0x7fffffff, e = 0; int f = 0, s = a >> 31;
    bool na = ma > 0x7f800000, nb = mb > 0x7f800000, sna = na && !(a >> 22 & 1), snb = nb && !(b >> 22 & 1);
    switch (ops[j]) {
      case MIN: case MAX: {
        f = (sna || snb) ? 16 : 0;
        int64_t oa = s ? -(int64_t)ma - 1 : ma, ob = b >> 31 ? -(int64_t)mb - 1 : mb;    // orders -0 below +0
        e = na && nb ? 0x7fc00000 : na ? b : nb ? a : (ops[j] == MIN) == (oa < ob) ? a : b; break; }
      case CLASS: e = 1u << (sna ? 8 : na ? 9 : ma == 0x7f800000 ? (s ? 0 : 7) : ma >= 0x800000 ? (s ? 1 : 6) : ma ? (s ? 2 : 5) : (s ? 3 : 4)); break;
      case SGNJ:  e = ma | (b & 0x80000000u); break;
      case SGNJN: e = ma | (~b & 0x80000000u); break;
      case SGNJX: e = a ^ (b & 0x80000000u); break;
    }
    u32 y; int g; run(ops[j], rnd() % 5, a, b, rnd(), y, g); k[j].n++;
    if (y != e) k[j].value++; else if (g != f) k[j].flags++; else continue;
    if (shown++ < 3) printf("  %s a=%08x b=%08x got %08x/%02x expected %08x/%02x\n", nm[j], a, b, y, g, e, f);
  }
  for (int j = 0; j < 6; j++) ok &= report(nm[j], 0, k[j]);
  return ok;
}
int main(int c, char **v) {
  fault = getenv("FAULT"); d = new Vfpu_top; d->rst = 1; d->start = d->load = 0; tick(); tick(); d->rst = 0; tick();
  bool ok = false;
  if (c == 4 && !strcmp(v[1], "tf")) ok = tf(v[2], atoi(v[3]));
  else if (c == 2 && !strcmp(v[1], "vec")) ok = vec();
  else if (c == 3 && !strcmp(v[1], "misc")) ok = misc(atol(v[2]));
  return ok ? 0 : 1;
}
