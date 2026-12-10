SHELL_FILES := bin/iter-sbx libexec/iter-sbx/guest/*.sh libexec/iter-sbx/guest/iter-sbx-run tests/run.sh tools/check-versions.sh

.PHONY: lint test check
lint:
	shellcheck -x $(SHELL_FILES)

test:
	bash tests/run.sh

check: lint test
