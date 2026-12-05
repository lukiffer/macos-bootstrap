# Each target runs one part of the test suite. See the Testing section of the README.

.PHONY: test lint unit packages e2e-tart

# The checks that are quick and change nothing on this machine.
test: lint unit packages

lint:
	test/run.sh lint

unit:
	test/run.sh unit

packages:
	test/run.sh packages

# Runs the whole bootstrap in a new macOS virtual machine. Pass options with ARGS, e.g. `make e2e-tart ARGS=--keep`.
e2e-tart:
	test/run.sh e2e-tart $(ARGS)
