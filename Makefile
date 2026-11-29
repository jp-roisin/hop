# Dev loop only; the installed hop comes from the nix-darwin flake input.
# Try local changes in the system: darwin-rebuild switch --flake /etc/nix-darwin#macbook --override-input hop ~/dev/hop

build:
	swift build -c release

check: build
	.build/release/hop --check

.PHONY: build check
