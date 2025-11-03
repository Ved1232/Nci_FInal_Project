#!/bin/bash
################################################################################
# AWS IoT Agricultural Pipeline - Complete Rebuild Script
# This script rebuilds the entire IoT pipeline from scratch
################################################################################

set -e  # Exit on any error

echo "=========================================="
echo "AWS IoT Agricultural Pipeline"
echo "Complete Rebuild & Deployment"
echo "=========================================="
echo ""

# Get AWS configuration
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export AWS_REGION="us-east-1"
export THING_NAME="AgricultureSensorDevice"
export POLICY_NAME="AgricultureIoTPolicy"

echo "Account ID: $AWS_ACCOUNT_ID"
echo "Region: $AWS_REGION"
echo ""

#############################################
# STEP 1: Create DynamoDB Tables
#############################################
echo "=========================================="
echo "STEP 1: Creating DynamoDB Tables"
echo "=========================================="

# Create Metadata Table
echo "Creating iot_sensor_metadata table..."
aws dynamodb create-table \
    --table-name iot_sensor_metadata \
    --attribute-definitions \
        AttributeName=sensor_id,AttributeType=S \
        AttributeName=timestamp,AttributeType=S \
    --key-schema \
        AttributeName=sensor_id,KeyType=HASH \
        AttributeName=timestamp,KeyType=RANGE \
    --billing-mode PAY_PER_REQUEST \
    --region $AWS_REGION 2>/dev/null && echo " Metadata table created" || echo " Metadata table exists"

# Create Alerts Table
echo "Creating iot_sensor_alerts table..."
aws dynamodb create-table \
    --table-name iot_sensor_alerts \
    --attribute-definitions \
        AttributeName=alert_id,AttributeType=S \
    --key-schema \
        AttributeName=alert_id,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region $AWS_REGION 2>/dev/null && echo " Alerts table created" || echo " Alerts table exists"

echo "Waiting for tables to be active..."
sleep 10

# Enable TTL on tables
echo "Enabling TTL..."
aws dynamodb update-time-to-live \
    --table-name iot_sensor_metadata \
    --time-to-live-specification "Enabled=true,AttributeName=ttl" \
    --region $AWS_REGION 2>/dev/null || echo " TTL already enabled on metadata"

aws dynamodb update-time-to-live \
    --table-name iot_sensor_alerts \
    --time-to-live-specification "Enabled=true,AttributeName=ttl" \
    --region $AWS_REGION 2>/dev/null || echo " TTL already enabled on alerts"

echo " DynamoDB tables ready"
echo ""

#############################################
# STEP 2: Create SNS Topic
#############################################
echo "=========================================="
echo "STEP 2: Creating SNS Topic"
echo "=========================================="

SNS_TOPIC_ARN=$(aws sns create-topic \
    --name iot-sensor-alerts \
    --region $AWS_REGION \
    --output text 2>/dev/null || \
    aws sns list-topics --region $AWS_REGION \
    --query "Topics[?contains(TopicArn, 'iot-sensor-alerts')].TopicArn" \
    --output text)

echo "SNS Topic ARN: $SNS_TOPIC_ARN"
echo " SNS topic ready"
echo ""

#############################################
# STEP 3: Deploy Lambda Function
#############################################
echo "=========================================="
echo "STEP 3: Deploying Lambda Function"
echo "=========================================="

# Ensure Lambda code exists
if [ ! -f "lambda/lambda_function.py" ]; then
    echo "ERROR: lambda/lambda_function.py not found!"
    echo "Creating Lambda function..."
    mkdir -p lambda
    
    # Create Lambda function inline
    cat > lambda/lambda_function.py <<'LAMBDAEOF'
import json
import boto3
import time
import os
from datetime import datetime, timezone
from decimal import Decimal
import logging
from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(os.environ.get('LOG_LEVEL', 'INFO'))

dynamodb = boto3.resource('dynamodb')
sns = boto3.client('sns')
cloudwatch = boto3.client('cloudwatch')

METADATA_TABLE = os.environ.get('METADATA_TABLE', 'iot_sensor_metadata')
ALERTS_TABLE = os.environ.get('ALERTS_TABLE', 'iot_sensor_alerts')
SNS_TOPIC_ARN = os.environ.get('SNS_TOPIC_ARN', '')
DATA_RETENTION_DAYS = int(os.environ.get('DATA_RETENTION_DAYS', '30'))

