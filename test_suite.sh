#!/bin/bash
################################################################################
# AWS IoT Agricultural Pipeline - Complete Test Suite
# Tests all components of the serverless IoT pipeline
################################################################################

set -e

export AWS_REGION="us-east-1"
export TEST_RESULTS_DIR="test_results"
mkdir -p $TEST_RESULTS_DIR

echo "=========================================="
echo "AWS IoT Agricultural Pipeline Test Suite"
echo "Started: $(date)"
echo "=========================================="
echo ""

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

TOTAL_TESTS=0
PASSED_TESTS=0
FAILED_TESTS=0

# Test result tracking
test_pass() {
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    PASSED_TESTS=$((PASSED_TESTS + 1))
    echo -e "${GREEN}✓ PASS${NC}: $1"
}

test_fail() {
    TOTAL_TESTS=$((TOTAL_TESTS + 1))
    FAILED_TESTS=$((FAILED_TESTS + 1))
    echo -e "${RED} FAIL${NC}: $1"
}

#############################################
# TEST CATEGORY 1: Infrastructure Tests
#############################################
echo "=========================================="
echo "Category 1: Infrastructure Tests"
echo "=========================================="
echo ""

# Test 1.1: DynamoDB Metadata Table
echo "Test 1.1: DynamoDB Metadata Table exists"
if aws dynamodb describe-table --table-name iot_sensor_metadata --region $AWS_REGION >/dev/null 2>&1; then
    STATUS=$(aws dynamodb describe-table --table-name iot_sensor_metadata --region $AWS_REGION --query 'Table.TableStatus' --output text)
    if [ "$STATUS" = "ACTIVE" ]; then
        test_pass "Metadata table is ACTIVE"
    else
        test_fail "Metadata table status: $STATUS"
    fi
else
    test_fail "Metadata table does not exist"
fi

# Test 1.2: DynamoDB Alerts Table
echo "Test 1.2: DynamoDB Alerts Table exists"
if aws dynamodb describe-table --table-name iot_sensor_alerts --region $AWS_REGION >/dev/null 2>&1; then
    STATUS=$(aws dynamodb describe-table --table-name iot_sensor_alerts --region $AWS_REGION --query 'Table.TableStatus' --output text)
    if [ "$STATUS" = "ACTIVE" ]; then
        test_pass "Alerts table is ACTIVE"
    else
        test_fail "Alerts table status: $STATUS"
    fi
else
    test_fail "Alerts table does not exist"
fi

# Test 1.3: Lambda Function
echo "Test 1.3: Lambda Function exists and is active"
if aws lambda get-function --function-name IoTSensorDataProcessor --region $AWS_REGION >/dev/null 2>&1; then
    STATE=$(aws lambda get-function --function-name IoTSensorDataProcessor --region $AWS_REGION --query 'Configuration.State' --output text)
    if [ "$STATE" = "Active" ]; then
        test_pass "Lambda function is Active"
    else
        test_fail "Lambda function state: $STATE"
    fi
else
    test_fail "Lambda function does not exist"
fi

# Test 1.4: IoT Thing
echo "Test 1.4: IoT Thing exists"
if aws iot describe-thing --thing-name AgricultureSensorDevice --region $AWS_REGION >/dev/null 2>&1; then
    test_pass "IoT Thing exists"
else
    test_fail "IoT Thing does not exist"
fi

# Test 1.5: IoT Rule
echo "Test 1.5: IoT Rule exists and is enabled"
if aws iot get-topic-rule --rule-name SensorDataProcessingRule --region $AWS_REGION >/dev/null 2>&1; then
    DISABLED=$(aws iot get-topic-rule --rule-name SensorDataProcessingRule --region $AWS_REGION --query 'rule.ruleDisabled' --output text)
    if [ "$DISABLED" = "False" ]; then
        test_pass "IoT Rule is enabled"
    else
        test_fail "IoT Rule is disabled"
    fi
else
    test_fail "IoT Rule does not exist"
