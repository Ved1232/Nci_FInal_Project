#!/bin/bash
# End-to-End Integration Test

echo "=========================================="
echo "Integration Test: Complete Data Flow"
echo "=========================================="
echo ""

# Step 1: Publish to IoT Core
echo "Step 1: Publishing sensor data to IoT Core..."
cat > /tmp/integration_test.json <<INTTEST
{
  "sensor_id": "INTEGRATION_TEST_001",
  "sensor_type": "crop_health",
  "timestamp": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "reading": {
    "value": 88.5,
    "unit": "score"
  },
  "location": "IntegrationField",
  "status": "active",
  "sequence_id": 999
}
INTTEST

aws iot-data publish \
    --topic "iot/sensors" \
    --payload file:///tmp/integration_test.json \
    --region us-east-1

echo " Data published to IoT Core"

# Step 2: Wait for processing
echo ""
echo "Step 2: Waiting for Lambda processing (10 seconds)..."
sleep 10

# Step 3: Verify in DynamoDB
echo ""
echo "Step 3: Verifying data in DynamoDB..."
RESULT=$(aws dynamodb query \
    --table-name iot_sensor_metadata \
    --key-condition-expression "sensor_id = :sid" \
    --expression-attribute-values '{":sid":{"S":"INTEGRATION_TEST_001"}}' \
    --region us-east-1 \
    --query 'Count' \
    --output text)

if [ "$RESULT" -gt 0 ]; then
    echo " Data found in DynamoDB!"
    echo ""
    echo "Data Flow: IoT Core → Lambda → DynamoDB "
else
    echo "Data not found in DynamoDB"
    echo "Integration test FAILED"
fi
