set shell := ["fish", "-c"]
set dotenv-load := true
set positional-arguments := true

# default: permissions fmt build

fmt:
    @echo "Formatting code..."
    swiftformat .
    just --fmt --unstable

lint:
    @echo "Linting code..."
    swiftlint

build:
    @echo "Building project..."
    /bin/bash ./build.sh