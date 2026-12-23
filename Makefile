.PHONY: test vm

test:
	python3 tests/smoke.py

vm:
	./arch-vm fresh
