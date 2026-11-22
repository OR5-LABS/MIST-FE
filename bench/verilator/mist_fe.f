// Verilator command file for MIST-FE benchmark model
--cc
--exe
--build
--timing
-O2
--public-flat-rw
-CFLAGS "-O2 -std=c++17"
--top-module bench_top
+incdir+../rtl/common
+incdir+../rtl
-Wno-lint
-Wno-UNOPTFLAT
-Wno-fatal