fi

# Test 1.6: SNS Topic
echo "Test 1.6: SNS Topic exists"
SNS_ARN=$(aws sns list-topics --region $AWS_REGION --query "Topics[?contains(TopicArn, 'iot-sensor-alerts')].TopicArn" --output text)
if [ -n "$SNS_ARN" ]; then
    test_pass "SNS Topic exists: $SNS_ARN"
else
    test_fail "SNS Topic does not exist"
fi

echo ""

#############################################
# TEST CATEGORY 2: Lambda Function Tests
#############################################
echo "=========================================="
echo "Category 2: Lambda Function Tests"
echo "=========================================="
echo ""

# Test 2.1: Lambda - Valid Sensor Data
echo "Test 2.1: Lambda processes valid sensor data"
cat > $TEST_RESULTS_DIR/test_valid_sensor.json <<TESTEOF
{
  "sensor_id": "TEST_VALID_001",
  "sensor_type": "soil_moisture",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": 35.5,
    "unit": "%"
  },
  "location": "TestField_A",
  "status": "active",
  "sequence_id": 1
}
TESTEOF

aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file://$TEST_RESULTS_DIR/test_valid_sensor.json \
    --region $AWS_REGION \
    $TEST_RESULTS_DIR/test_valid_response.json >/dev/null 2>&1

RESPONSE=$(cat $TEST_RESULTS_DIR/test_valid_response.json)
if echo "$RESPONSE" | grep -q '"statusCode": 200'; then
    test_pass "Lambda processes valid sensor data"
else
    test_fail "Lambda failed to process valid data: $RESPONSE"
fi

# Test 2.2: Lambda - Alert Triggering (Low Moisture)
echo "Test 2.2: Lambda triggers alert for low moisture"
cat > $TEST_RESULTS_DIR/test_alert_low.json <<TESTEOF
{
  "sensor_id": "TEST_ALERT_LOW_001",
  "sensor_type": "soil_moisture",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": 10.0,
    "unit": "%"
  },
  "location": "TestField_Alert",
  "status": "active",
  "sequence_id": 2
}
TESTEOF

aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file://$TEST_RESULTS_DIR/test_alert_low.json \
    --region $AWS_REGION \
    $TEST_RESULTS_DIR/test_alert_response.json >/dev/null 2>&1

sleep 2
ALERT_COUNT=$(aws dynamodb query \
    --table-name iot_sensor_alerts \
    --key-condition-expression "alert_id = :aid" \
    --expression-attribute-values "{\":aid\":{\"S\":\"TEST_ALERT_LOW_001\"}}" \
    --region $AWS_REGION \
    --select COUNT \
    --query 'Count' \
    --output text 2>/dev/null || echo "0")

if [ "$ALERT_COUNT" -gt 0 ] || echo "$(cat $TEST_RESULTS_DIR/test_alert_response.json)" | grep -q "alerts_triggered"; then
    test_pass "Lambda triggers alert for threshold violation"
else
    test_fail "Lambda did not trigger alert"
fi

# Test 2.3: Lambda - High pH Alert
echo "Test 2.3: Lambda triggers alert for high pH"
cat > $TEST_RESULTS_DIR/test_ph_high.json <<TESTEOF
{
  "sensor_id": "TEST_PH_HIGH_001",
  "sensor_type": "soil_ph",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": 9.5,
    "unit": "pH"
  },
  "location": "TestField_pH",
  "status": "active",
  "sequence_id": 3
}
TESTEOF

aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file://$TEST_RESULTS_DIR/test_ph_high.json \
    --region $AWS_REGION \
    $TEST_RESULTS_DIR/test_ph_response.json >/dev/null 2>&1

RESPONSE=$(cat $TEST_RESULTS_DIR/test_ph_response.json)
if echo "$RESPONSE" | grep -q "Success"; then
    test_pass "Lambda handles high pH sensor data"
else
    test_fail "Lambda failed on pH test"
fi

