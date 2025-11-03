#!/usr/bin/env python3
"""
Agricultural IoT Sensor Data Processor
Stores data directly to DynamoDB and Timestream without Lambda
"""

import time
import json
import logging
import signal
import sys
import os
import boto3
from datetime import datetime

# Configure logging
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
    handlers=[logging.StreamHandler(sys.stdout)]
)
logger = logging.getLogger(__name__)

class DirectDataProcessor:
    """Processes and stores sensor data directly to AWS services"""
    
    def __init__(self):
        # AWS clients
        self.dynamodb = boto3.resource('dynamodb')
        self.timestream = boto3.client('timestream-write')
        self.sns = boto3.client('sns')
        
        # Tables
        self.metadata_table = self.dynamodb.Table('iot_sensor_metadata')
        self.alerts_table = self.dynamodb.Table('iot_sensor_alerts')
        
    def process_sensor_data(self, sensor_data):
        """Process sensor data and store in all services"""
        try:
            sensor_id = sensor_data["sensor_id"]
            value = sensor_data["reading"]["value"]
            
            logger.info(f"📊 Processing {sensor_id}: {value}")
            
            # Store in DynamoDB
            self.store_in_dynamodb(sensor_data)
            
            # Store in Timestream
            self.store_in_timestream(sensor_data)
            
            # Check for alerts
            self.check_alerts(sensor_data)
            
            return True
            
        except Exception as e:
            logger.error(f"❌ Error processing data: {e}")
            return False
    
    def store_in_dynamodb(self, sensor_data):
        """Store sensor data in DynamoDB"""
        try:
            item = {
                'sensor_id': sensor_data["sensor_id"],
                'timestamp': sensor_data["timestamp"],
                'value': sensor_data["reading"]["value"],
                'sensor_type': sensor_data["sensor_type"],
                'location': sensor_data["location"],
                'unit': sensor_data["reading"]["unit"],
                'status': sensor_data["status"],
                'expiry_time': int(time.time()) + (30 * 24 * 60 * 60)  # 30 days TTL
            }
            
            self.metadata_table.put_item(Item=item)
            logger.debug(f"✅ Stored in DynamoDB: {sensor_data['sensor_id']}")
            
        except Exception as e:
            logger.error(f"❌ DynamoDB storage error: {e}")
    
    def store_in_timestream(self, sensor_data):
        """Store sensor data in Timestream"""
        try:
            record = {
                'Dimensions': [
                    {'Name': 'sensor_id', 'Value': sensor_data["sensor_id"]},
                    {'Name': 'sensor_type', 'Value': sensor_data["sensor_type"]},
                    {'Name': 'location', 'Value': sensor_data["location"]}
                ],
                'MeasureName': 'sensor_measurement',
                'MeasureValue': str(sensor_data["reading"]["value"]),
                'MeasureValueType': 'DOUBLE',
                'Time': str(int(datetime.utcnow().timestamp() * 1000))
            }
            
            self.timestream.write_records(
                DatabaseName='iot_sensor_db',
                TableName='sensor_measurements',
                Records=[record]
            )
            logger.debug(f"✅ Stored in Timestream: {sensor_data['sensor_id']}")
            
        except Exception as e:
            logger.error(f"❌ Timestream storage error: {e}")
    
    def check_alerts(self, sensor_data):
        """Check for alert conditions"""
        try:
            value = sensor_data["reading"]["value"]
            sensor_type = sensor_data["sensor_type"]
            
            # Define alert thresholds
            thresholds = {
                'soil_moisture': {'min': 20, 'max': 80},
                'soil_temperature': {'min': 5, 'max': 40},
                'soil_ph': {'min': 5.5, 'max': 8.0},
                'soil_nutrients': {'min': 200, 'max': 500}
            }
            
            sensor_threshold = thresholds.get(sensor_type, {'min': 0, 'max': 100})
            
            if value < sensor_threshold['min'] or value > sensor_threshold['max']:
                self.create_alert(sensor_data, value, sensor_threshold)
                
        except Exception as e:
            logger.error(f"❌ Alert check error: {e}")
    
    def create_alert(self, sensor_data, value, threshold):
        """Create alert record"""
        try:
            alert_type = "LOW" if value < threshold['min'] else "HIGH"
            alert_id = f"{sensor_data['sensor_id']}_{int(time.time())}"
            alert_message = f"{alert_type} value alert: {value} from {sensor_data['sensor_type']} sensor"
            
            # Store in alerts table
            self.alerts_table.put_item(Item={
                'alert_id': alert_id,
                'sensor_id': sensor_data['sensor_id'],
                'timestamp': sensor_data['timestamp'],
                'value': value,
                'sensor_type': sensor_data['sensor_type'],
                'location': sensor_data['location'],
                'alert_message': alert_message,
                'alert_status': 'ACTIVE',
                'expiry_time': int(time.time()) + (7 * 24 * 60 * 60)  # 7 days TTL
            })
            
            logger.warning(f"🚨 ALERT: {alert_message}")
            
        except Exception as e:
            logger.error(f"❌ Alert creation error: {e}")

# Update your main_iot_core.py to use direct processing
def update_main_for_direct_processing():
    """Modify your main_iot_core.py to use direct processing"""
    
    # Add this to your imports
    imports_code = """
import boto3
from direct_processor import DirectDataProcessor
"""
    
    # Modify the IoTCoreAgriculturalSystem class
    class_code = """
class IoTCoreAgriculturalSystem:
    def __init__(self):
        self.iot_publisher = AWSIoTPublisher(**IOT_CONFIG)
        self.data_processor = DirectDataProcessor()  # Add this line
        self.generator = None
        self.shutdown_flag = False
        signal.signal(signal.SIGINT, self._graceful_shutdown)
        signal.signal(signal.SIGTERM, self._graceful_shutdown)
    
    def iot_data_handler(self, sensor_data):
        '''Process sensor data and send to IoT Core AND direct storage'''
        try:
            # Enhanced data structure
            iot_message = {
                "timestamp": sensor_data["timestamp"],
                "sensor": {
                    "id": sensor_data["sensor_id"],
                    "type": sensor_data["sensor_type"],
                    "location": sensor_data["location"],
                    "status": sensor_data["status"]
                },
                "data": {
                    "value": sensor_data["reading"]["value"],
                    "unit": sensor_data["reading"]["unit"],
                    "description": sensor_data["reading"].get("description", ""),
                    "sequence": sensor_data["sequence_id"],
                    "quality_score": sensor_data.get("quality_score", 1.0)
                },
                "metadata": sensor_data.get("metadata", {})
            }
            
            # Print to console
            logger.info(f" {sensor_data['sensor_id']}: {sensor_data['reading']['value']}{sensor_data['reading']['unit']}")
            
            # Send to IoT Core
            self.iot_publisher.publish_sensor_data(iot_message, "iot/sensors")
            
            # ALSO process directly to avoid Lambda dependency
            self.data_processor.process_sensor_data(sensor_data)
            
        except Exception as e:
            logger.error(f"Error in IoT data handler: {e}")
"""
    
    print("Add the above code to your main_iot_core.py file")

if __name__ == "__main__":
    update_main_for_direct_processing()