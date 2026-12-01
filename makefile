.PHONY: build build_generator_debug build_generator build_check

build:
	./scripts/build_generator.sh --release

build_generator_debug:
	./scripts/build_generator.sh

build_generator:
	./scripts/build_generator.sh --release

build_check:
	cargo build --release --locked --manifest-path generator/Cargo.toml
