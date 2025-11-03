#!/bin/bash
echo "=========================================="
echo "AWS IoT Pipeline - COMPLETE CLEANUP"
echo "=========================================="
echo ""

# Stop any running simulators
echo "1. Stopping simulator processes..."
pkill -f "python3.*main.py"
echo "   ✓ Simulators stopped"
echo ""

# Delete IoT Rule
echo "2. Deleting IoT Rule..."
aws iot delete-topic-rule --rule-name SensorDataProcessingRule --region us-east-1 2>/dev/null && echo "   ✓ IoT Rule deleted" || echo "   - Rule not found"
echo ""

# Detach and delete IoT certificates
echo "3. Cleaning up IoT certificates..."
if [ -f certs/cert_arn.txt ]; then
    CERT_ARN=$(cat certs/cert_arn.txt)
    
    # Detach policy
    aws iot detach-policy --policy-name AgricultureIoTPolicy --target "$CERT_ARN" --region us-east-1 2>/dev/null
    
    # Detach from thing
    aws iot detach-thing-principal --thing-name AgricultureSensorDevice --principal "$CERT_ARN" --region us-east-1 2>/dev/null
    
    # Deactivate certificate
    CERT_ID=$(echo $CERT_ARN | awk -F'/' '{print $2}')
    aws iot update-certificate --certificate-id $CERT_ID --new-status INACTIVE --region us-east-1 2>/dev/null
    
    # Delete certificate
    aws iot delete-certificate --certificate-id $CERT_ID --force-delete --region us-east-1 2>/dev/null
    
    echo "   ✓ Certificate cleaned up"
fi
echo ""

# Delete IoT Policy
echo "4. Deleting IoT Policy..."
aws iot delete-policy --policy-name AgricultureIoTPolicy --region us-east-1 2>/dev/null && echo "   ✓ Policy deleted" || echo "   - Policy not found"
echo ""

# Delete IoT Thing
echo "5. Deleting IoT Thing..."
aws iot delete-thing --thing-name AgricultureSensorDevice --region us-east-1 2>/dev/null && echo "   ✓ Thing deleted" || echo "   - Thing not found"
echo ""

# Delete Lambda function
echo "6. Deleting Lambda function..."
aws lambda delete-function --function-name IoTSensorDataProcessor --region us-east-1 2>/dev/null && echo "   ✓ Lambda deleted" || echo "   - Lambda not found"
echo ""

# Delete DynamoDB tables
echo "7. Deleting DynamoDB tables..."
aws dynamodb delete-table --table-name iot_sensor_metadata --region us-east-1 2>/dev/null && echo "   ✓ Metadata table deleted" || echo "   - Table not found"
aws dynamodb delete-table --table-name iot_sensor_alerts --region us-east-1 2>/dev/null && echo "   ✓ Alerts table deleted" || echo "   - Table not found"
echo ""

# Delete SNS topic
echo "8. Deleting SNS topic..."
SNS_ARN=$(aws sns list-topics --region us-east-1 --query "Topics[?contains(TopicArn, 'iot-sensor-alerts')].TopicArn" --output text)
if [ -n "$SNS_ARN" ]; then
    aws sns delete-topic --topic-arn $SNS_ARN --region us-east-1
    echo "   ✓ SNS topic deleted"
else
    echo "   - SNS topic not found"
fi
echo ""

# Delete CloudWatch Log Groups
echo "9. Deleting CloudWatch logs..."
aws logs delete-log-group --log-group-name /aws/lambda/IoTSensorDataProcessor --region us-east-1 2>/dev/null && echo "   ✓ Log group deleted" || echo "   - Log group not found"
echo ""

echo "=========================================="
echo "✅ CLEANUP COMPLETE!"
echo "=========================================="
echo ""
echo "All AWS resources deleted:"
echo "  ✓ Simulator stopped"
echo "  ✓ IoT Core resources (Thing, Policy, Certificates, Rules)"
echo "  ✓ Lambda function"
echo "  ✓ DynamoDB tables"
echo "  ✓ SNS topic"
echo "  ✓ CloudWatch logs"
echo ""
echo "⚠️  NOTE: AWS Learner Lab resets automatically"
echo "    Your account will be clean when session ends"
echo "=========================================="
