# Build System: CMake, Toolchain, Linker

This page explains [CMakeLists.txt](../CMakeLists.txt),
[toolchain.cmake](../toolchain.cmake) and
[linker/STM32F103RCT6_FLASH.ld](../linker/STM32F103RCT6_FLASH.ld), and how
to build and flash the firmware.

---

## 1. Build pipeline

```mermaid
flowchart LR
    subgraph CFG["Configure: cmake -B build"]
        TC["toolchain.cmake<br/>arm-none-eabi-gcc/g++"] --> CM["CMakeLists.txt"]
        CM --> NINJA["build/build.ninja"]
    end

    subgraph SRC["Sources"]
        S1["main.cpp"]
        S2["MCAL/GPIO/GPIO.cpp"]
        S3["MCAL/RCC/RCC.cpp"]
        S4["Services/syscalls.cpp"]
        S5["startup/startup_stm32f103rc.s"]
    end

    subgraph COMPILE["Compile: arm-none-eabi-g++ / gcc"]
        O["*.obj<br/>-mcpu=cortex-m3 -mthumb<br/>-ffunction-sections -fdata-sections"]
    end

    subgraph LINK["Link"]
        LD["STM32F103RCT6_FLASH.ld"]
        ELF["ARM_M3_Cpp.elf<br/>+ ARM_M3_Cpp.map"]
    end

    subgraph POST["POST_BUILD"]
        HEX["ARM_M3_Cpp.hex<br/>(objcopy -O ihex)"]
        BIN["ARM_M3_Cpp.bin<br/>(objcopy -O binary)"]
        SIZE["arm-none-eabi-size"]
    end

    NINJA --> COMPILE
    SRC --> O
    O --> ELF
    LD --> ELF
    ELF --> HEX
    ELF --> BIN
    ELF --> SIZE
    BIN -->|ST-Link / OpenOCD| MCU[("STM32F103<br/>flash @ 0x0800_0000")]
```

---

## 2. Prerequisites

| Tool | Purpose | Check |
|------|---------|-------|
| GNU Arm Embedded Toolchain (`arm-none-eabi-*`) | Compiler, assembler, linker, objcopy, size | `arm-none-eabi-gcc --version` |
| CMake ≥ 3.20 | Generates the build | `cmake --version` |
| Ninja (or MinGW Make) | Runs the build | `ninja --version` |
| ST-Link utility / STM32CubeProgrammer / OpenOCD | Flashing | — |

The `arm-none-eabi-*` executables must be on `PATH`. `toolchain.cmake` names
them without a full path.

---

## 3. Build commands

```bash
# Configure (once, or after editing CMakeLists.txt)
cmake -S . -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=toolchain.cmake

# Build
cmake --build build

# Outputs
#   build/ARM_M3_Cpp.elf   - debuggable image (load with GDB)
#   build/ARM_M3_Cpp.hex   - Intel HEX for programmers
#   build/ARM_M3_Cpp.bin   - raw image, flash at 0x08000000
#   build/ARM_M3_Cpp.map   - linker map (symbol addresses, section sizes)
```

Flash with OpenOCD:

```bash
openocd -f interface/stlink.cfg -f target/stm32f1x.cfg \
        -c "program build/ARM_M3_Cpp.elf verify reset exit"
```

or with STM32CubeProgrammer:

```bash
STM32_Programmer_CLI -c port=SWD -w build/ARM_M3_Cpp.bin 0x08000000 -v -rst
```

> `-DCMAKE_TOOLCHAIN_FILE` is **required**. `CMakeLists.txt` does not set it.
> Without it, CMake picks the host compiler (MinGW `gcc`) and the build fails.

---

## 4. `toolchain.cmake`, line by line

| Line | Setting | Why |
|------|---------|-----|
| 1 | `CMAKE_SYSTEM_NAME Generic` | Bare metal, no OS. Tells CMake this is a cross-compile |
| 2 | `CMAKE_SYSTEM_PROCESSOR arm` | Informational |
| 4–6 | `CMAKE_C/CXX/ASM_COMPILER arm-none-eabi-gcc/g++` | Cross compilers. The assembler is invoked through `gcc` so that it accepts `.s` and preprocessed `.S` files |
| 8–9 | `CMAKE_OBJCOPY`, `CMAKE_SIZE` | Used by the POST_BUILD step |
| 11 | `CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY` | CMake's compiler probe would otherwise try to **link** an executable. That fails without a linker script and startup code |

