    .section .text.init, "ax", @progbits
    .global _start
    .type _start, @function

_start:
    .option push
    .option norelax
    la gp, __global_pointer$
    .option pop

    la sp, __stack_top

    .option push
    .option arch, +zicsr
    la t0, trap_loop
    csrw mtvec, t0
    .option pop

    la t0, __data_load
    la t1, __data_start
    la t2, __data_end
1:  bgeu t1, t2, 2f
    lw t3, 0(t0)
    sw t3, 0(t1)
    addi t0, t0, 4
    addi t1, t1, 4
    j 1b

    /* Zero .bss and the stack. Zeroing the stack too makes every run start
       from the same memory; in simulation, uninitialised DMEM reads as X,
       and code that loads a whole word around a byte field it wrote (as GNAT
       does for small records) would otherwise see X. Nothing uses the stack
       before main. */
2:  la t0, __bss_start
    la t1, __stack_top
3:  bgeu t0, t1, 4f
    sw zero, 0(t0)
    addi t0, t0, 4
    j 3b

4:  call main

5:  j 5b
    .balign 4

trap_loop:
    j trap_loop