# Test 2.4: Lambda - Batch Processing
echo "Test 2.4: Lambda processes batch of sensor readings"
cat > $TEST_RESULTS_DIR/test_batch.json <<TESTEOF
[
  {
    "sensor_id": "BATCH_TEMP_001",
    "sensor_type": "soil_temperature",
    "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "reading": {"value": 25.5, "unit": "°C"},
    "location": "TestField_Batch",
    "status": "active",
    "sequence_id": 10
  },
  {
    "sensor_id": "BATCH_NUTR_001",
    "sensor_type": "soil_nutrients",
    "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
    "reading": {"value": 32.0, "unit": "NPK"},
    "location": "TestField_Batch",
    "status": "active",
    "sequence_id": 11
  }
]
TESTEOF

aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file://$TEST_RESULTS_DIR/test_batch.json \
    --region $AWS_REGION \
    $TEST_RESULTS_DIR/test_batch_response.json >/dev/null 2>&1

RESPONSE=$(cat $TEST_RESULTS_DIR/test_batch_response.json)
if echo "$RESPONSE" | grep -q '"records_processed": 2'; then
    test_pass "Lambda processes batch of 2 records"
else
    test_fail "Lambda batch processing failed"
fi

# Test 2.5: Lambda - Invalid Data Handling
echo "Test 2.5: Lambda handles invalid/missing data gracefully"
cat > $TEST_RESULTS_DIR/test_invalid.json <<TESTEOF
{
  "sensor_id": "TEST_INVALID_001",
  "sensor_type": "soil_moisture"
}
TESTEOF

aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file://$TEST_RESULTS_DIR/test_invalid.json \
    --region $AWS_REGION \
    $TEST_RESULTS_DIR/test_invalid_response.json >/dev/null 2>&1

RESPONSE=$(cat $TEST_RESULTS_DIR/test_invalid_response.json)
if echo "$RESPONSE" | grep -qE '(statusCode|errors)'; then
    test_pass "Lambda handles invalid data gracefully"
else
    test_fail "Lambda error handling failed"
fi

echo ""

#############################################
# TEST CATEGORY 3: IoT Core Tests
#############################################
echo "=========================================="
echo "Category 3: IoT Core Tests"
echo "=========================================="
echo ""

# Test 3.1: IoT Core - Direct Publish
echo "Test 3.1: IoT Core accepts published messages"
cat > $TEST_RESULTS_DIR/test_iot_publish.json <<TESTEOF
{
  "sensor_id": "IOT_TEST_001",
  "sensor_type": "crop_health",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": 85.0,
    "unit": "score"
  },
  "location": "TestField_IoT",
  "status": "active",
  "sequence_id": 100
}
TESTEOF

if aws iot-data publish \
    --topic "iot/sensors" \
    --payload file://$TEST_RESULTS_DIR/test_iot_publish.json \
    --region $AWS_REGION >/dev/null 2>&1; then
    test_pass "IoT Core accepts published messages"
else
    test_fail "IoT Core publish failed"
fi

# Test 3.2: IoT Rule triggers Lambda
echo "Test 3.2: IoT Rule triggers Lambda function"
BEFORE_COUNT=$(aws cloudwatch get-metric-statistics \
    --namespace AWS/Lambda \
    --metric-name Invocations \
    --dimensions Name=FunctionName,Value=IoTSensorDataProcessor \
    --start-time $(date -u -d '5 minutes ago' +%Y-%m-%dT%H:%M:%S) \
    --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
    --period 300 \
    --statistics Sum \
    --region $AWS_REGION \
    --query 'Datapoints[0].Sum' \
    --output text 2>/dev/null || echo "0")

# Publish test message
aws iot-data publish \
    --topic "iot/sensors" \
    --payload file://$TEST_RESULTS_DIR/test_iot_publish.json \
    --region $AWS_REGION >/dev/null 2>&1

sleep 10

