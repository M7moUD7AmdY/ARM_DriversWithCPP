# Project Review

Review of commit `7a223fb` (branch `main`).
Severity: **C** = critical (wrong behaviour on hardware or build break),
**D** = design/robustness, **H** = housekeeping.

## Summary

The layering (Platform → Services → MCAL → App) is clean, and it is a good
basis for growing the driver set. `constexpr` memory maps, strongly-typed enums
and a single `volatile` register wrapper are all good choices for embedded C++.

At commit `7a223fb`, **the demo could not blink an LED**: the GPIOC clock was
never enabled (C-1), the code drove the wrong pin (C-4), and the startup code
skipped C/C++ runtime initialisation (C-2). These, together with C-3 and H-1,
have been fixed in the working tree. The fix sections below are kept as a
record of what changed and why. The D-n and remaining H-n items are still open.

| ID | Severity | Location | Issue | Status |
|----|----------|----------|-------|--------|
| C-1 | Critical | [GPIO.cpp:71-74](../MCAL/GPIO/GPIO.cpp#L71-L74), [RCC.cpp:10-14](../MCAL/RCC/RCC.cpp#L10-L14) | Port clock is never enabled | ✅ Fixed |
| C-2 | Critical | [startup_stm32f103rc.s:45-53](../startup/startup_stm32f103rc.s#L45-L53) | No `.data` copy, `.bss` zeroing or C++ constructors | ✅ Fixed |
| C-3 | Critical (latent) | [GPIO.hpp:109](../MCAL/GPIO/GPIO.hpp#L109) | `WritePin` is declared but not defined | ✅ Fixed |
| C-4 | Critical (demo) | [main.cpp:18-28](../main.cpp#L18-L28) | Comment says PC13, code uses PIN1 | ✅ Fixed |
| D-1 | Design | [GPIO.cpp:96-106](../MCAL/GPIO/GPIO.cpp#L96-L106) | `\|=` on write-only BSRR/BRR | Open |
| D-2 | Design | [GPIO.cpp:9-64](../MCAL/GPIO/GPIO.cpp#L9-L64) | `Init` has no default case and ports D–G are missing | Open |
| D-3 | Design | [RCC.cpp:4-7](../MCAL/RCC/RCC.cpp#L4-L7) | `RCC_InitSysClock` is empty | Open |
| D-4 | Design | [RCC.cpp:2,23](../MCAL/RCC/RCC.cpp#L23) | RCC depends on GPIO because of explicit instantiation | Open |
| D-5 | Design | [CMakeLists.txt](../CMakeLists.txt) | No `-O`, `-g`, warnings, `-fno-exceptions`/`-fno-rtti` | Open |
| D-6 | Design | [STM32F103RCT6_FLASH.ld:8-12](../linker/STM32F103RCT6_FLASH.ld#L8-L12) | Memory sizes do not match the RC part | Open |
| D-7 | Design | [startup_stm32f103rc.s:36-38](../startup/startup_stm32f103rc.s#L36-L38) | IRQ vectors cannot be overridden | Open |
| D-8 | Design | [Bit_Math.hpp](../Services/Bit_Math.hpp) | `Register32` API mixes bit indices and masks | Open |
| H-1 | Housekeeping | `build/`, `MCAL/GPIO/.vscode/` | Generated and machine-specific files are committed | ✅ Fixed |
| H-2 | Housekeeping | [README.md](../README.md) | README describes HAL/LL and drivers that do not exist | Open |
| H-3 | Housekeeping | various | Small cleanups | Open |

---

## Critical

### C-1: Port clock is never enabled — ✅ fixed

```cpp
int GPIO::GetBit() const
{
    return GPIOport.RCC_reg;   // ← returns the register ADDRESS (0x40021018)
}
```

`RCC_Enable_clock` then calls `Register32::set(0x40021018)`, which evaluates
`1UL << 0x40021018`. That is undefined behaviour in C++, and it certainly does
not set `IOPCEN` (bit 4). Without the clock, every GPIOC register write is
ignored, so the LED never changes.

There is a **second** mismatch underneath. Even `return GPIOport.RCC_bit;` would
be wrong, because `RCC_bit` holds the **mask** `1<<4` (= 16), while
`Register32::set()` expects the **bit index** 4. That call would set bit 16.

**Fix (minimal):**

```cpp
// GPIO.hpp
uint32_t GetBit() const;

// GPIO.cpp
uint32_t GPIO::GetBit() const
{
    return GPIOport.RCC_bit;
}

// RCC.cpp: the platform constants are masks, so OR them in directly
Register32 r(peripheral.GetReg());
r.modify(peripheral.GetBit(), peripheral.GetBit());   // enable
r.modify(peripheral.GetBit(), 0);                     // disable
```

You can also store bit indices in the platform files instead. Whichever you
choose, use one convention everywhere (see D-8).

### C-2: Startup does not initialise the C/C++ runtime — ✅ fixed

`Reset_Handler` sets SP and calls `main`. It skips three things:

1. Copying `.data` from `_sidata` (flash) to `_sdata.._edata` (RAM). The map
   already has 0x430 bytes of `.data` (newlib's `impure_data`), and every
   initialised global such as `int x = 5;` will hold garbage.
2. Zeroing `.bss` (`_sbss.._ebss`). Variables that should start at zero will
   start with random values.
3. Running `__libc_init_array()`, which calls the **C++ constructors of global
   objects**. A global `GPIO led;` would never be constructed.

**Fix:**

```asm
Reset_Handler:
    ldr   r0, =_estack
    mov   sp, r0

    /* copy .data */
    ldr   r0, =_sdata
    ldr   r1, =_edata
    ldr   r2, =_sidata
1:  cmp   r0, r1
    ittt  lt
    ldrlt r3, [r2], #4
    strlt r3, [r0], #4
    blt   1b

    /* zero .bss */
    ldr   r0, =_sbss
    ldr   r1, =_ebss
    movs  r2, #0
2:  cmp   r0, r1
    itt   lt
    strlt r2, [r0], #4
    blt   2b

    bl    __libc_init_array      /* C++ static constructors */
    bl    main
Loop:
    b     Loop
```

Add the matching sections to the linker script, inside FLASH after `.ARM.exidx`:

```ld
.preinit_array : { PROVIDE_HIDDEN(__preinit_array_start = .); KEEP(*(.preinit_array*)) PROVIDE_HIDDEN(__preinit_array_end = .); } > FLASH
.init_array    : { PROVIDE_HIDDEN(__init_array_start = .);    KEEP(*(SORT(.init_array.*))) KEEP(*(.init_array*)) PROVIDE_HIDDEN(__init_array_end = .); } > FLASH
.fini_array    : { PROVIDE_HIDDEN(__fini_array_start = .);    KEEP(*(SORT(.fini_array.*))) KEEP(*(.fini_array*)) PROVIDE_HIDDEN(__fini_array_end = .); } > FLASH
```

Because of `-nostartfiles`, `__libc_init_array` also calls `_init`. Either
provide an empty `extern "C" void _init(void) {}` or link `crti.o`/`crtn.o`.

### C-3: `WritePin` is declared but not defined — ✅ fixed

Any call to it fails at link time. Implement it:

```cpp
void GPIO::WritePin(Pin_t Pin, PinState State)
{
    const uint32_t mask = 1UL << static_cast<uint32_t>(Pin);
    Register32(State == PinState::High ? GPIOport.BSRR : GPIOport.BRR).write(mask);
}
```

### C-4: Demo drives PIN1, but the LED is on PC13 — ✅ fixed

`main.cpp` says *"Configure PC13"* and *"Blue Pill LED"* but passes
`Pin_t::PIN1`. Use `Pin_t::PIN13`. Note that PC13 is configured through
**CRH**, so this change also exercises the CRH branch of `SetMode`.

---

## Design

### D-1: Read-modify-write on write-only registers

`SetPin` and `ClearPin` call `Register32::set()`, which performs `*reg |= bit`.
`BSRR` and `BRR` are write-only and read as 0, so the result is correct, but
the code issues an unnecessary bus read and hides how the register works. Use
`write(1UL << pin)` instead. That is a single store, and it is atomic with
respect to interrupts.

### D-2: `Init` with no default case, and the incomplete port list

If `Init` receives a port value it does not handle, the descriptor stays all
zeros. The next `SetMode` then writes to address `0x0` (flash alias), and the
result is silent corruption or a fault. Add a `default:` branch that asserts or
traps. `GPIOD`–`GPIOG` have base addresses but no register namespaces and no
`Port_t` values.

You could also drop the 6 stored addresses and compute them:
`base + OFFSET`. Then `GPIO` stores one `uintptr_t base` plus the RCC bit, and
the three near-identical `case` blocks disappear.

### D-3: `RCC_InitSysClock` is empty

The MCU runs on the 8 MHz HSI. That is fine for blinking an LED, but the
function name promises more. Either implement HSE → PLL ×9 = 72 MHz, which
requires setting `FLASH_ACR` latency to 2 wait states **before** switching, or
rename the function or remove it until it is implemented.

### D-4: Explicit template instantiation couples RCC to every driver

`RCC.cpp` must `#include "GPIO.hpp"` and contain `template class RCC<GPIO>;`,
and it must be edited again for every new peripheral. Move the three function
bodies into `RCC.hpp`. Templates are normally defined in headers, which also
lets the compiler inline them. `RCC.cpp` then goes away.

You could also ask whether `RCC` needs to be a template at all. Clock gating
needs only `(register, mask)`, so a plain `static void enable(uintptr_t reg,
uint32_t mask)` would do, with each driver's `Init()` calling it. Then the
user cannot forget to enable the clock.

### D-5: Compiler and linker flags

There is no `CMAKE_BUILD_TYPE`, so there is no optimisation and no debug info.
Warnings are off; with `-Wall -Wextra` you would get a warning for unused
parameters in `syscalls.cpp`, and other warnings might catch C-1. Without
`-fno-exceptions -fno-rtti`, C++ adds unwind tables (the 0xD8-byte
`.ARM.exidx` in the map). `--specs=nano.specs` would shrink newlib. See
[BUILD_SYSTEM.md §5.2](BUILD_SYSTEM.md#52-recommended-additions) for a
drop-in block.

The toolchain file must also be passed by hand on the command line. Set
`CMAKE_TOOLCHAIN_FILE` in `CMakeLists.txt` (before `project()`) or add a
`CMakePresets.json`.

### D-6: Memory sizes do not match the target

The startup file, linker-script name and `STM32F103xC` all refer to the **RC**
part (256 KiB flash, 48 KiB RAM). The `MEMORY` block declares 64 KiB/20 KiB,
the sizes of the **C8** Blue Pill, and the comment in `main.cpp` mentions the
Blue Pill. Choose one board, then name the files and set the sizes to match.
A 64K/20K layout runs on an RC (as a subset), but an RC layout does not run
on a C8.

### D-7: Device IRQ vectors cannot be overridden

The 60 IRQ slots are emitted as `.rept 60 / .word Default_Handler`, so a
`USART1_IRQHandler` you write is never placed in the table. Emit named weak
symbols for each IRQ (`WWDG_IRQHandler`, `PVD_IRQHandler`, …), as the core
exceptions already have. You need them before EXTI, UART or Timer drivers can
use interrupts.

### D-8: `Register32` mixes bit indices and masks

`set/clear/read` take a **bit index**, `modify` takes a **mask**, and every
`*_Bits` constant in the Platform layer is a **mask**. This mismatch caused
C-1. Suggestions:

- Rename the index-based methods to make the unit explicit (`setBit(n)`), or
  make them all mask-based (`setMask(m)`).
- Mark the constructor `explicit`, and possibly `constexpr`.
- Consider a type-safe register template,
  `template<uintptr_t Addr> struct Reg { static void set(uint32_t m) {...} };`.
  It inlines to a single `str` instruction and cannot be given a wrong address
  at run time.

---

## Housekeeping

### H-1: Generated and machine-specific files in git — ✅ fixed

`build/` (objects, ELF, `CMakeCache.txt` with `D:/Arm_Drivers/...` paths) and
`MCAL/GPIO/.vscode/` (MinGW host debugger config) are committed. Add a
`.gitignore`:

```gitignore
build/
**/.vscode/
*.obj
*.o
*.elf
*.map
```

and run `git rm -r --cached build MCAL/GPIO/.vscode`.

### H-2: README does not match the code

The README says the drivers use *STM32 HAL/LL internally* and lists 13 drivers
plus `Examples/` and `Tests/`. The code is pure register-level, and only GPIO
and RCC exist. The README also names files `Gpio.hpp`, while the code uses
`GPIO.hpp`. Mark the unbuilt drivers as a roadmap and link the `docs/` folder.

### H-3: Small cleanups

- `include_directories` lists `HAL/`, which does not exist. Sources use
  `../../` relative includes even though include paths are configured; pick one
  style, preferably `#include "GPIO.hpp"`.
- `PinMode` enum is unused.
- `Bit_Math.hpp` uses `#ifndef` guards while all other headers use `#pragma once`.
- `GPIO::GetBit()` returns `int`, while the field is `uint32_t`.
- The `GPIO` object in `main.cpp` is named `GPIOC`, the same as the enum value
  `Port_t::GPIOC` and the namespace `GPIOReg::GPIOC`. It compiles, but it is
  confusing; call it `led` or `portC`.
- `syscalls.cpp` parameters are unused. Omit their names to silence `-Wextra`.
- Busy-wait delays depend on clock speed and optimisation level. A SysTick-based
  `delay_ms` would be a natural next driver.

---

## Suggested order of work

1. C-1, C-4: the LED blinks.
2. C-2: the runtime is correct, and globals and constructors work.
3. D-5, H-1: reproducible builds with warnings and debug info.
4. C-3, D-1, D-2, D-8: GPIO API is complete and safe.
5. D-4, D-3: RCC cleanup and a 72 MHz clock.
6. D-6, D-7: board selection, and interrupt-capable vector table before adding EXTI/UART.