ALERT_THRESHOLDS = {
    'soil_moisture': {'min': 15.0, 'max': 55.0, 'unit': '%'},
    'soil_temperature': {'min': 10.0, 'max': 35.0, 'unit': '°C'},
    'soil_ph': {'min': 6.0, 'max': 8.0, 'unit': 'pH'},
    'soil_nutrients': {'min': 15.0, 'max': 45.0, 'unit': 'NPK'},
    'crop_health': {'min': 40.0, 'max': 100.0, 'unit': 'score'},
    'soil_health': {'min': 30.0, 'max': 100.0, 'unit': 'activity'},
    'plant_stress': {'min': 0.0, 'max': 40.0, 'unit': 'level'},
    'plant_growth': {'min': 0.0, 'max': 250.0, 'unit': 'cm'}
}

def convert_floats_to_decimal(obj):
    if isinstance(obj, list):
        return [convert_floats_to_decimal(item) for item in obj]
    elif isinstance(obj, dict):
        return {key: convert_floats_to_decimal(value) for key, value in obj.items()}
    elif isinstance(obj, float):
        return Decimal(str(obj))
    return obj

def lambda_handler(event, context):
    logger.info(f"Received event with {len(str(event))} bytes")
    try:
        records = parse_event(event)
        if not records:
            return {'statusCode': 400, 'body': json.dumps('No valid records')}
        
        results = process_sensor_records(records)
        logger.info(f"Processed {results['processed']} records, {results['alerts']} alerts")
        
        return {
            'statusCode': 200,
            'body': json.dumps({
                'message': 'Success',
                'records_processed': results['processed'],
                'alerts_triggered': results['alerts']
            })
        }
    except Exception as e:
        logger.error(f"Error: {str(e)}", exc_info=True)
        return {'statusCode': 500, 'body': json.dumps({'error': str(e)})}

def parse_event(event):
    records = []
    if 'sensor_id' in event:
        records = [event]
    elif 'Records' in event:
        for record in event['Records']:
            records.append(json.loads(record['body']) if 'body' in record else record)
    elif isinstance(event, list):
        records = event
    logger.info(f"Parsed {len(records)} records")
    return records

def process_sensor_records(records):
    results = {'processed': 0, 'alerts': 0, 'errors': 0}
    metadata_items = []
    alert_items = []
    
    for record in records:
        try:
            sensor_data = validate_and_enrich(record)
            if not sensor_data:
                results['errors'] += 1
                continue
            
            metadata_items.append(prepare_metadata_item(sensor_data))
            alert_item = check_and_prepare_alert(sensor_data)
            if alert_item:
                alert_items.append(alert_item)
                results['alerts'] += 1
            results['processed'] += 1
        except Exception as e:
            logger.error(f"Record error: {str(e)}")
            results['errors'] += 1
    
    if metadata_items:
        batch_write_items(METADATA_TABLE, metadata_items)
    if alert_items:
        batch_write_items(ALERTS_TABLE, alert_items)
    
    return results

def validate_and_enrich(record):
    try:
        sensor_id = record.get('sensor_id')
        sensor_type = record.get('sensor_type')
        timestamp = record.get('timestamp')
        
        if not all([sensor_id, sensor_type, timestamp]):
            return None
        
        if 'reading' in record:
            value = float(record['reading'].get('value', 0))
            unit = record['reading'].get('unit', '')
        else:
            value = float(record.get('value', 0))
            unit = record.get('unit', '')
        
        return {
            'sensor_id': sensor_id,
            'sensor_type': sensor_type,
            'timestamp': timestamp,
            'value': value,
            'unit': unit,
            'location': record.get('location', 'unknown'),
            'status': record.get('status', 'active'),
            'metadata': record.get('metadata', {}),
            'sequence_id': record.get('sequence_id', 0)
        }
    except Exception as e:
        logger.error(f"Validation error: {str(e)}")
        return None

def prepare_metadata_item(sensor_data):
    return {
        'sensor_id': sensor_data['sensor_id'],
        'timestamp': sensor_data['timestamp'],
        'sensor_type': sensor_data['sensor_type'],
        'value': Decimal(str(sensor_data['value'])),
        'unit': sensor_data['unit'],
        'location': sensor_data['location'],
        'status': sensor_data['status'],
        'sequence_id': sensor_data['sequence_id'],
        'processed_at': datetime.now(timezone.utc).isoformat(),
        'ttl': int(time.time()) + (DATA_RETENTION_DAYS * 24 * 60 * 60),
        'metadata': convert_floats_to_decimal(sensor_data.get('metadata', {}))
    }