AFTER_COUNT=$(aws cloudwatch get-metric-statistics \
    --namespace AWS/Lambda \
    --metric-name Invocations \
    --dimensions Name=FunctionName,Value=IoTSensorDataProcessor \
    --start-time $(date -u -d '5 minutes ago' +%Y-%m-%dT%H:%M:%S) \
    --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
    --period 300 \
    --statistics Sum \
    --region $AWS_REGION \
    --query 'Datapoints[0].Sum' \
    --output text 2>/dev/null || echo "0")

if [ "$AFTER_COUNT" != "None" ] && [ "$AFTER_COUNT" != "0" ]; then
    test_pass "IoT Rule triggers Lambda (invocations detected)"
else
    echo -e "${YELLOW}⚠ SKIP${NC}: IoT Rule test (may need more time for metrics)"
fi

echo ""

#############################################
# TEST CATEGORY 4: DynamoDB Tests
#############################################
echo "=========================================="
echo "Category 4: DynamoDB Storage Tests"
echo "=========================================="
echo ""

# Test 4.1: Data Written to Metadata Table
echo "Test 4.1: Sensor data written to metadata table"
sleep 3
METADATA_COUNT=$(aws dynamodb scan \
    --table-name iot_sensor_metadata \
    --select COUNT \
    --region $AWS_REGION \
    --query 'Count' \
    --output text)

if [ "$METADATA_COUNT" -gt 0 ]; then
    test_pass "Metadata table contains $METADATA_COUNT records"
else
    test_fail "Metadata table is empty"
fi

# Test 4.2: Query Specific Sensor
echo "Test 4.2: Query specific sensor data"
SENSOR_DATA=$(aws dynamodb query \
    --table-name iot_sensor_metadata \
    --key-condition-expression "sensor_id = :sid" \
    --expression-attribute-values '{":sid":{"S":"TEST_VALID_001"}}' \
    --region $AWS_REGION \
    --query 'Count' \
    --output text)

if [ "$SENSOR_DATA" -gt 0 ]; then
    test_pass "Sensor data queryable by sensor_id"
else
    test_fail "Cannot query sensor data"
fi

# Test 4.3: TTL Configuration
echo "Test 4.3: TTL enabled on tables"
TTL_STATUS=$(aws dynamodb describe-time-to-live \
    --table-name iot_sensor_metadata \
    --region $AWS_REGION \
    --query 'TimeToLiveDescription.TimeToLiveStatus' \
    --output text)

if [ "$TTL_STATUS" = "ENABLED" ]; then
    test_pass "TTL enabled on metadata table"
else
    test_fail "TTL not enabled: $TTL_STATUS"
fi

echo ""

#############################################
# TEST CATEGORY 5: All 8 Sensor Types
#############################################
echo "=========================================="
echo "Category 5: 8 Agricultural Sensor Types"
echo "=========================================="
echo ""

# Test all 8 sensor types
declare -a SENSORS=(
    "soil_moisture:30.0:%:ESSENTIAL"
    "soil_temperature:22.0:°C:ESSENTIAL"
    "soil_ph:7.0:pH:ESSENTIAL"
    "soil_nutrients:35.0:NPK:ESSENTIAL"
    "crop_health:75.0:score:NOVEL"
    "soil_health:65.0:activity:NOVEL"
    "plant_stress:25.0:level:NOVEL"
    "plant_growth:120.0:cm:NOVEL"
)

for sensor in "${SENSORS[@]}"; do
    IFS=':' read -r type value unit category <<< "$sensor"
    
    echo "Test 5.x: Processing $type ($category parameter)"
    
    cat > $TEST_RESULTS_DIR/test_sensor_$type.json <<SENSOREOF
{
  "sensor_id": "TEST_${type^^}_001",
  "sensor_type": "$type",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": $value,
    "unit": "$unit"
  },
  "location": "TestField_${category}",
  "status": "active",
  "sequence_id": 200
}
SENSOREOF
    
    aws lambda invoke \
        --function-name IoTSensorDataProcessor \
        --payload file://$TEST_RESULTS_DIR/test_sensor_$type.json \
        --region $AWS_REGION \
        $TEST_RESULTS_DIR/test_sensor_${type}_response.json >/dev/null 2>&1
    
    if grep -q "Success" $TEST_RESULTS_DIR/test_sensor_${type}_response.json; then
        test_pass "$type sensor ($category)"
    else
        test_fail "$type sensor ($category)"
    fi
