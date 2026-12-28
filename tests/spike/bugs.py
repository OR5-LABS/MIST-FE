#!/usr/bin/env python3
"""bugs.py <spike source> <spike build> <work dir> [jobs] [number ...]

Plants one bug at a time in a copy of the RTL and runs the checks until one of them notices it:
  fpu    the stored TestFloat vectors            spike  random programs without and with wait states
  priv   build.sh privtest (needs RISC-V GCC)    debug  build.sh debug
Bug 0 is the unchanged RTL: every check must pass. Exit code 0 only if that holds and every bug is found.
"""
import os, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
S, B, W = map(os.path.abspath, sys.argv[1:4]); J = int(sys.argv[4]) if len(sys.argv) > 4 else 2; only = [int(x) for x in sys.argv[5:]]
R = os.path.abspath(os.path.dirname(os.path.abspath(__file__)) + "/../..")
FPU, FP, CORE, CSR, DEC, TOP = "rtl/mist_fe_fpu.sv", "rtl/mist_fe_fp.sv", "shared/mist_es/rtl/mist_es_core.sv", "shared/mist_es/rtl/mist_es_csr.sv", "shared/mist_es/rtl/mist_es_decode.sv", "rtl/mist_fe_core.sv"
BUGS = [
 ("no bug", None, "", ""),
 ("bits shifted out by more than the frame are lost", FPU, "st2  <= far1 ? (|lo)", "st2  <= far1 ? 1'b0"),
 ("normalisation goes below the subnormal exponent", FPU, "nsh <= (lim < {5'b0, lz}) ? lim[5:0] : lz;", "nsh <= lz;"),
 ("subtraction ignores the bits shifted out", FPU, "{yx, sub & ~st2}", "{yx, sub}"),
 ("exact zero is +0 also when rounding down", FPU, "(sub & ~is_i2f) ? (rm == 3'd2) : sr", "(sub & ~is_i2f) ? 1'b0 : sr"),
 ("2^32 converts to an integer without a flag", FPU, "k_big <= (ua.e > 10'd158)", "k_big <= (ua.e > 10'd159)"),
 ("inf - inf is not invalid", FPU, "inf_x0 | (~any_nan & p_inf & ud.inf & (sp ^ ud.sgn))", "inf_x0"),
 ("result taken one cycle early", FPU, "FNMSUB: fp_cycles = 3'd6;", "FNMSUB: fp_cycles = 3'd5;"),
 ("flags replace the old ones", FP, "fflags <= fflags | fl;", "fflags <= fl;"),
 ("rounding mode 5 is accepted", FP, "(d_rm && rm_eff > 3'd4)", "(d_rm && rm_eff > 3'd5)"),
 ("a new flag alone does not make FS dirty", FP, " || (fl_v && |(fl & ~fflags))", ""),
 ("FS = Off does not stop the FPU", FP, "q_ill <= d_ill || fs_off ||", "q_ill <= d_ill ||"),
 ("CSRRC of fcsr toggles bits", FP, "(cr & ~csrc)", "(cr ^ csrc)"),
 ("FLW does not make FS dirty", FP, "(wr_fwe && !dbg_halted) || ", "(wr_fwe && !dbg_halted && !instr[2]) || "),
 ("FSW stores the integer register", CORE, "(FPU && instr[3:2] == 2'b01) ? fp_rs2", "(FPU && instr[3:2] == 2'b01 && !mis) ? fp_rs2"),
 ("a branch that is not taken can trap for its target", CORE, "(d_is_branch && br_taken && imm_b[1])", "(d_is_branch && imm_b[1])"),
 ("an illegal F instruction writes its f register", CORE, "FPU && commit && !trap && ((d_is_fp", "FPU && commit && ((d_is_fp"),
 ("FLW and FSW work with FS = Off", DEC, "else if (FPU && !fs_off && instr", "else if (FPU && instr"),
 ("mepc keeps bit 1", CSR, "&& (RVC || xr_wa != 3'd1),", ","),
 ("a write to mhpmcounterh does not replace the count", CSR, "64'(!(we_l[i] | we_h[i]) &&", "64'(!we_l[i] &&"),
 ("the debugger reads x instead of f registers", TOP, "(!dbg_ar_csr && dbg_ar_regno[5]) ? dbg_fpr", "(!dbg_ar_csr && dbg_ar_regno[6]) ? dbg_fpr"),
 ("a debugger write to f0 is lost", CORE, "(dbg_ar_regno[4:0] == 5'd0 && !dbg_fpr ? 32'd0", "(dbg_ar_regno[4:0] == 5'd0 ? 32'd0"),
]
def run(i):
    name, f, a, b = BUGS[i]; D = f"{W}/b{i}"; shutil.rmtree(D, ignore_errors=True); os.makedirs(D)
    for d in ("rtl", "shared", "tests", "tb", "sw", "programs", "build.sh"): (shutil.copytree if os.path.isdir(f"{R}/{d}") else shutil.copy)(f"{R}/{d}", f"{D}/{d}")
    if f:
        s = open(f"{D}/{f}").read(); assert s.count(a) == 1, (i, name, s.count(a)); open(f"{D}/{f}", "w").write(s.replace(a, b))
    env = dict(os.environ, OBJCACHE="", OBJ=f"{D}/o_fpu"); env.pop("KEEP", None); found = []
    def step(n, cmd):
        with open(f"{D}/{n}.log", "w") as o: rc = subprocess.run(cmd, cwd=D, env=env, stdout=o, stderr=o).returncode
        if rc:
            t = [l.strip() for l in open(f"{D}/{n}.log", errors="replace") if any(k in l for k in ("DIFFERENCE", "WRONG", "FAIL"))]; found.append(f"{n}: {t[0][:110] if t else 'no verdict line, exit ' + str(rc)}")
        return rc != 0
    for n, c in (("fpu", ["bash", "tests/fpu/run.sh"]), ("spike", ["bash", "tests/spike/run.sh", S, B, f"{D}/sp", "1", "60", "5000"]), ("priv", ["bash", "build.sh", "privtest"]), ("debug", ["bash", "build.sh", "debug"])):
        if step(n, c): break
    ok = bool(found) == (f is not None) and not any("no verdict" in x for x in found)
    print(f"{'ok     ' if ok else 'PROBLEM'} {i:2d} {name}: {found[0] if found else 'nothing found'}", flush=True)
    shutil.rmtree(D, ignore_errors=True) if ok else None
    return ok
L = only or range(len(BUGS))
with ThreadPoolExecutor(J) as ex: r = list(ex.map(run, L))
print(f"{sum(r)} of {len(r)} as expected"); sys.exit(0 if all(r) else 1)
