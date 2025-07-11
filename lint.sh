#!/bin/bash

# Check if SwiftLint is installed
if ! command -v swiftlint &> /dev/null; then
    echo "SwiftLint is not installed. Install it with:"
    echo "  brew install swiftlint"
    exit 1
fi

echo "Running SwiftLint..."
swiftlint --config .swiftlint.yml

echo -e "\nRunning SwiftLint autocorrect..."
swiftlint --config .swiftlint.yml --fix