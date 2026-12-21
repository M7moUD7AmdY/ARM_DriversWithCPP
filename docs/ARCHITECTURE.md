# Architecture — ARM_DriversWithCPP

Bare-metal C++17 peripheral drivers for the **STM32F103** (ARM Cortex-M3).
The drivers access hardware registers directly through a small `Register32`
wrapper. **No ST HAL/LL and no CMSIS headers are used.**

Related documents:

- [API_REFERENCE.md](API_REFERENCE.md): every type and function, with behaviour and caveats
- [BUILD_SYSTEM.md](BUILD_SYSTEM.md): CMake, toolchain file, linker script, build steps
- [REVIEW.md](REVIEW.md): review findings and the recommended fixes

> The diagrams use [Mermaid](https://mermaid.js.org/). GitHub renders them
> as-is. In VS Code, install *Markdown Preview Mermaid Support*.

---

## 1. Folder layout

```text
ARM_DriversWithCPP/
├── CMakeLists.txt              Build definition (target, flags, sources, post-build)
├── toolchain.cmake             Cross-compiler selection (arm-none-eabi-*)
├── main.cpp                    Application: LED blink demo on GPIOC
│
├── MCAL/                       Microcontroller Abstraction Layer (drivers)
│   ├── GPIO/  GPIO.hpp/.cpp    GPIO port driver (class GPIO)
│   └── RCC/   RCC.hpp/.cpp     Clock control driver (class template RCC<T>)
│
├── Platform/STM32F103/         Device description (register addresses, bit masks)
│   ├── GPIO_MemoryMap.hpp      namespace GPIOReg
│   └── RCC_MemoryMap.hpp       namespace RCCReg
│
├── Services/                   Cross-cutting helpers
│   ├── Bit_Math.hpp            class Register32: volatile MMIO access
│   └── syscalls.cpp            newlib stubs (_write, _read, _exit, ...)
│
├── startup/
│   └── startup_stm32f103rc.s   Vector table + Reset_Handler
├── linker/
│   └── STM32F103RCT6_FLASH.ld  Memory regions and section placement
└── build/                      Generated output (should not be committed, see REVIEW.md)
```

---

## 2. Layered architecture

Each layer depends only on the layers below it.

```mermaid
flowchart TB
    subgraph APP["Application layer"]
        MAIN["main.cpp<br/>LED blink loop"]
    end

    subgraph MCAL["MCAL — drivers"]
        GPIO["GPIO<br/>MCAL/GPIO"]
        RCC["RCC&lt;T&gt;<br/>MCAL/RCC"]
    end

    subgraph PLAT["Platform — STM32F103 memory map"]
        GMAP["GPIOReg::*<br/>GPIO_MemoryMap.hpp"]
        RMAP["RCCReg::*<br/>RCC_MemoryMap.hpp"]
    end

    subgraph SVC["Services"]
        REG["Register32<br/>Bit_Math.hpp"]
        SYS["syscalls.cpp<br/>newlib stubs"]
    end

    subgraph BOOT["Startup / Runtime"]
        START["startup_stm32f103rc.s<br/>vector table, Reset_Handler"]
        LD["STM32F103RCT6_FLASH.ld<br/>memory layout"]
    end

    HW[("STM32F103 hardware<br/>RCC @ 0x4002_1000<br/>GPIOA/B/C @ 0x4001_0800...")]

    MAIN --> GPIO
    MAIN --> RCC
    RCC --> GPIO
    RCC --> RMAP
    RCC --> REG
    GPIO --> GMAP
    GPIO --> RMAP
    GPIO --> REG
    REG -->|volatile uint32_t*| HW
    START -->|bl main| MAIN
    LD -.places.-> START
```

| Layer | Responsibility | Holds no state? | Hardware access |
|-------|----------------|-----------------|-----------------|
| Application | Uses the drivers to implement behaviour | — | Only through MCAL |
| MCAL | One class per peripheral, with a typed C++ API (enums, not raw numbers) | GPIO stores its register addresses; RCC is static | Through `Register32` |
| Platform | `constexpr` addresses and bit masks for one device | Yes (compile-time only) | None (constants only) |
| Services | Generic register read/modify/write, libc stubs | Yes | `Register32` dereferences MMIO |
| Startup | Reset vector, stack pointer, jump to `main` | — | CPU core |

**Design idea:** to port to another STM32 family, you replace `Platform/<device>/`
and keep the MCAL API the same.

---

## 3. Module (include) dependency graph

```mermaid
flowchart LR
    mainCpp["main.cpp"] --> rccH["RCC.hpp"]
    mainCpp --> gpioH["GPIO.hpp"]
    rccCpp["RCC.cpp"] --> rccH
    rccCpp --> gpioH
    rccH --> rccMap["RCC_MemoryMap.hpp"]
    rccH --> bitMath["Bit_Math.hpp"]
    gpioCpp["GPIO.cpp"] --> gpioH
    gpioCpp --> rccMap
    gpioCpp --> gpioMap["GPIO_MemoryMap.hpp"]
    gpioH --> rccMap
    gpioH --> gpioMap
    gpioH --> bitMath
    rccMap --> cstdint["&lt;cstdint&gt;"]
    gpioMap --> cstdint
    bitMath --> cstdint
```

Note that `RCC.cpp` includes `GPIO.hpp`. The reason is the explicit template
instantiation `template class RCC<GPIO>;`. Because of it, the RCC driver must
know about every peripheral class it will be used with (see REVIEW.md, D-4).

---

## 4. Class diagram

```mermaid
classDiagram
    direction LR

    class Register32 {
        -volatile uint32_t* Address
        +Register32(uintptr_t Address)
        +set(uint32_t Bit) void
        +clear(uint32_t Bit) void
        +read(uint32_t Bit) bool
        +write(uint32_t Value) void
        +modify(uint32_t Mask, uint32_t Value) void
    }

    class GPIO_t {
        <<struct>>
        +uintptr_t RCC_reg
        +uint32_t RCC_bit
        +uintptr_t CRL
        +uintptr_t CRH
        +uintptr_t IDR
        +uintptr_t ODR
        +uintptr_t BSRR
        +uintptr_t BRR
    }

    class GPIO {
        -GPIO_t GPIOport
        +GPIO()
        +Init(Port_t port) void
        +GetReg() uintptr_t
        +GetBit() int
        +SetMode(Pin_t Pin, GPIO_Mode Mode) void
        +SetPin(Pin_t Pin) void
        +ClearPin(Pin_t Pin) void
        +TogglePin(Pin_t Pin) void
        +ReadPin(Pin_t Pin) PinState
        +WritePin(Pin_t Pin, PinState State) void
    }

    class RCC~T~ {
        <<static>>
        +RCC_InitSysClock()$ void
        +RCC_Enable_clock(T& peripheral)$ void
        +RCC_Disable_clock(T& peripheral)$ void
    }

    class Port_t {
        <<enumeration>>
        GPIOA
        GPIOB
        GPIOC
    }
    class Pin_t {
        <<enumeration>>
        PIN0 ... PIN15
    }
    class GPIO_Mode {
        <<enumeration>>
        Input_Analog
        Input_Floating
        Input_PullUpDown
        Output_PP_xMHz
        Output_OD_xMHz
        Alternate_PP_xMHz
        Alternate_OD_xMHz
    }
    class PinState {
        <<enumeration>>
        Low
        High
    }

    GPIO *-- GPIO_t : owns
    GPIO ..> Register32 : creates per call
    GPIO ..> Port_t
    GPIO ..> Pin_t
    GPIO ..> GPIO_Mode
    GPIO ..> PinState
    RCC~T~ ..> Register32 : creates per call
    RCC~T~ ..> GPIO : T = GPIO (explicit instantiation)
```

### Key design patterns

| Pattern | Where | Why |
|---------|-------|-----|
| **Register-address descriptor** | `GPIO_t` holds the 6 register addresses plus the RCC enable register/bit for one port | A single `GPIO` class serves every port. `Init()` selects which addresses to use. |
| **Transient register wrapper** | `Register32` is created on the stack in every driver call | Puts all `volatile` access in one place. It costs nothing once inlined. |
| **Static policy template** | `RCC<T>` asks a peripheral (`T`) for its enable register (`GetReg()`) and bit (`GetBit()`) | One clock-gating routine works for every peripheral type that offers that interface. |
| **Strongly-typed enums** | `Port_t`, `Pin_t`, `GPIO_Mode`, `PinState` | Prevents passing a raw integer as a pin or mode. |
| **`constexpr` memory map** | `GPIOReg::*`, `RCCReg::*` | Addresses are fixed at compile time and use no RAM or flash. |

---

## 5. Boot sequence

```mermaid
sequenceDiagram
    autonumber
    participant HW as Cortex-M3 core
    participant VT as Vector table (0x0800_0000)
    participant RH as Reset_Handler (startup .s)
    participant M as main()

    HW->>VT: Power-on / reset
    VT-->>HW: word 0 = _estack → MSP
    VT-->>HW: word 1 = Reset_Handler → PC
    HW->>RH: jump
    RH->>RH: sp = _estack
    RH->>RH: copy .data (_sidata → _sdata.._edata)
    RH->>RH: zero .bss (_sbss.._ebss)
    RH->>RH: bl __libc_init_array (C++ static constructors)
    RH->>M: bl main
    M-->>RH: (never returns)
    RH->>RH: Loop: b Loop
```

The vector table has 16 core entries followed by 60 external IRQ slots. All of
them point to `Default_Handler`, an infinite loop. The core handlers
(`NMI_Handler`, `HardFault_Handler`, `SysTick_Handler`, …) are **weak** aliases,
so any `.cpp` file can override one by defining it with C linkage:

```cpp
extern "C" void SysTick_Handler() { /* ... */ }
```

---

## 6. Runtime flow of `main.cpp`

```mermaid
sequenceDiagram
    autonumber
    participant App as main()
    participant RCC as RCC (T = GPIO)
    participant G as GPIO object GPIOC
    participant R as Register32
    participant HW as Peripheral registers

    App->>RCC: RCC_InitSysClock()
    Note right of RCC: empty → core stays on HSI 8 MHz
    App->>G: GPIO() ctor
    App->>G: Init(Port_t::GPIOC)
    G->>G: GPIOport = {APB2ENR, IOPCEN, GPIOC CRL..BRR}
    App->>RCC: RCC_Enable_clock(GPIOC)
    RCC->>G: GetReg() → RCC_APB2ENR
    RCC->>G: GetBit() → IOPCEN mask (1 << 4)
    RCC->>R: modify(mask, mask)
    R->>HW: APB2ENR |= IOPCEN   (GPIOC clock on)
    App->>G: SetMode(PIN13, Output_PP_2MHz)
    G->>R: modify(CRH, 0xF<<20, 0x2<<20)
    R->>HW: GPIOC_CRH
    loop forever
        App->>G: ClearPin(PIN13)
        G->>R: BRR.set(13)
        R->>HW: GPIOC_BRR = bit13 (LED on, active-low)
        App->>App: busy-wait 1,000,000
        App->>G: SetPin(PIN13)
        G->>R: BSRR.set(13)
        R->>HW: GPIOC_BSRR = bit13 (LED off)
        App->>App: busy-wait 1,000,000
    end
```

---

## 7. Hardware register model

### 7.1 Peripheral addresses used

| Peripheral | Base | Registers used (offset) |
|------------|------|-------------------------|
| RCC   | `0x4002_1000` | `APB2ENR` (+0x18) |
| GPIOA | `0x4001_0800` | `CRL` +0x00, `CRH` +0x04, `IDR` +0x08, `ODR` +0x0C, `BSRR` +0x10, `BRR` +0x14 |
| GPIOB | `0x4001_0C00` | same as GPIOA |
| GPIOC | `0x4001_1000` | same as GPIOA |

`GPIO_MemoryMap.hpp` also defines base addresses for GPIOD–GPIOG, but there are
no per-port register namespaces or `Port_t` values for them yet.

### 7.2 GPIO configuration nibble (`SetMode`)

Each pin is configured by 4 bits, `CNF[1:0]:MODE[1:0]`. Pins 0–7 are configured
in `CRL` and pins 8–15 in `CRH`. Each `GPIO_Mode` enum value is that nibble.

```text
 CRL (pins 0..7)                                   CRH (pins 8..15)
 31   28 27   24 23   20 19   16 15   12 11    8 7     4 3     0
┌───────┬───────┬───────┬───────┬───────┬───────┬───────┬───────┐
│ PIN7  │ PIN6  │ PIN5  │ PIN4  │ PIN3  │ PIN2  │ PIN1  │ PIN0  │   shift = (pin % 8) * 4
└───────┴───────┴───────┴───────┴───────┴───────┴───────┴───────┘
              each nibble = CNF1 CNF0 MODE1 MODE0

 MODE: 00 input | 01 output 10 MHz | 10 output 2 MHz | 11 output 50 MHz
 CNF (input) : 00 analog | 01 floating | 10 pull-up/down
 CNF (output): 00 GP push-pull | 01 GP open-drain | 10 AF push-pull | 11 AF open-drain
```

### 7.3 Atomic set/reset

* `BSRR` bits 0–15: writing 1 **sets** the corresponding ODR bit. Writing 0 has no effect.
* `BRR` bits 0–15: writing 1 **resets** the corresponding ODR bit.

`SetPin` and `ClearPin` use these registers, so one pin can change without a
read-modify-write of `ODR`. This is safe even when ISRs touch the same port,
provided the write is a plain store (see REVIEW.md, D-1).

---

## 8. Memory layout (as linked)

```mermaid
flowchart LR
    subgraph FLASH["FLASH 0x0800_0000 (64 KiB declared)"]
        direction TB
        F1[".isr_vector<br/>0x0800_0000, 0x130 B"]
        F2[".text + .rodata<br/>0x0800_0130, 0x14EC B"]
        F3[".ARM.extab / .ARM.exidx"]
        F3b[".preinit/.init/.fini_array<br/>C++ ctor/dtor tables"]
        F4[".data load image<br/>0x0800_1724, 0x430 B"]
        F1 --> F2 --> F3 --> F3b --> F4
    end
    subgraph RAM["RAM 0x2000_0000 (20 KiB declared)"]
        direction TB
        R1[".data 0x2000_0000, 0x430 B"]
        R2[".bss 0x2000_0430, 0x4 B"]
        R3["._user_heap_stack<br/>heap 0 B + stack reserve 4 KiB"]
        R4["_estack = 0x2000_5000<br/>(stack grows down)"]
        R1 --> R2 --> R3 --> R4
    end
    F4 -. "copied by Reset_Handler" .-> R1
```

Sizes come from the `build/ARM_M3_Cpp.map` built before the startup fix; the
new init code adds a few dozen bytes to `.text`. Most of the 0x430 bytes of
`.data` is newlib's reentrancy structure (`impure_data`), which is linked in
because newlib is linked.

> ⚠ The file names (`startup_stm32f103rc.s`, `STM32F103RCT6_FLASH.ld`,
> `STM32F103xC`) refer to the **RC** part, which has 256 KiB flash and 48 KiB RAM.
> The `MEMORY` block declares **64 KiB / 20 KiB**, the sizes of the **C8**
> "Blue Pill". Choose one target (REVIEW.md, D-6).

---

## 9. Extending the project: adding a new driver

```mermaid
flowchart TD
    A["1. Platform/STM32F103/<br/>Add XXX_MemoryMap.hpp<br/>(constexpr addresses + bit masks)"] --> B
    B["2. MCAL/XXX/XXX.hpp/.cpp<br/>class XXX with Init(), typed enums,<br/>Register32 for all access"] --> C
    C["3. Clock gating: implement<br/>GetReg() / GetBit() in XXX"] --> D
    D["4. MCAL/RCC/RCC.cpp<br/>#include XXX.hpp<br/>template class RCC&lt;XXX&gt;;"] --> E
    E["5. CMakeLists.txt<br/>add MCAL/XXX/XXX.cpp to SOURCES"] --> F
    F["6. Use from main.cpp"]
```

Step 4 is necessary only while RCC's template definitions live in a `.cpp`
file. If you move them into `RCC.hpp`, RCC no longer needs to be edited for each
new driver (REVIEW.md, D-4).
