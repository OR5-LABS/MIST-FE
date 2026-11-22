/* MIST-FE riscv-tests link script: code and data share the unified low memory of
   mist_fe_soc (IMEM_WORDS = 8192 -> 32 KB at 0x0000_0000; the core fetches from it
   and loads/stores to it).  The .tohost section sits at the SoC tohost register
   0x2000_0000 and is stripped from the image (see run_isa.sh). */
OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS
{
  . = 0x00000000;
  .text.init : { *(.text.init) }
  . = ALIGN(0x40);
  .text : { *(.text) *(.text.*) }
  . = ALIGN(0x40);
  .data : { *(.data) *(.data.*) *(.sdata*) *(.rodata*) *(.srodata*) }
  .bss : { *(.bss) *(.bss.*) *(.sbss*) *(COMMON) }
  _end = .;
  ASSERT(_end <= 0x8000, "test image does not fit in the 32 KB MIST-FE low memory")
  . = 0x20000000;
  .tohost : { *(.tohost) }
}
