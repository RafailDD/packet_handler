# Formal checks of the packet_handler port rules (SymbiYosys / OSS CAD Suite).
# See README.md. Requires OSS CAD Suite on PATH.

QUICK = legal_bmc20 any_bmc20 small_bmc20 legal_cover40
DEEP  = legal_bmc40 any_bmc40 small_bmc40 legal_bmc150 any_bmc150 small_pdr

.PHONY: quick deep all clean $(QUICK) $(DEEP)

quick: $(QUICK)
deep: $(DEEP)
all: quick deep

$(QUICK) $(DEEP):
	./run_formal.sh $@

clean:
	rm -rf legal_bmc20 any_bmc20 small_bmc20 legal_cover40 legal_bmc40 any_bmc40 small_bmc40 legal_bmc150 any_bmc150 small_pdr *.sby.out
