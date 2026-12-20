BUILD ?= build
AS ?= as
LD ?= ld
OBJDUMP ?= objdump

OBJ := $(BUILD)/loader.o
EFI := $(BUILD)/BOOTX64.EFI

.PHONY: all clean inspect
all: $(EFI)

$(BUILD):
	mkdir -p $@

$(OBJ): loader.S ../uefi/crn_bootinfo_gas.inc | $(BUILD)
	$(AS) --64 -I../uefi -o $@ loader.S

$(EFI): $(OBJ)
	$(LD) -mi386pep --subsystem 10 --entry efi_main \
		--image-base 0x10000000 --section-alignment 0x1000 \
		--file-alignment 0x200 --enable-reloc-section --dynamicbase \
		-o $@ $<

inspect: all
	file $(EFI)
	$(OBJDUMP) -f -p $(EFI) | head -120

clean:
	rm -rf $(BUILD)
