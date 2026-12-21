# API Reference

This page covers every public type and function in the project, grouped by layer.
Each function lists its signature, what it does at register level, and any
known issues. Issue IDs (C-n, D-n) refer to [REVIEW.md](REVIEW.md).

- [1. Services — `Register32`](#1-services--register32)
- [2. MCAL — `GPIO`](#2-mcal--gpio)
- [3. MCAL — `RCC<T>`](#3-mcal--rcct)
- [4. Platform — memory maps](#4-platform--memory-maps)
- [5. Services — syscalls](#5-services--syscalls)
- [6. Startup symbols](#6-startup-symbols)
- [7. Usage example](#7-usage-example)

---

## 1. Services — `Register32`

File: [Services/Bit_Math.hpp](../Services/Bit_Math.hpp)

A lightweight wrapper around one 32-bit memory-mapped register. It is created
on the stack inside driver functions, and every access goes through a
`volatile uint32_t*`.

| Function | Effect | Notes |
|----------|--------|-------|
| `Register32(uintptr_t Address)` | Stores `Address` as a `volatile uint32_t*` | Not `explicit`, so an integer converts to it implicitly |
| `void set(uint32_t Bit)` | `*Address \|= (1 << Bit)` | Read-modify-write. `Bit` is a **bit index** (0–31), not a mask |
| `void clear(uint32_t Bit)` | `*Address &= ~(1 << Bit)` | Read-modify-write. Takes a bit index |
| `bool read(uint32_t Bit) const` | `(*Address & (1 << Bit)) != 0` | Takes a bit index |
| `void write(uint32_t Value)` | `*Address = Value` | Plain store. Use this for write-only registers such as `BSRR`/`BRR` |
| `void modify(uint32_t Mask, uint32_t Value)` | `*Address = (*Address & ~Mask) \| (Value & Mask)` | Updates a bit-field |

> ⚠ `Bit >= 32` is undefined behaviour in C++. The class does not check for it.

---

## 2. MCAL — `GPIO`

Files: [MCAL/GPIO/GPIO.hpp](../MCAL/GPIO/GPIO.hpp), [MCAL/GPIO/GPIO.cpp](../MCAL/GPIO/GPIO.cpp)

### 2.1 Types

#### `struct GPIO_t`: port descriptor

| Field | Type | Meaning |
|-------|------|---------|
| `RCC_reg` | `uintptr_t` | Address of the RCC enable register for this port (`RCC_APB2ENR`) |
| `RCC_bit` | `uint32_t`  | Enable bit **as a mask**, e.g. `IOPCEN = 1<<4` |
| `CRL`, `CRH` | `uintptr_t` | Configuration registers, low (pins 0–7) and high (pins 8–15) |
| `IDR` | `uintptr_t` | Input data register |
| `ODR` | `uintptr_t` | Output data register |
| `BSRR` | `uintptr_t` | Bit set/reset register |
| `BRR` | `uintptr_t` | Bit reset register |

#### `enum class Port_t : uint8_t`
`GPIOA = 0`, `GPIOB`, `GPIOC`

#### `enum class Pin_t : uint8_t`
`PIN0 = 0` … `PIN15`. The value is the bit index.

#### `enum class PinState : uint8_t`
`Low = 0`, `High`

#### `enum class PinMode : uint8_t`
`Input = 0`, `Output`. Declared but **not used** anywhere.

#### `enum class GPIO_Mode : uint8_t`: CNF:MODE nibble written to CRL/CRH

| Enumerator | Bits | Enumerator | Bits |
|------------|------|------------|------|
| `Input_Analog`       | `0000` | `Input_PullUpDown`   | `1000` |
| `Output_PP_10MHz`    | `0001` | `Alternate_PP_10MHz` | `1001` |
| `Output_PP_2MHz`     | `0010` | `Alternate_PP_2MHz`  | `1010` |
| `Output_PP_50MHz`    | `0011` | `Alternate_PP_50MHz` | `1011` |
| `Input_Floating`     | `0100` | `Alternate_OD_10MHz` | `1101` |
| `Output_OD_10MHz`    | `0101` | `Alternate_OD_2MHz`  | `1110` |
| `Output_OD_2MHz`     | `0110` | `Alternate_OD_50MHz` | `1111` |
| `Output_OD_50MHz`    | `0111` | | |

For `Input_PullUpDown`, the pull direction is selected by the ODR bit: 1 = pull-up,
0 = pull-down. Call `SetPin` or `ClearPin` after `SetMode` to choose it.

### 2.2 Member functions

#### `GPIO::GPIO()`
[GPIO.cpp:5](../MCAL/GPIO/GPIO.cpp#L5)
Zero-initialises the descriptor. Does not access hardware.

#### `void GPIO::Init(Port_t port)`
[GPIO.cpp:9](../MCAL/GPIO/GPIO.cpp#L9)
Fills `GPIOport` with the RCC and register addresses of the selected port.
**Does not access hardware**: it neither enables the clock nor configures pins.
If `port` has a value outside the enum, the descriptor stays zeroed, and a
later call then writes to address `0x0`.

#### `uintptr_t GPIO::GetReg() const`
[GPIO.cpp:66](../MCAL/GPIO/GPIO.cpp#L66)
Returns `RCC_reg`, the RCC enable-register address. `RCC<T>` uses it.

#### `uint32_t GPIO::GetBit() const`
[GPIO.cpp:71](../MCAL/GPIO/GPIO.cpp#L71)
Returns `RCC_bit`, the RCC enable bit **as a mask** (for example `IOPCEN = 1 << 4`).
`RCC<T>` uses it.

#### `void GPIO::SetMode(Pin_t Pin, GPIO_Mode Mode)`
[GPIO.cpp:76](../MCAL/GPIO/GPIO.cpp#L76)
Writes the 4-bit `Mode` into `CRL` (pins 0–7) or `CRH` (pins 8–15):

```text
shift = (pin % 8) * 4
reg   = pin < 8 ? CRL : CRH
reg   = (reg & ~(0xF << shift)) | (mode << shift)
```

The port clock must be enabled first, or the write is ignored.

#### `void GPIO::SetPin(Pin_t Pin)`
[GPIO.cpp:96](../MCAL/GPIO/GPIO.cpp#L96)
Drives the pin high through `BSRR`.
⚠ D-1: uses `set()`, which is `|=` (read then write) on a write-only register.
It works because `BSRR` reads as 0, but `write(1u << pin)` is the correct
single-store form.

#### `void GPIO::ClearPin(Pin_t Pin)`
[GPIO.cpp:102](../MCAL/GPIO/GPIO.cpp#L102)
Drives the pin low through `BRR`. D-1 applies here as well.

#### `void GPIO::TogglePin(Pin_t Pin)`
[GPIO.cpp:108](../MCAL/GPIO/GPIO.cpp#L108)
Reads `ODR`. If the bit is 1 it writes `BRR`, otherwise it writes `BSRR`.
The read and the write are separate steps, so the toggle is not atomic as a
whole.

#### `PinState GPIO::ReadPin(Pin_t Pin)`
[GPIO.cpp:124](../MCAL/GPIO/GPIO.cpp#L124)
Returns the level on the pin, read from `IDR`.

#### `void GPIO::WritePin(Pin_t Pin, PinState State)`
[GPIO.cpp:131](../MCAL/GPIO/GPIO.cpp#L131)
Writes `1 << pin` to `BSRR` when `State` is `High`, or to `BRR` when it is
`Low`. This is a single store, so it is atomic with respect to interrupts.

---

## 3. MCAL — `RCC<T>`

Files: [MCAL/RCC/RCC.hpp](../MCAL/RCC/RCC.hpp), [MCAL/RCC/RCC.cpp](../MCAL/RCC/RCC.cpp)

A class template with only static members. `T` must be a peripheral class that
provides:

```cpp
uintptr_t GetReg() const;   // address of the RCC xxxENR register
uint32_t  GetBit() const;  // enable bit MASK inside that register
```

Only `RCC<GPIO>` is instantiated, explicitly, at
[RCC.cpp:23](../MCAL/RCC/RCC.cpp#L23).

| Function | Effect | Notes |
|----------|--------|-------|
| `static void RCC_InitSysClock()` | **Empty** | The core keeps running on the reset clock, HSI 8 MHz (D-3) |
| `static void RCC_Enable_clock(T& p)` | `Register32(p.GetReg()).modify(mask, mask)` | Sets the enable bit |
| `static void RCC_Disable_clock(T& p)` | `Register32(p.GetReg()).modify(mask, 0)` | Clears the enable bit |

---

## 4. Platform — memory maps

### 4.1 `namespace GPIOReg`
File: [Platform/STM32F103/GPIO_MemoryMap.hpp](../Platform/STM32F103/GPIO_MemoryMap.hpp)

| Symbol | Value |
|--------|-------|
| `GPIOA_BASE` … `GPIOG_BASE` | `0x40010800`, `0x40010C00`, `0x40011000`, `0x40011400`, `0x40011800`, `0x40011C00`, `0x40012000` |
| `CRL_OFFSET` … `LCKR_OFFSET` | `0x00`, `0x04`, `0x08`, `0x0C`, `0x10`, `0x14`, `0x18` |
| `GPIOA::{BASE,CRL,CRH,IDR,ODR,BSRR,BRR,LCKR}` | Absolute register addresses |
| `GPIOB::…`, `GPIOC::…` | Same, for ports B and C |

### 4.2 `namespace RCCReg`
File: [Platform/STM32F103/RCC_MemoryMap.hpp](../Platform/STM32F103/RCC_MemoryMap.hpp)

| Symbol group | Content |
|--------------|---------|
| `BASE` | `0x40021000` |
| Register addresses | `CR`, `CFGR`, `CIR`, `APB2RSTR`, `APB1RSTR`, `AHBENR`, `APB2ENR`, `APB1ENR`, `BDCR`, `CSR` |
| `CR_Bits` | `HSION`, `HSIRDY`, `HSITRIM`, `HSICAL`, `HSEON`, `HSERDY`, `HSEBYP`, `CSSON`, `PLLON`, `PLLRDY` |
| `CFGR_Bits` | `SW*`, `SWS*`, `HPRE`, `PPRE1`, `PPRE2`, `ADCPRE*`, `PLLSRC*`, `PLLXTPRE*`, `PLLMUL`, `USBPRE*`, `MCO*` |
| `CIR_Bits` | Ready flags, interrupt enables, clear bits |
| `APB2RSTR_Bits`, `APB1RSTR_Bits` | Peripheral reset bits |
| `AHBENR_Bits`, `APB2ENR_Bits`, `APB1ENR_Bits` | Peripheral clock-enable bits |
| `BDCR_Bits`, `CSR_Bits` | Backup domain / LSE / RTC, and reset-cause flags |

All `*_Bits` constants are **masks** (`1UL << n`), not bit indices. Pass them to
`Register32::modify()` and never to `set()`/`clear()`/`read()`, which take bit
indices (see D-8).

---

## 5. Services — syscalls

File: [Services/syscalls.cpp](../Services/syscalls.cpp). All functions have
`extern "C"` linkage.

They are minimal newlib back-ends, so code that pulls in libc (for example
`printf`) still links. None of them performs I/O.

| Function | Returns | Behaviour |
|----------|---------|-----------|
| `_write(file, ptr, len)` | `len` | Discards the output. Retarget it to a UART to get `printf` output |
| `_read(file, ptr, len)` | `0` | Always EOF |
| `_close(file)` | `-1` | — |
| `_lseek(file, ptr, dir)` | `0` | — |
| `_fstat(file, st)` | `0` | Does not set `st_mode = S_IFCHR` |
| `_isatty(file)` | `1` | — |
| `_exit(status)` | never | Infinite loop |
| `_kill(pid, sig)` | `-1` | — |
| `_getpid()` | `1` | — |
| `_init()`, `_fini()` | — | Empty. Needed by `__libc_init_array`, because `-nostartfiles` drops `crti.o` |

`_sbrk` is not provided, so `malloc`, `new` and `printf` with floats fail to link.
This is acceptable if dynamic allocation is intentionally forbidden.

---

## 6. Startup symbols

File: [startup/startup_stm32f103rc.s](../startup/startup_stm32f103rc.s)

| Symbol | Kind | Description |
|--------|------|-------------|
| `g_pfnVectors` | object, `.isr_vector` | 16 core vectors and 60 IRQ vectors (0x130 bytes) |
| `Reset_Handler` | function | Sets `sp = _estack`, copies `.data` from flash, zeroes `.bss`, calls `__libc_init_array` (C++ constructors), then `bl main`, then loops forever |
| `Default_Handler` | function | Infinite loop |
| `NMI_Handler`, `HardFault_Handler`, `MemManage_Handler`, `BusFault_Handler`, `UsageFault_Handler`, `SVC_Handler`, `DebugMon_Handler`, `PendSV_Handler`, `SysTick_Handler` | weak aliases of `Default_Handler` | Override one by defining it with `extern "C"` |

The 60 device IRQ slots all point **directly** to `Default_Handler`, with no
weak names, so you **cannot override them** today (D-7).

Symbols the linker script provides: `_estack`, `_sidata`, `_sdata`, `_edata`,
`_sbss`, `_ebss`, `end`/`_end`, `__exidx_start`/`__exidx_end`,
`__preinit_array_*`, `__init_array_*`, `__fini_array_*`.

---

## 7. Usage example

Here is the intended API usage. It uses PC13, the
on-board LED of a Blue Pill (active-low):

```cpp
#include "MCAL/RCC/RCC.hpp"
#include "MCAL/GPIO/GPIO.hpp"

int main()
{
    GPIO led;
    led.Init(Port_t::GPIOC);                 // 1. select the port (no HW access)
    RCC<GPIO>::RCC_Enable_clock(led);        // 2. gate the clock ON
    led.SetMode(Pin_t::PIN13,                // 3. configure the pin
                GPIO_Mode::Output_PP_2MHz);

    for (;;)
    {
        led.ClearPin(Pin_t::PIN13);          // LED on  (active-low)
        for (volatile uint32_t i = 0; i < 1000000; ++i) {}
        led.SetPin(Pin_t::PIN13);            // LED off
        for (volatile uint32_t i = 0; i < 1000000; ++i) {}
    }
}
```

Order rule: `Init` → `RCC_Enable_clock` → `SetMode` → I/O.