def check_and_prepare_alert(sensor_data):
    sensor_type = sensor_data['sensor_type']
    value = sensor_data['value']
    thresholds = ALERT_THRESHOLDS.get(sensor_type)
    
    if not thresholds or (thresholds['min'] <= value <= thresholds['max']):
        return None
    
    alert_type = "CRITICAL_LOW" if value < thresholds['min'] else "CRITICAL_HIGH"
    alert_message = f"{alert_type}: {sensor_type} at {sensor_data['location']} = {value}{sensor_data['unit']}"
    
    return {
        'alert_id': f"{sensor_data['sensor_id']}_{int(time.time() * 1000)}",
        'sensor_id': sensor_data['sensor_id'],
        'timestamp': sensor_data['timestamp'],
        'sensor_type': sensor_data['sensor_type'],
        'value': Decimal(str(value)),
        'unit': sensor_data['unit'],
        'location': sensor_data['location'],
        'alert_type': alert_type,
        'severity': 'CRITICAL',
        'alert_message': alert_message,
        'alert_status': 'ACTIVE',
        'created_at': datetime.now(timezone.utc).isoformat(),
        'ttl': int(time.time()) + (7 * 24 * 60 * 60)
    }

def batch_write_items(table_name, items):
    if not items:
        return
    table = dynamodb.Table(table_name)
    batch_size = 25
    for i in range(0, len(items), batch_size):
        batch = items[i:i + batch_size]
        try:
            with table.batch_writer() as writer:
                for item in batch:
                    writer.put_item(Item=item)
            logger.info(f"Wrote {len(batch)} items to {table_name}")
        except ClientError as e:
            logger.error(f"Batch write error: {str(e)}")
LAMBDAEOF
fi

# Package Lambda
echo "Packaging Lambda function..."
cd lambda
zip -q -r lambda_deployment.zip lambda_function.py
cd ..

# Deploy Lambda
echo "Deploying Lambda function..."
aws lambda create-function \
    --function-name IoTSensorDataProcessor \
    --runtime python3.11 \
    --role arn:aws:iam::$AWS_ACCOUNT_ID:role/LabRole \
    --handler lambda_function.lambda_handler \
    --zip-file fileb://lambda/lambda_deployment.zip \
    --timeout 60 \
    --memory-size 512 \
    --environment Variables="{METADATA_TABLE=iot_sensor_metadata,ALERTS_TABLE=iot_sensor_alerts,SNS_TOPIC_ARN=$SNS_TOPIC_ARN,DATA_RETENTION_DAYS=30,LOG_LEVEL=INFO}" \
    --region $AWS_REGION 2>/dev/null && echo " Lambda created" || \
aws lambda update-function-code \
    --function-name IoTSensorDataProcessor \
    --zip-file fileb://lambda/lambda_deployment.zip \
    --region $AWS_REGION && echo " Lambda updated"

echo " Lambda function deployed"
echo ""

#############################################
# STEP 4: Setup IoT Core
#############################################
echo "=========================================="
echo "STEP 4: Setting up IoT Core"
echo "=========================================="

# Get IoT endpoint
IOT_ENDPOINT=$(aws iot describe-endpoint --endpoint-type iot:Data-ATS --region $AWS_REGION --query 'endpointAddress' --output text)
echo "IoT Endpoint: $IOT_ENDPOINT"

# Create directories
mkdir -p certs

# Create IoT Thing
echo "Creating IoT Thing..."
aws iot create-thing \
    --thing-name $THING_NAME \
    --region $AWS_REGION 2>/dev/null && echo " Thing created" || echo " Thing exists"

# Create Certificates
echo "Creating certificates..."
cd certs
if [ ! -f certificate.pem.crt ]; then
    CERT_JSON=$(aws iot create-keys-and-certificate \
        --set-as-active \
        --certificate-pem-outfile certificate.pem.crt \
        --public-key-outfile public.pem.key \
        --private-key-outfile private.pem.key \
        --region $AWS_REGION)
    
    CERT_ARN=$(echo "$CERT_JSON" | python3 -c "import sys, json; print(json.load(sys.stdin)['certificateArn'])")
    echo "$CERT_ARN" > cert_arn.txt
    echo " Certificates created"
