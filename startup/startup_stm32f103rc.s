.syntax unified
.cpu cortex-m3
.thumb

.global g_pfnVectors
.global Reset_Handler
.global Default_Handler

.extern main

.section .isr_vector,"a",%progbits
.type g_pfnVectors, %object

g_pfnVectors:

    .word _estack
    .word Reset_Handler

    .word NMI_Handler
    .word HardFault_Handler
    .word MemManage_Handler
    .word BusFault_Handler
    .word UsageFault_Handler

    .word 0
    .word 0
    .word 0
    .word 0

    .word SVC_Handler
    .word DebugMon_Handler
    .word 0
    .word PendSV_Handler
    .word SysTick_Handler

    .rept 60
    .word Default_Handler
    .endr

.size g_pfnVectors, .-g_pfnVectors

.section .text.Reset_Handler
.type Reset_Handler, %function

Reset_Handler:

    ldr r0, =_estack
    mov sp, r0

    /* Copy .data initial values from FLASH (_sidata) to RAM (_sdata.._edata) */
    ldr r0, =_sdata
    ldr r1, =_edata
    ldr r2, =_sidata
    b   CopyDataCheck
CopyDataLoop:
    ldr r3, [r2], #4
    str r3, [r0], #4
CopyDataCheck:
    cmp r0, r1
    bcc CopyDataLoop

    /* Zero .bss (_sbss.._ebss) */
    ldr r0, =_sbss
    ldr r1, =_ebss
    movs r2, #0
    b   ZeroBssCheck
ZeroBssLoop:
    str r2, [r0], #4
ZeroBssCheck:
    cmp r0, r1
    bcc ZeroBssLoop

    /* Run C++ static constructors (.preinit_array / .init_array) */
    bl __libc_init_array

    bl main

Loop:
    b Loop

.size Reset_Handler, .-Reset_Handler

.section .text.Default_Handler
.type Default_Handler, %function

Default_Handler:

Infinite_Loop:
    b Infinite_Loop

.size Default_Handler, .-Default_Handler

.weak NMI_Handler
.thumb_set NMI_Handler, Default_Handler

.weak HardFault_Handler
.thumb_set HardFault_Handler, Default_Handler

.weak MemManage_Handler
.thumb_set MemManage_Handler, Default_Handler

.weak BusFault_Handler
.thumb_set BusFault_Handler, Default_Handler

.weak UsageFault_Handler
.thumb_set UsageFault_Handler, Default_Handler

.weak SVC_Handler
.thumb_set SVC_Handler, Default_Handler

.weak DebugMon_Handler
.thumb_set DebugMon_Handler, Default_Handler

.weak PendSV_Handler
.thumb_set PendSV_Handler, Default_Handler

.weak SysTick_Handler
.thumb_set SysTick_Handler, Default_Handler