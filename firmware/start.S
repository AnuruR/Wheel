/*
 * start.S - WHEEL reset entry point
 *
 * PicoRV32 resets to 0x0000_0000 (PROGADDR_RESET). We:
 *   1. set up the stack pointer (top of RAM, from linker.ld),
 *   2. copy initialised .data from its load address in ROM to RAM,
 *   3. zero .bss,
 *   4. call main(); if main ever returns, spin forever.
 */
    .section .text.start, "ax"
    .globl  _start
_start:
    la      sp, _stack_top

    /* copy .data: ROM [_sidata] -> RAM [_sdata, _edata) */
    la      a0, _sidata
    la      a1, _sdata
    la      a2, _edata
1:  bgeu    a1, a2, 2f
    lw      t0, 0(a0)
    sw      t0, 0(a1)
    addi    a0, a0, 4
    addi    a1, a1, 4
    j       1b

    /* zero .bss: [_sbss, _ebss) */
2:  la      a0, _sbss
    la      a1, _ebss
3:  bgeu    a0, a1, 4f
    sw      zero, 0(a0)
    addi    a0, a0, 4
    j       3b

4:  call    main
5:  j       5b
