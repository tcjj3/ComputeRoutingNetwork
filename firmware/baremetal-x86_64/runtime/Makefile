BUILD ?= build
AS ?= as
LD ?= ld
OBJCOPY ?= objcopy
READELF ?= readelf
NASM ?= nasm
FAULT_TEST ?= 0
NET_IP ?= 0
RUST_CORE ?= 0
GPU_MOCK ?= 0
GA10X_SUBSTRATE ?= 0
GPU_WRITE ?= 0
GPU_MOBILE_WRITE ?= 0
GA10X_PREFLIGHT ?= 0
GA10X_FWSEC_DISCOVERY ?= 0
GA10X_FWSEC_PLAN ?= 0
GA10X_FWSEC_PREP ?= 0
ROOT ?= ../../..
RUST_TARGET_DIR ?= $(ROOT)/target/baremetal
RUST_LIB ?= $(RUST_TARGET_DIR)/release/libcrn_baremetal_bridge.a
UPSTREAM ?= ../../../third_party/llm.asm/upstream

OBJ := $(BUILD)/boot.o $(BUILD)/net.o
ifeq ($(NET_IP),1)
OBJ += $(BUILD)/ip_join.o $(BUILD)/up_netstack.o $(BUILD)/up_dhcp.o
endif
ifeq ($(RUST_CORE),1)
OBJ += $(BUILD)/rust_shim.o $(BUILD)/ga10x_exec.o $(BUILD)/ga10x_hw_gate.o
EXTRA_LIBS += $(RUST_LIB)
RUST_PREBUILD += rust-core-lib
endif
ifeq ($(GA10X_SUBSTRATE),1)
OBJ += $(BUILD)/ga10x_substrate.o $(BUILD)/up_r610_rpc.o $(BUILD)/up_gmmu_v2.o
endif
ifeq ($(GA10X_PREFLIGHT),1)
OBJ += $(BUILD)/ga10x_fw_preflight.o
endif
ifeq ($(GA10X_FWSEC_DISCOVERY),1)
OBJ += $(BUILD)/ga10x_fwsec_discovery.o $(BUILD)/up_vbios_fwsec.o
endif
ifeq ($(GA10X_FWSEC_PLAN),1)
OBJ += $(BUILD)/ga10x_fwsec_plan.o
endif
ifeq ($(GA10X_FWSEC_PREP),1)
OBJ += $(BUILD)/ga10x_fwsec_prepare.o
endif

ELF64 := $(BUILD)/crn-runtime.elf64
ELF32 := $(BUILD)/crn-runtime.elf

.PHONY: all clean inspect rust-core-lib
all: $(ELF64) $(ELF32)

$(BUILD):
	mkdir -p $@

$(BUILD)/boot.o: boot.S ../uefi/crn_bootinfo_gas.inc | $(BUILD)
	$(AS) --64 --defsym CRN_FAULT_TEST=$(FAULT_TEST) --defsym CRN_NET_IP=$(NET_IP) --defsym CRN_RUST_CORE=$(RUST_CORE) --defsym CRN_GA10X_SUBSTRATE=$(GA10X_SUBSTRATE) --defsym CRN_GA10X_PREFLIGHT=$(GA10X_PREFLIGHT) --defsym CRN_GA10X_FWSEC_DISCOVERY=$(GA10X_FWSEC_DISCOVERY) --defsym CRN_GA10X_FWSEC_PLAN=$(GA10X_FWSEC_PLAN) --defsym CRN_GA10X_FWSEC_PREP=$(GA10X_FWSEC_PREP) -o $@ boot.S

$(BUILD)/net.o: net.S | $(BUILD)
	$(AS) --64 -o $@ net.S

$(BUILD)/ip_join.o: ip_join.S | $(BUILD)
	$(AS) --64 -o $@ ip_join.S

$(BUILD)/rust_shim.o: rust_shim.S | $(BUILD)
	$(AS) --64 -o $@ rust_shim.S

$(BUILD)/ga10x_exec.o: ga10x_exec.S | $(BUILD)
	$(AS) --64 --defsym CRN_GPU_MOCK=$(GPU_MOCK) -o $@ ga10x_exec.S

