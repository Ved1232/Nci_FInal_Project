"""
AWS Lambda Function for IoT Agricultural Sensor Data Processing
Fixed: Proper Decimal conversion for all numeric values
"""

import json
import boto3
import time
import os
from datetime import datetime, timezone
from decimal import Decimal
import logging
from typing import Dict, Any, List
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
    """Recursively convert all floats to Decimal for DynamoDB"""
    if isinstance(obj, list):
        return [convert_floats_to_decimal(item) for item in obj]
    elif isinstance(obj, dict):
        return {key: convert_floats_to_decimal(value) for key, value in obj.items()}
    elif isinstance(obj, float):
        return Decimal(str(obj))
    else:
        return obj

def lambda_handler(event, context):
    """Main Lambda handler"""
    logger.info(f"Received event with {len(str(event))} bytes")
    
    try:
        records = parse_event(event)
        
        if not records:
            logger.warning("No valid records found")
            return create_response(400, "No valid records")
        
        results = process_sensor_records(records)
        publish_metrics(results)
        
        logger.info(f"Processed {results['processed']} records, {results['alerts']} alerts, {results['errors']} errors")
        
        return create_response(200, {
            'message': 'Success',
            'records_processed': results['processed'],
            'alerts_triggered': results['alerts'],
            'errors': results['errors']
        })
        
    except Exception as e:
        logger.error(f"Lambda error: {str(e)}", exc_info=True)
        return create_response(500, {'error': str(e)})

def parse_event(event: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Parse incoming event"""
    records = []
    
    try:
        if 'sensor_id' in event:
            records = [event]
        elif 'Records' in event:
            for record in event['Records']:
                if 'body' in record:
                    records.append(json.loads(record['body']))
                else:
                    records.append(record)
        elif isinstance(event, list):
            records = event
        elif 'body' in event:
            body = json.loads(event['body']) if isinstance(event['body'], str) else event['body']
            records = [body] if isinstance(body, dict) else body
        
        logger.info(f"Parsed {len(records)} records")
        return records
        
    except Exception as e:
        logger.error(f"Parse error: {str(e)}")
        return []

def process_sensor_records(records: List[Dict[str, Any]]) -> Dict[str, int]:
    """Process sensor records"""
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
        send_alert_notifications(alert_items)
    
    return results

def validate_and_enrich(record: Dict[str, Any]) -> Dict[str, Any]:
    """Validate and enrich sensor data"""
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

def prepare_metadata_item(sensor_data: Dict[str, Any]) -> Dict[str, Any]:
    """Prepare DynamoDB metadata item with Decimal conversion"""
    current_time = datetime.now(timezone.utc).isoformat()
    expiry_time = int(time.time()) + (DATA_RETENTION_DAYS * 24 * 60 * 60)
    
    item = {
        'sensor_id': sensor_data['sensor_id'],
        'timestamp': sensor_data['timestamp'],
        'sensor_type': sensor_data['sensor_type'],
        'value': Decimal(str(sensor_data['value'])),
        'unit': sensor_data['unit'],
        'location': sensor_data['location'],
        'status': sensor_data['status'],
        'sequence_id': sensor_data['sequence_id'],
        'processed_at': current_time,
        'ttl': expiry_time
    }
    
    # Convert metadata dict (may contain floats)
    if sensor_data.get('metadata'):
        item['metadata'] = convert_floats_to_decimal(sensor_data['metadata'])
    
    return item

def check_and_prepare_alert(sensor_data: Dict[str, Any]):
    """Check thresholds and prepare alert"""
    sensor_type = sensor_data['sensor_type']
    value = sensor_data['value']
    
    thresholds = ALERT_THRESHOLDS.get(sensor_type)
    
    if not thresholds or (thresholds['min'] <= value <= thresholds['max']):
        return None
    
    alert_type = "CRITICAL_LOW" if value < thresholds['min'] else "CRITICAL_HIGH"
    severity = "CRITICAL" if abs(value - thresholds['min']) > 10 or abs(value - thresholds['max']) > 10 else "WARNING"
    
    alert_message = (
        f"{alert_type}: {sensor_type} sensor '{sensor_data['sensor_id']}' "
        f"at {sensor_data['location']} = {value}{sensor_data['unit']} "
        f"(threshold: {thresholds['min']}-{thresholds['max']}{thresholds['unit']})"
    )
    
    alert_id = f"{sensor_data['sensor_id']}_{int(time.time() * 1000)}"
    
    return {
        'alert_id': alert_id,
        'sensor_id': sensor_data['sensor_id'],
        'timestamp': sensor_data['timestamp'],
        'sensor_type': sensor_data['sensor_type'],
        'value': Decimal(str(value)),
        'unit': sensor_data['unit'],
        'location': sensor_data['location'],
        'alert_type': alert_type,
        'severity': severity,
        'alert_message': alert_message,
        'alert_status': 'ACTIVE',
        'created_at': datetime.now(timezone.utc).isoformat(),
        'ttl': int(time.time()) + (7 * 24 * 60 * 60)
    }

def batch_write_items(table_name: str, items: List[Dict[str, Any]]) -> None:
    """Batch write to DynamoDB"""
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

def send_alert_notifications(alert_items: List[Dict[str, Any]]) -> None:
    """Send SNS notifications"""
    if not SNS_TOPIC_ARN or not alert_items:
        return
    
    for alert in alert_items:
        try:
            if alert.get('severity') == 'CRITICAL':
                sns.publish(
                    TopicArn=SNS_TOPIC_ARN,
                    Subject=f"IoT Alert: {alert['sensor_id']}",
                    Message=alert['alert_message']
                )
                logger.info(f"SNS sent for {alert['alert_id']}")
        except ClientError as e:
            logger.error(f"SNS error: {str(e)}")

def publish_metrics(results: Dict[str, int]) -> None:
    """Publish CloudWatch metrics"""
    try:
        cloudwatch.put_metric_data(
            Namespace='IoTAgriculture',
            MetricData=[
                {'MetricName': 'RecordsProcessed', 'Value': results['processed'], 'Unit': 'Count'},
                {'MetricName': 'AlertsTriggered', 'Value': results['alerts'], 'Unit': 'Count'},
                {'MetricName': 'ProcessingErrors', 'Value': results['errors'], 'Unit': 'Count'}
            ]
        )
    except ClientError as e:
        logger.warning(f"CloudWatch error: {str(e)}")

def create_response(status_code: int, body: Any) -> Dict[str, Any]:
    """Create API response"""
    return {
        'statusCode': status_code,
        'headers': {'Content-Type': 'application/json'},
        'body': json.dumps(body, default=str)
    }
