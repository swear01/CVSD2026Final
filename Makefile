# make test                         simulate self-made images and compare with the reference models
# make run IMG=photo.pgm SEAMS=32   carve one 188 x 128 gray image, result in build/out.pgm
VERILATOR ?= verilator
PYTHON    ?= python3
SEAMS     ?= 32
COUNT     ?= 64
SEED      ?= 1
B         := build
SIM       := $(B)/sce_sim
RTL       := $(wildcard rtl/*.v)
WARN      := -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN

.PHONY: test run clean

test: $(SIM)
	$(SIM) --seed $(SEED) --count $(COUNT)
	$(PYTHON) model/seam_carving.py --demo $(B)/demo.pgm
	$(SIM) --image $(B)/demo.pgm 32 $(B)/demo_rtl.pgm
	$(PYTHON) model/seam_carving.py $(B)/demo.pgm 32 $(B)/demo_model.pgm
	cmp $(B)/demo_rtl.pgm $(B)/demo_model.pgm
	@echo "All tests passed."

run: $(SIM)
	$(SIM) --image $(IMG) $(SEAMS) $(B)/out.pgm

$(SIM): rtl $(RTL) Makefile sim/models.v sim/tb.cpp
	@mkdir -p $(B)
	$(VERILATOR) --cc --exe --build -j 0 -O3 --x-assign unique --x-initial unique $(WARN) \
	  --top-module SCE --Mdir $(B)/obj -CFLAGS "-O2 -std=c++17" -o ../sce_sim $(RTL) sim/models.v $(CURDIR)/sim/tb.cpp

clean:
	rm -rf $(B)