else
    echo " Certificates exist"
    CERT_ARN=$(cat cert_arn.txt 2>/dev/null)
fi

# Download Root CA
echo "Downloading Root CA..."
curl -s -o root-CA.crt https://www.amazontrust.com/repository/AmazonRootCA1.pem
echo " Root CA downloaded"

cd ..

# Create IoT Policy
echo "Creating IoT policy..."
aws iot create-policy \
    --policy-name $POLICY_NAME \
    --policy-document '{
        "Version": "2012-10-17",
        "Statement": [{
            "Effect": "Allow",
            "Action": ["iot:Connect", "iot:Publish", "iot:Subscribe", "iot:Receive"],
            "Resource": "*"
        }]
    }' \
    --region $AWS_REGION 2>/dev/null && echo " Policy created" || echo " Policy exists"

# Attach policy to certificate
echo "Attaching policy to certificate..."
aws iot attach-policy \
    --policy-name $POLICY_NAME \
    --target "$CERT_ARN" \
    --region $AWS_REGION 2>/dev/null || echo " Policy already attached"

# Attach certificate to thing
echo "Attaching certificate to thing..."
aws iot attach-thing-principal \
    --thing-name $THING_NAME \
    --principal "$CERT_ARN" \
    --region $AWS_REGION 2>/dev/null || echo " Certificate already attached"

echo " IoT Core setup complete"
echo ""

#############################################
# STEP 5: Create IoT Rule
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
    --region $AWS_REGION 2>/dev/null && echo " IoT rule created" || echo " IoT rule exists"

# Grant IoT permission to invoke Lambda
aws lambda add-permission \
    --function-name IoTSensorDataProcessor \
    --statement-id AllowIoTInvoke \
    --action lambda:InvokeFunction \
    --principal iot.amazonaws.com \
    --source-arn arn:aws:iot:$AWS_REGION:$AWS_ACCOUNT_ID:rule/SensorDataProcessingRule \
    --region $AWS_REGION 2>/dev/null || echo " Permission exists"

echo " IoT rule configured"
echo ""

#############################################
# STEP 6: Create IoT Configuration File
#############################################
echo "=========================================="
echo "STEP 6: Creating Configuration Files"
echo "=========================================="

# Create iot_config.py
cat > src/iot_config.py <<CONFIGEOF
"""Auto-generated IoT Configuration"""
import os

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CERTS_DIR = os.path.join(BASE_DIR, 'certs')

IOT_CONFIG = {
    'endpoint': '$IOT_ENDPOINT',
    'port': 443,
    'use_websocket': True,
    'root_ca_path': os.path.join(CERTS_DIR, 'root-CA.crt'),
    'certificate_path': os.path.join(CERTS_DIR, 'certificate.pem.crt'),
    'private_key_path': os.path.join(CERTS_DIR, 'private.pem.key'),
    'client_id': '$THING_NAME',
    'topic': 'iot/sensors'
}
CONFIGEOF

echo " iot_config.py created"

# Verify file structure
echo ""
echo "Verifying file structure..."
ls -lh certs/ | grep -E "root-CA|certificate|private" && echo " Certificates OK"
[ -f src/main.py ] && echo " main.py exists" || echo "⚠ main.py missing"
[ -f src/sensor_generator.py ] && echo " sensor_generator.py exists" || echo "⚠ sensor_generator.py missing"
[ -f src/config_manager.py ] && echo " config_manager.py exists" || echo "⚠ config_manager.py missing"
echo ""

echo "=========================================="
echo "✅ REBUILD COMPLETE!"
echo "=========================================="
echo ""
echo "Infrastructure Summary:"
echo "   DynamoDB Tables: iot_sensor_metadata, iot_sensor_alerts"
echo "   Lambda Function: IoTSensorDataProcessor"
echo "   SNS Topic: iot-sensor-alerts"
echo "   IoT Thing: $THING_NAME"
echo "   IoT Endpoint: $IOT_ENDPOINT"
echo "   IoT Rule: SensorDataProcessingRule"
echo "   Certificates: ./certs/"
echo "   Configuration: ./src/iot_config.py"
echo ""
echo "=========================================="
echo "Ready to Start!"
echo "=========================================="
echo ""
echo "Run your IoT simulator:"
echo "  python3 src/main.py"
echo ""
echo "Monitor the pipeline:"
echo "  ./monitor_pipeline.sh"
echo ""
echo "=========================================="
