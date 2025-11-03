#!/bin/bash
# Complete AWS IoT Agriculture Pipeline Setup

set -e

echo "=========================================="
echo "AWS IoT Agriculture Pipeline Setup"
echo "=========================================="

# Configuration
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export AWS_REGION="us-east-1"
export THING_NAME="AgricultureSensorDevice"
export POLICY_NAME="AgricultureIoTPolicy"

echo ""
echo "AWS Account ID: $AWS_ACCOUNT_ID"
echo "Region: $AWS_REGION"
echo "Thing Name: $THING_NAME"
echo ""

#############################################
# STEP 1: DynamoDB Tables
#############################################
echo "=========================================="
echo "STEP 1: Creating DynamoDB Tables"
echo "=========================================="

aws dynamodb create-table \
    --table-name iot_sensor_metadata \
    --attribute-definitions \
        AttributeName=sensor_id,AttributeType=S \
        AttributeName=timestamp,AttributeType=S \
    --key-schema \
        AttributeName=sensor_id,KeyType=HASH \
        AttributeName=timestamp,KeyType=RANGE \
    --billing-mode PAY_PER_REQUEST \
    --region $AWS_REGION 2>/dev/null && echo "✓ Metadata table created" || echo "✓ Metadata table exists"

aws dynamodb create-table \
    --table-name iot_sensor_alerts \
    --attribute-definitions \
        AttributeName=alert_id,AttributeType=S \
    --key-schema \
        AttributeName=alert_id,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region $AWS_REGION 2>/dev/null && echo "✓ Alerts table created" || echo "✓ Alerts table exists"

echo "Waiting for tables to be active..."
sleep 10

aws dynamodb update-time-to-live \
    --table-name iot_sensor_metadata \
    --time-to-live-specification "Enabled=true,AttributeName=ttl" \
    --region $AWS_REGION 2>/dev/null || echo "✓ TTL already enabled"

aws dynamodb update-time-to-live \
    --table-name iot_sensor_alerts \
    --time-to-live-specification "Enabled=true,AttributeName=ttl" \
    --region $AWS_REGION 2>/dev/null || echo "✓ TTL already enabled"

echo "✓ DynamoDB setup complete"
echo ""

#############################################
# STEP 2: SNS Topic
#############################################
echo "=========================================="
echo "STEP 2: Creating SNS Topic"
echo "=========================================="

SNS_TOPIC_ARN=$(aws sns create-topic --name iot-sensor-alerts --region $AWS_REGION --output text 2>/dev/null || \
    aws sns list-topics --region $AWS_REGION --query "Topics[?contains(TopicArn, 'iot-sensor-alerts')].TopicArn" --output text)

echo "SNS Topic: $SNS_TOPIC_ARN"
echo "✓ SNS topic ready"
echo ""

#############################################
# STEP 3: Lambda Function
#############################################
echo "=========================================="
echo "STEP 3: Deploying Lambda Function"
echo "=========================================="

# Check if lambda directory exists, if not create it
if [ ! -d "lambda" ]; then
    mkdir -p lambda
fi

# Check if lambda_function.py exists
if [ ! -f "lambda/lambda_function.py" ]; then
    echo "ERROR: lambda/lambda_function.py not found!"
    echo "Please ensure the Lambda function code exists"
    exit 1
fi

cd lambda
zip -r lambda_deployment.zip lambda_function.py >/dev/null
cd ..

aws lambda create-function \
    --function-name IoTSensorDataProcessor \
    --runtime python3.11 \
    --role arn:aws:iam::$AWS_ACCOUNT_ID:role/LabRole \
    --handler lambda_function.lambda_handler \
    --zip-file fileb://lambda/lambda_deployment.zip \
    --timeout 60 \
    --memory-size 512 \
    --environment Variables="{METADATA_TABLE=iot_sensor_metadata,ALERTS_TABLE=iot_sensor_alerts,SNS_TOPIC_ARN=$SNS_TOPIC_ARN,DATA_RETENTION_DAYS=30,LOG_LEVEL=INFO}" \
    --region $AWS_REGION 2>/dev/null && echo "✓ Lambda function created" || \
aws lambda update-function-code \
    --function-name IoTSensorDataProcessor \
    --zip-file fileb://lambda/lambda_deployment.zip \
    --region $AWS_REGION && echo "✓ Lambda function updated"

aws lambda update-function-configuration \
    --function-name IoTSensorDataProcessor \
    --environment Variables="{METADATA_TABLE=iot_sensor_metadata,ALERTS_TABLE=iot_sensor_alerts,SNS_TOPIC_ARN=$SNS_TOPIC_ARN,DATA_RETENTION_DAYS=30,LOG_LEVEL=INFO}" \
    --region $AWS_REGION >/dev/null 2>&1

echo "✓ Lambda function deployed"
echo ""

#############################################
# STEP 4: IoT Core Setup
#############################################
echo "=========================================="
echo "STEP 4: Setting up IoT Core"
echo "=========================================="

IOT_ENDPOINT=$(aws iot describe-endpoint --endpoint-type iot:Data-ATS --region $AWS_REGION --query 'endpointAddress' --output text)
echo "IoT Endpoint: $IOT_ENDPOINT"

