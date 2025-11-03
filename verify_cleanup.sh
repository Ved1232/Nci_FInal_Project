#!/bin/bash
echo "Verifying cleanup..."
echo ""

echo "Checking running processes:"
ps aux | grep main.py | grep -v grep || echo "   No simulator running"
echo ""

echo "Checking AWS resources:"
aws lambda get-function --function-name IoTSensorDataProcessor --region us-east-1 2>&1 | grep -q "ResourceNotFoundException" && echo "   Lambda deleted" || echo "  ⚠ Lambda still exists"

aws dynamodb describe-table --table-name iot_sensor_metadata --region us-east-1 2>&1 | grep -q "ResourceNotFoundException" && echo "   Metadata table deleted" || echo "  ⚠ Metadata table still exists"

aws iot describe-thing --thing-name AgricultureSensorDevice --region us-east-1 2>&1 | grep -q "ResourceNotFoundException" && echo "   IoT Thing deleted" || echo "  ⚠ IoT Thing still exists"

echo ""
echo "Cleanup verification complete!"
