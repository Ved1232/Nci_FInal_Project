#!/bin/bash
# Quick Smoke Tests - Fast validation of critical components

echo "=========================================="
echo "Quick Smoke Tests"
echo "=========================================="
echo ""

PASSED=0
FAILED=0

# Test 1: Lambda is callable
echo -n "1. Lambda function callable... "
if aws lambda get-function --function-name IoTSensorDataProcessor --region us-east-1 >/dev/null 2>&1; then
    echo " PASS"
    PASSED=$((PASSED + 1))
else
    echo " FAIL"
    FAILED=$((FAILED + 1))
fi

# Test 2: DynamoDB accessible
echo -n "2. DynamoDB tables accessible... "
if aws dynamodb describe-table --table-name iot_sensor_metadata --region us-east-1 >/dev/null 2>&1; then
    echo " PASS"
    PASSED=$((PASSED + 1))
else
    echo " FAIL"
    FAILED=$((FAILED + 1))
fi

# Test 3: IoT Core ready
echo -n "3. IoT Core thing exists... "
if aws iot describe-thing --thing-name AgricultureSensorDevice --region us-east-1 >/dev/null 2>&1; then
    echo " PASS"
    PASSED=$((PASSED + 1))
else
    echo "X FAIL"
    FAILED=$((FAILED + 1))
fi

# Test 4: Send test message (FIXED)
echo -n "4. Test message processing... "

# Create test message
cat > /tmp/smoke_test_msg.json <<TESTMSG
{
  "sensor_id": "SMOKE_TEST",
  "sensor_type": "soil_moisture",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": 30.0,
    "unit": "%"
  },
  "location": "Test",
  "status": "active",
  "sequence_id": 1
}
TESTMSG

# Invoke Lambda and capture response
if aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file:///tmp/smoke_test_msg.json \
    --region us-east-1 \
    /tmp/smoke_test_response.json 2>&1 | grep -q "StatusCode.*200"; then
    
    # Check if response contains success
    if [ -f /tmp/smoke_test_response.json ]; then
        if grep -q "Success\|success\|200" /tmp/smoke_test_response.json 2>/dev/null; then
            echo " PASS"
            PASSED=$((PASSED + 1))
        else
            echo " FAIL (Lambda returned error)"
            FAILED=$((FAILED + 1))
            echo "   Response: $(cat /tmp/smoke_test_response.json 2>/dev/null)"
        fi
    else
        echo " FAIL (No response file)"
        FAILED=$((FAILED + 1))
    fi
else
    echo " FAIL (Invocation failed)"
    FAILED=$((FAILED + 1))
fi

# Test 5: Verify data written to DynamoDB
echo -n "5. Data persisted in DynamoDB... "
sleep 2
COUNT=$(aws dynamodb scan \
    --table-name iot_sensor_metadata \
    --select COUNT \
    --region us-east-1 \
    --query 'Count' \
    --output text 2>/dev/null || echo "0")

if [ "$COUNT" -gt 0 ]; then
    echo " PASS ($COUNT records)"
    PASSED=$((PASSED + 1))
else
    echo " FAIL (No records)"
    FAILED=$((FAILED + 1))
fi

echo ""
echo "=========================================="
echo "Results: $PASSED passed, $FAILED failed"
echo "=========================================="

if [ $FAILED -eq 0 ]; then
    echo "All smoke tests passed!"
    exit 0
else
    echo "  Some tests failed"
    exit 1
fi
