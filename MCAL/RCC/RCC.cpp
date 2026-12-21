#include "RCC.hpp"
#include "../GPIO/GPIO.hpp"

template<typename T>
void RCC<T>::RCC_InitSysClock()
{
}

template<typename T>
void RCC<T>::RCC_Enable_clock(T& peripheral)
{
    // GetBit() returns a mask (see RCC_MemoryMap.hpp), so OR it in directly
    Register32 Register(peripheral.GetReg());
    Register.modify(peripheral.GetBit(), peripheral.GetBit());
}

template<typename T>
void RCC<T>::RCC_Disable_clock(T& peripheral)
{
    Register32 Register(peripheral.GetReg());
    Register.modify(peripheral.GetBit(), 0U);
}

template class RCC<GPIO>;