$(BUILD)/ga10x_hw_gate.o: ga10x_hw_gate.S | $(BUILD)
	$(AS) --64 --defsym CRN_GPU_MOCK=$(GPU_MOCK) --defsym CRN_GPU_WRITE=$(GPU_WRITE) --defsym CRN_GPU_MOBILE_WRITE=$(GPU_MOBILE_WRITE) -o $@ ga10x_hw_gate.S

$(BUILD)/ga10x_substrate.o: ga10x_substrate.S | $(BUILD)
	$(AS) --64 -o $@ ga10x_substrate.S

$(BUILD)/ga10x_fw_preflight.o: ga10x_fw_preflight.S | $(BUILD)
	$(AS) --64 --defsym CRN_GA10X_PREFLIGHT=$(GA10X_PREFLIGHT) --defsym CRN_GPU_MOCK=$(GPU_MOCK) --defsym CRN_GPU_MOBILE_WRITE=$(GPU_MOBILE_WRITE) -o $@ ga10x_fw_preflight.S

$(BUILD)/ga10x_fwsec_discovery.o: ga10x_fwsec_discovery.S | $(BUILD)
	$(AS) --64 --defsym CRN_GA10X_FWSEC_DISCOVERY=$(GA10X_FWSEC_DISCOVERY) --defsym CRN_GPU_MOCK=$(GPU_MOCK) -o $@ ga10x_fwsec_discovery.S

$(BUILD)/ga10x_fwsec_plan.o: ga10x_fwsec_plan.S | $(BUILD)
	$(AS) --64 --defsym CRN_GA10X_FWSEC_PLAN=$(GA10X_FWSEC_PLAN) --defsym CRN_GPU_MOCK=$(GPU_MOCK) -o $@ ga10x_fwsec_plan.S

$(BUILD)/ga10x_fwsec_prepare.o: ga10x_fwsec_prepare.S | $(BUILD)
	$(AS) --64 --defsym CRN_GA10X_FWSEC_PREP=$(GA10X_FWSEC_PREP) --defsym CRN_GPU_MOCK=$(GPU_MOCK) -o $@ ga10x_fwsec_prepare.S

$(BUILD)/up_vbios_fwsec.o: $(UPSTREAM)/00-engine/baremetal/drivers/nvidia_ga10x/vbios_fwsec.asm $(UPSTREAM)/00-engine/baremetal/drivers/nvidia_ga10x/r610_structs.inc | $(BUILD)
	$(NASM) -Wall -Werror -f elf64 -I$(UPSTREAM)/00-engine/baremetal/ -o $@ $<

$(BUILD)/up_r610_rpc.o: $(UPSTREAM)/00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm $(UPSTREAM)/00-engine/baremetal/drivers/nvidia_ga10x/r610_structs.inc | $(BUILD)
	$(NASM) -Wall -Werror -f elf64 -I$(UPSTREAM)/00-engine/baremetal/ -o $@ $<

$(BUILD)/up_gmmu_v2.o: $(UPSTREAM)/00-engine/baremetal/drivers/nvidia_ga10x/gmmu_v2.asm $(UPSTREAM)/00-engine/baremetal/drivers/nvidia_ga10x/r610_structs.inc | $(BUILD)
	$(NASM) -Wall -Werror -f elf64 -I$(UPSTREAM)/00-engine/baremetal/ -o $@ $<

$(BUILD)/up_netstack.o: $(UPSTREAM)/shared/net/netstack.asm | $(BUILD)
	$(NASM) -f elf64 -o $@ $<

$(BUILD)/up_dhcp.o: $(UPSTREAM)/shared/net/dhcp.asm | $(BUILD)
	$(NASM) -f elf64 -o $@ $<

rust-core-lib:
	RUSTC_BOOTSTRAP=1 RUSTFLAGS="$(RUSTFLAGS) -C no-redzone=yes" cargo build --manifest-path $(ROOT)/Cargo.toml -p crn-baremetal-bridge --release --features baremetal-oom-handler --target-dir $(RUST_TARGET_DIR)

$(ELF64): $(OBJ) $(RUST_PREBUILD) linker.ld
	$(LD) -m elf_x86_64 -T linker.ld --gc-sections -z noexecstack --build-id=none -o $@ $(OBJ) $(EXTRA_LIBS)

$(ELF32): $(ELF64)
	$(OBJCOPY) -O elf32-i386 $(ELF64) $(ELF32)

inspect: all
	$(READELF) -h -l $(ELF64)

clean:
	rm -rf $(BUILD)
