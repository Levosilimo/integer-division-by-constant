.PHONY: all run check clean

all: check

run:
	sh core/run.sh

check:
	python3 tools/tolerances.py --table
	sh tools/check_transfer.sh
	python3 tools/gen_events.py --check
	python3 tools/gen_params.py --check
	python3 tools/verify_gm.py
	sh tools/check_clean.sh core
	sh tools/check_hosts.sh
	sh tools/check_captures.sh
	sh tools/check_probes.sh
	python3 tools/strip_comments.py --check
	python3 tools/report.py
	python3 compiler-audit/llvm-patch/check-per-core.py
	python3 compiler-audit/llvm-patch/check-line-count.py
	python3 compiler-audit/check-shelf-sync.py
	@sh tools/check_esp.sh || [ $$? = 2 ]

clean:
	rm -rf core/out build
