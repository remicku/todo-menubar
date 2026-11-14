# Developer commands. Only `check` exists for now: build, test, run and the
# others arrive in step 1.1 (PLAN.md §6).

# These names are commands, not files to build.
.PHONY: check

# Secret and personal-data scan. Run it before any commit.
# The first line checks that the scanner's rules still work, the second scans
# every file git would commit.
check:
	python3 scripts/check_repo.py --self-test
	python3 scripts/check_repo.py
