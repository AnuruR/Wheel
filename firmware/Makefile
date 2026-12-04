# WHEEL firmware build
#
#   make                       -> firmware.elf, firmware.bin, firmware.hex, firmware.lst
#   make CROSS=<prefix>        use a different toolchain prefix, e.g.
#       make CROSS=/opt/Xilinx/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
#
# firmware.hex: one 32-bit little-endian word per line, padded to the full
# 16 KB boot ROM (4096 words) - loaded by rtl/boot_rom.v via $readmemh.

CROSS   ?= riscv64-elf-
# Fallback: if riscv64-elf-gcc is not on PATH, use the RISC-V GCC bundled
# with a Vivado install (same multilib, prefix riscv64-unknown-elf-).
ifeq ($(CROSS),riscv64-elf-)
  ifeq ($(shell command -v riscv64-elf-gcc 2>/dev/null),)
    VIVADO_RV := $(lastword $(sort $(wildcard /opt/Xilinx/*/gnu/riscv/lin/bin/riscv64-unknown-elf-gcc)))
    ifneq ($(VIVADO_RV),)
      CROSS := $(VIVADO_RV:gcc=)
      $(info riscv64-elf-gcc not found, using $(CROSS)gcc)
    endif
  endif
endif
CC      := $(CROSS)gcc
OBJCOPY := $(CROSS)objcopy
OBJDUMP := $(CROSS)objdump
SIZE    := $(CROSS)size

ARCH    := -march=rv32i -mabi=ilp32
CFLAGS  := $(ARCH) -ffreestanding -nostdlib -Os -Wall -Wextra \
           -ffunction-sections -fdata-sections -fno-pic
ASFLAGS := $(ARCH)
LDFLAGS := $(ARCH) -ffreestanding -nostdlib -T linker.ld -Wl,--gc-sections \
           -Wl,-Map,firmware.map -Wl,--no-warn-rwx-segments
LDLIBS  := -lgcc

ROM_WORDS := 4096

OBJS := start.o main.o

.PHONY: all clean

all: firmware.hex firmware.lst

%.o: %.c wheel.h
	$(CC) $(CFLAGS) -c $< -o $@

%.o: %.S
	$(CC) $(ASFLAGS) -c $< -o $@

firmware.elf: $(OBJS) linker.ld
	$(CC) $(LDFLAGS) $(OBJS) $(LDLIBS) -o $@
	$(SIZE) $@

firmware.bin: firmware.elf
	$(OBJCOPY) -O binary $< $@

firmware.hex: firmware.bin
	@size=$$(stat -c %s $<); \
	 if [ $$size -gt $$(( $(ROM_WORDS) * 4 )) ]; then \
	   echo "error: image ($$size bytes) exceeds boot ROM"; exit 1; fi
	cp $< firmware.pad
	truncate -s $$(( $(ROM_WORDS) * 4 )) firmware.pad
	od -An -v -tx4 -w4 firmware.pad | tr -d ' ' > $@
	rm -f firmware.pad

firmware.lst: firmware.elf
	$(OBJDUMP) -d $< > $@

clean:
	rm -f *.o firmware.elf firmware.bin firmware.hex firmware.lst firmware.map firmware.pad