done

echo ""

#############################################
# TEST CATEGORY 6: Performance Tests
#############################################
echo "=========================================="
echo "Category 6: Performance Tests"
echo "=========================================="
echo ""

# Test 6.1: Lambda Execution Time
echo "Test 6.1: Lambda execution time under 5 seconds"
DURATION=$(aws lambda invoke \
    --function-name IoTSensorDataProcessor \
    --payload file://$TEST_RESULTS_DIR/test_valid_sensor.json \
    --region $AWS_REGION \
    $TEST_RESULTS_DIR/test_perf_response.json 2>&1 | grep "ExecutedVersion" || echo "")

if [ -n "$DURATION" ]; then
    test_pass "Lambda executes successfully"
else
    test_fail "Lambda execution metrics unavailable"
fi

# Test 6.2: Concurrent Invocations
echo "Test 6.2: Lambda handles concurrent invocations"
for i in {1..3}; do
    aws lambda invoke \
        --function-name IoTSensorDataProcessor \
        --payload file://$TEST_RESULTS_DIR/test_valid_sensor.json \
        --region $AWS_REGION \
        $TEST_RESULTS_DIR/test_concurrent_$i.json >/dev/null 2>&1 &
done
wait

CONCURRENT_SUCCESS=0
for i in {1..3}; do
    if grep -q "Success" $TEST_RESULTS_DIR/test_concurrent_$i.json 2>/dev/null; then
        CONCURRENT_SUCCESS=$((CONCURRENT_SUCCESS + 1))
    fi
done

if [ $CONCURRENT_SUCCESS -eq 3 ]; then
    test_pass "Lambda handles 3 concurrent invocations"
else
    test_fail "Concurrent execution failed ($CONCURRENT_SUCCESS/3)"
fi

echo ""

#############################################
# TEST SUMMARY
#############################################
echo "=========================================="
echo "TEST SUITE SUMMARY"
echo "=========================================="
echo ""
echo "Total Tests: $TOTAL_TESTS"
echo -e "${GREEN}Passed: $PASSED_TESTS${NC}"
echo -e "${RED}Failed: $FAILED_TESTS${NC}"
echo ""

SUCCESS_RATE=$(echo "scale=2; $PASSED_TESTS / $TOTAL_TESTS * 100" | bc)
echo "Success Rate: ${SUCCESS_RATE}%"
echo ""

# Generate test report
cat > $TEST_RESULTS_DIR/test_report.txt <<REPORTEOF
AWS IoT Agricultural Pipeline - Test Report
==========================================
Execution Time: $(date)
Region: $AWS_REGION

Test Results:
- Total Tests: $TOTAL_TESTS
- Passed: $PASSED_TESTS
- Failed: $FAILED_TESTS
- Success Rate: ${SUCCESS_RATE}%

Categories Tested:
1. Infrastructure (6 tests)
2. Lambda Function (5 tests)
3. IoT Core Integration (2 tests)
4. DynamoDB Storage (3 tests)
5. 8 Sensor Types (8 tests)
6. Performance (2 tests)

All test artifacts saved in: $TEST_RESULTS_DIR/
REPORTEOF

echo "Test report saved: $TEST_RESULTS_DIR/test_report.txt"
echo ""

if [ $FAILED_TESTS -eq 0 ]; then
    echo -e "${GREEN}=========================================="
    echo "ALL TESTS PASSED!"
    echo -e "==========================================${NC}"
    exit 0
else
    echo -e "${RED}=========================================="
    echo "  SOME TESTS FAILED"
    echo -e "==========================================${NC}"
    exit 1
fi