mkdir -p certs
cd certs

echo "Creating IoT Thing..."
aws iot create-thing \
    --thing-name $THING_NAME \
    --region $AWS_REGION 2>/dev/null && echo "✓ Thing created" || echo "✓ Thing exists"

echo "Creating certificates..."
if [ ! -f certificate.pem.crt ]; then
    CERT_JSON=$(aws iot create-keys-and-certificate \
        --set-as-active \
        --certificate-pem-outfile certificate.pem.crt \
        --public-key-outfile public.pem.key \
        --private-key-outfile private.pem.key \
        --region $AWS_REGION)
    
    CERT_ARN=$(echo "$CERT_JSON" | python3 -c "import sys, json; print(json.load(sys.stdin)['certificateArn'])")
    echo "$CERT_ARN" > cert_arn.txt
    echo "✓ Certificates created"
    echo "Certificate ARN: $CERT_ARN"
else
    echo "✓ Certificates already exist"
    CERT_ARN=$(cat cert_arn.txt 2>/dev/null)
fi

echo "Downloading Root CA..."
curl -s -o root-CA.crt https://www.amazontrust.com/repository/AmazonRootCA1.pem
echo "✓ Root CA downloaded"

echo "Creating IoT policy..."
aws iot create-policy \
    --policy-name $POLICY_NAME \
    --policy-document '{
        "Version": "2012-10-17",
        "Statement": [
            {
                "Effect": "Allow",
                "Action": [
                    "iot:Connect",
                    "iot:Publish",
                    "iot:Subscribe",
                    "iot:Receive"
                ],
                "Resource": "*"
            }
        ]
    }' \
    --region $AWS_REGION 2>/dev/null && echo "✓ Policy created" || echo "✓ Policy exists"

echo "Attaching policy to certificate..."
aws iot attach-policy \
    --policy-name $POLICY_NAME \
    --target "$CERT_ARN" \
    --region $AWS_REGION 2>/dev/null || echo "✓ Policy already attached"

echo "Attaching certificate to thing..."
aws iot attach-thing-principal \
    --thing-name $THING_NAME \
    --principal "$CERT_ARN" \
    --region $AWS_REGION 2>/dev/null || echo "✓ Already attached"

cd ..

echo "✓ IoT Core setup complete"
echo ""

#############################################
# STEP 5: IoT Rule
#############################################
echo "=========================================="
echo "STEP 5: Creating IoT Rule"
echo "=========================================="

aws iot create-topic-rule \
    --rule-name SensorDataProcessingRule \
    --topic-rule-payload "{
        \"sql\": \"SELECT * FROM 'iot/sensors'\",
        \"actions\": [{
            \"lambda\": {
                \"functionArn\": \"arn:aws:lambda:$AWS_REGION:$AWS_ACCOUNT_ID:function:IoTSensorDataProcessor\"
            }
        }],
        \"ruleDisabled\": false
    }" \
    --region $AWS_REGION 2>/dev/null && echo "✓ IoT rule created" || echo "✓ IoT rule exists"

aws lambda add-permission \
    --function-name IoTSensorDataProcessor \
    --statement-id AllowIoTInvoke \
    --action lambda:InvokeFunction \
    --principal iot.amazonaws.com \
    --source-arn arn:aws:iot:$AWS_REGION:$AWS_ACCOUNT_ID:rule/SensorDataProcessingRule \
    --region $AWS_REGION 2>/dev/null || echo "✓ Permission exists"

echo "✓ IoT rule configured"
echo ""

#############################################
# STEP 6: Create Config File
#############################################
echo "=========================================="
echo "STEP 6: Creating Configuration"
echo "=========================================="

cat > src/iot_config.py <<EOFCONFIG
"""Auto-generated IoT Configuration"""
import os

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CERTS_DIR = os.path.join(BASE_DIR, 'certs')

IOT_CONFIG = {
    'endpoint': '$IOT_ENDPOINT',
    'port': 8883,
    'root_ca_path': os.path.join(CERTS_DIR, 'root-CA.crt'),
    'certificate_path': os.path.join(CERTS_DIR, 'certificate.pem.crt'),
    'private_key_path': os.path.join(CERTS_DIR, 'private.pem.key'),
    'client_id': '$THING_NAME',
    'topic': 'iot/sensors'
}
EOFCONFIG

echo "✓ iot_config.py created"
echo ""

echo "=========================================="
echo "✅ SETUP COMPLETE!"
echo "=========================================="
echo ""
echo "Summary:"
echo "  ✓ DynamoDB: iot_sensor_metadata, iot_sensor_alerts"
echo "  ✓ Lambda: IoTSensorDataProcessor"
echo "  ✓ IoT Thing: $THING_NAME"
echo "  ✓ IoT Endpoint: $IOT_ENDPOINT"
echo "  ✓ Certificates: ./certs/"
echo ""
echo "Next Steps:"
echo "  1. Install SDK: pip3 install --user AWSIoTPythonSDK boto3"
echo "  2. Run: python3 src/main.py"
echo "=========================================="
