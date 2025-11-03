#!/bin/bash
echo "=========================================="
echo "Running Complete Test Suite"
echo "=========================================="
echo ""

echo "1. Smoke Tests (Quick validation)"
./smoke_tests.sh
echo ""

echo "2. Integration Test (End-to-end)"
./integration_test.sh
echo ""

echo "3. Comprehensive Test Suite"
./test_suite.sh