---

## 5. `CMakeLists.txt`, section by section

```mermaid
flowchart TD
    A["project(ARM_M3_Cpp C CXX ASM)<br/>C11 / C++17"] --> B
    B["MCU = cortex-m3<br/>CMAKE_C/CXX_FLAGS += -mcpu -mthumb"] --> C
    C["add_compile_options<br/>-ffunction-sections -fdata-sections -fno-common"] --> D
    D["add_compile_definitions STM32F103xC"] --> E
    E["include_directories<br/>root, HAL, MCAL/*, Platform/STM32F103, Services"] --> F
    F["SOURCES = main, GPIO, RCC, startup, syscalls"] --> G
    G["add_executable ARM_M3_Cpp.elf"] --> H
    H["target_link_options<br/>-T ld, --gc-sections, -Map, -nostartfiles"] --> I
    I["POST_BUILD: objcopy hex, objcopy bin, size"]
```

| Lines | Block | Explanation |
|-------|-------|-------------|
| 1 | `cmake_minimum_required(VERSION 3.20)` | Minimum CMake version |
| 3 | `project(ARM_M3_Cpp LANGUAGES C CXX ASM)` | Project name, which is also the output base name. The `ASM` language is needed for the startup `.s` file |
| 5–7 | `CMAKE_C_STANDARD 11`, `CMAKE_CXX_STANDARD 17` | Language standards. CMake actually passes `-std=gnu++17` because extensions are on by default |
| 9 | `set(MCU cortex-m3)` | Single place to change the CPU |
| 11–12 | `CMAKE_C_FLAGS` / `CMAKE_CXX_FLAGS += -mcpu=${MCU} -mthumb` | Generate Thumb-2 code for the M3. Only the **C/C++** flags get these; the `.s` file is assembled without them and relies on its own `.cpu cortex-m3` / `.thumb` directives |
| 14–20 | `-ffunction-sections -fdata-sections` | Puts every function and object in its own section, so that `--gc-sections` can drop unused ones |
|       | `-fno-common` | Uninitialised globals go into `.bss` rather than COMMON blocks, so duplicate definitions are reported as errors |
| 22–24 | `STM32F103xC` | Device macro. Nothing in the code reads it yet; it is reserved for future `#ifdef` device selection |
| 26–34 | `include_directories(...)` | Global include paths. `${CMAKE_SOURCE_DIR}/HAL` **does not exist** |
| 36–44 | `SOURCES` | The 5 translation units. Add every new driver `.cpp` here |
| 46 | `add_executable(${PROJECT_NAME}.elf ...)` | The output file is `ARM_M3_Cpp.elf` |
| 48–50 | `LINKER_SCRIPT` | Path to the `.ld` file |
| 52–59 | `target_link_options` | `-T<script>` sets the memory layout. `--gc-sections` removes unreferenced sections. `-Map=` writes the map file into the build directory. `-nostartfiles` stops the toolchain's `crt0` from being linked, because we provide our own `Reset_Handler` |
| 61–74 | `add_custom_command(... POST_BUILD ...)` | After linking, produces `.hex` and `.bin` and prints a section-size summary |

### 5.1 Flags as they are effectively used (from `build/build.ninja`)

```text
C++ compile : -mcpu=cortex-m3 -mthumb -std=gnu++17 -ffunction-sections -fdata-sections -fno-common
ASM compile : -ffunction-sections -fdata-sections -fno-common
Link        : -mcpu=cortex-m3 -mthumb -T<ld> -Wl,--gc-sections -Wl,-Map=ARM_M3_Cpp.map -nostartfiles
```

**There is no optimisation level, no debug info (`-g`) and no warnings.**
`CMAKE_BUILD_TYPE` is empty, so CMake adds no `-O`/`-g`.

### 5.2 Recommended additions

Embedded C++ projects normally add these flags:

```cmake
# Choose a build type: Debug (-O0 -g) by default
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Debug CACHE STRING "" FORCE)
endif()

add_compile_options(
  -Wall -Wextra
  $<$<COMPILE_LANGUAGE:CXX>:-fno-exceptions>        # no unwinding tables
  $<$<COMPILE_LANGUAGE:CXX>:-fno-rtti>              # no typeinfo
  $<$<COMPILE_LANGUAGE:CXX>:-fno-threadsafe-statics>
  $<$<CONFIG:Debug>:-Og -g3>
  $<$<CONFIG:Release>:-Os>
)

target_link_options(${PROJECT_NAME}.elf PRIVATE
  --specs=nano.specs         # newlib-nano: much smaller libc
  -Wl,--print-memory-usage   # shows FLASH/RAM % after each link
)

# Make the toolchain file the default so a plain `cmake -B build` works
# (must appear BEFORE project()):
# set(CMAKE_TOOLCHAIN_FILE ${CMAKE_CURRENT_SOURCE_DIR}/toolchain.cmake)
```

A modern-CMake refactor would also replace the global `include_directories`
with `target_include_directories(... PRIVATE ...)`. It would replace
`CMAKE_C_FLAGS` string concatenation with `target_compile_options`, and give
each driver its own library target:

```mermaid
flowchart LR
    services["services (INTERFACE)<br/>Bit_Math.hpp"] --> mcal_gpio
    platform["platform_stm32f103 (INTERFACE)<br/>*_MemoryMap.hpp"] --> mcal_gpio
    platform --> mcal_rcc
    services --> mcal_rcc
    mcal_gpio["mcal_gpio (STATIC)"] --> app
    mcal_rcc["mcal_rcc (STATIC)"] --> app
    startup["startup (OBJECT)<br/>startup .s + syscalls"] --> app
    app["ARM_M3_Cpp.elf"]
```

---

## 6. Linker script

[linker/STM32F103RCT6_FLASH.ld](../linker/STM32F103RCT6_FLASH.ld)

| Item | Value | Notes |
|------|-------|-------|
| `ENTRY` | `Reset_Handler` | Used by debuggers and to stop `--gc-sections` from removing the entry point |
| `FLASH` | `0x0800_0000`, **64 KiB**, `rx` | The STM32F103**RC** has 256 KiB |
| `RAM` | `0x2000_0000`, **20 KiB**, `xrw` | The STM32F103**RC** has 48 KiB |
| `_estack` | `ORIGIN(RAM)+LENGTH(RAM)` = `0x2000_5000` | Initial MSP |
| `_Min_Heap_Size` | `0` | Matches the missing `_sbrk` |
| `_Min_Stack_Size` | `0x1000` (4 KiB) | The link fails if this amount of space does not fit |

Section order:

| Section | Region | Contents |
|---------|--------|----------|
| `.isr_vector` | FLASH | Vector table, kept with `KEEP` so `--gc-sections` does not remove it |
| `.text` | FLASH | Code and `.rodata` |
| `.ARM.extab`, `.ARM.exidx` | FLASH | Unwind tables (would be empty with `-fno-exceptions`) |
| `.preinit_array`, `.init_array`, `.fini_array` | FLASH | Tables of C++ global constructors/destructors. `__libc_init_array` (called from `Reset_Handler`) walks them using `__init_array_start`/`__init_array_end` |
| `.data` | RAM, loaded from FLASH (`_sidata`) | Initialised globals: `_sdata` … `_edata` |
| `.bss` | RAM | Zero-initialised globals: `_sbss` … `_ebss` |
| `._user_heap_stack` | RAM | Space reserved for heap and stack. Provides `end`/`_end` |

Because of `-nostartfiles`, `crti.o` is not linked, so the empty `_init`/`_fini`
functions that `__libc_init_array` needs are provided in `Services/syscalls.cpp`.

---

## 7. Generated files in `build/`

| File | Purpose |
|------|---------|
| `build.ninja`, `rules.ninja`, `CMakeCache.txt`, `CMakeFiles/` | CMake/Ninja state, specific to one machine |
| `*.obj` | Object files |
| `ARM_M3_Cpp.elf` | Final image with symbols |
| `ARM_M3_Cpp.map` | Memory map; open it to see what uses flash and RAM |
| `ARM_M3_Cpp.hex` / `.bin` | Images for flashing |

This whole folder is generated and is excluded by [.gitignore](../.gitignore).
