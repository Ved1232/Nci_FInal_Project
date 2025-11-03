"""
Agricultural IoT System - IoT Core via HTTPS (Learner Lab Compatible)
Uses IoT Core Data API instead of MQTT for restricted networks
"""
import sys
import os
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import time
import json
import logging
import signal
import boto3
from ml.infra_predictor import predict_services


from sensor_generator import DummyIoTDataGenerator, SensorType
from config_manager import ConfigManager

try:
    from iot_config import IOT_CONFIG
except ImportError:
    print("Error: iot_config.py not found")
    sys.exit(1)

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(levelname)s - %(message)s',
    handlers=[logging.StreamHandler(sys.stdout)]
)
logger = logging.getLogger(__name__)

class IoTCoreHTTPSPublisher:
    """
    AWS IoT Core Publisher using HTTPS API (iot-data)
    This works in restricted networks where MQTT is blocked
    """
    
    def __init__(self, config):
        self.config = config
        # Use IoT Data API client (HTTPS)
        self.iot_data_client = boto3.client('iot-data', region_name='us-east-1')
        self.topic = config['topic']
        self.connected = True  # HTTPS doesn't need persistent connection
        logger.info(" IoT Core HTTPS Publisher initialized")
    
    def connect(self):
        """Test connection to IoT Core"""
        try:
            # Test by getting shadow (just to verify access)
            logger.info("Testing IoT Core HTTPS access...")
            self.iot_data_client.get_thing_shadow(thingName='AgricultureSensorDevice')
        except self.iot_data_client.exceptions.ResourceNotFoundException:
            # Thing shadow doesn't exist, but IoT Core is accessible
            logger.info("Connected to IoT Core via HTTPS")
            return True
        except Exception as e:
            # Try to publish a test message instead
            try:
                test_msg = {"test": "connection"}
                self.iot_data_client.publish(
                    topic='test/connection',
                    qos=1,
                    payload=json.dumps(test_msg)
                )
                logger.info("✅ Connected to IoT Core via HTTPS")
                return True
            except Exception as pub_error:
                logger.error(f"❌ IoT Core connection test failed: {pub_error}")
                return False
        return True
    
    def publish(self, data, topic=None):
        """
        Publish data to IoT Core using HTTPS
        This triggers IoT Rules just like MQTT
        """
        try:
            publish_topic = topic or self.topic
            
            # Publish via HTTPS
            response = self.iot_data_client.publish(
                topic=publish_topic,
                qos=1,  # QoS 1 = at least once delivery
                payload=json.dumps(data)
            )
            
            return True
        except Exception as e:
            logger.error(f"Publish error: {e}")
            return False
    
    def disconnect(self):
        """No persistent connection to close"""
        logger.info("Disconnected from IoT Core")

class AgriculturalIoTController:
    """Main IoT Controller"""
    
    def __init__(self):
        self.config = ConfigManager()
        self.iot_publisher = IoTCoreHTTPSPublisher(IOT_CONFIG)
        self.generator = None
        self.shutdown_flag = False
        self.stats = {'total': 0, 'success': 0, 'errors': 0}
        
        signal.signal(signal.SIGINT, self._graceful_shutdown)
    
    def _graceful_shutdown(self, signum, frame):
        logger.info(f"\n{'='*60}")
        logger.info(f"Shutting down...")
        logger.info(f"Stats: Total={self.stats['total']}, Success={self.stats['success']}, Errors={self.stats['errors']}")
        logger.info(f"{'='*60}")
        self.shutdown_flag = True
        if self.generator:
            self.generator.stop()
        self.iot_publisher.disconnect()
        sys.exit(0)
    
    def data_handler(self, sensor_data):
        """Process sensor data"""
        self.stats['total'] += 1

        logger.info(
            f" [{self.stats['total']}] {sensor_data['sensor_id']}: "
            f"{sensor_data['reading']['value']}{sensor_data['reading']['unit']}"
        )

    # Call ML predictor to recommend infra for each reading
        recommended_services = predict_services(sensor_data)
        logger.info(f"ML Infra Recommendation: {recommended_services}")

        if self.iot_publisher.publish(sensor_data):
            self.stats['success'] += 1
        else:
            self.stats['errors'] += 1
    

    
    def setup_sensors(self):
        """Setup 8 agricultural sensors"""
        logger.info("\n" + "="*60)
        logger.info("Agricultural IoT Sensor Network")
        logger.info("8 Essential & Novel Parameters")
        logger.info("="*60)
        
        self.generator = DummyIoTDataGenerator(output_callback=self.data_handler)
        
        sensors = [
            # Essential Parameters (4)
            ("MOIST_001", SensorType.SOIL_MOISTURE, "Field_A"),
            ("TEMP_001", SensorType.SOIL_TEMPERATURE, "Field_A"),
            ("PH_001", SensorType.SOIL_PH, "Field_A"),
            ("NUTR_001", SensorType.SOIL_NUTRIENTS, "Field_B"),
            # Novel Parameters (4)
            ("HEALTH_001", SensorType.CROP_HEALTH, "Field_B"),      # Multispectral Imaging
            ("SOILHLTH_001", SensorType.SOIL_HEALTH, "Field_C"),    # Microbial Activity
            ("STRESS_001", SensorType.PLANT_STRESS, "Field_C"),     # VOC Detection
            ("GROWTH_001", SensorType.PLANT_GROWTH, "Field_D")      # 3D Morphology
        ]
        
        for sid, stype, loc in sensors:
            self.generator.add_sensor(sid, stype, loc)
            logger.info(f"  ✓ {stype.value.replace('_', ' ').title()}: {sid} @ {loc}")
        
        logger.info("="*60 + "\n")
    
    def run(self):
        """Main loop"""
        logger.info("\n" + "="*60)
        logger.info("AWS IoT Core Agricultural System")
        logger.info("Connection: HTTPS (iot-data API)")
        logger.info("="*60)
        logger.info(f"Topic: {IOT_CONFIG['topic']}")
        logger.info(f"Region: us-east-1")
        logger.info("="*60 + "\n")
        
        if not self.iot_publisher.connect():
            logger.error("Failed to connect. Exiting.")
            return
        
        self.setup_sensors()
        
        logger.info(" Starting data generation... (Ctrl+C to stop)\n")
        self.generator.start_generation()
        
        last_stats = time.time()
        while not self.shutdown_flag:
            time.sleep(1)
            
            # Show stats every 30 seconds
            if time.time() - last_stats >= 30:
                success_rate = (self.stats['success'] / self.stats['total'] * 100) if self.stats['total'] > 0 else 0
                logger.info(f"\nStats: Total={self.stats['total']}, Success={self.stats['success']} ({success_rate:.1f}%), Errors={self.stats['errors']}\n")
                last_stats = time.time()

def main():
    controller = AgriculturalIoTController()
    controller.run()

if __name__ == "__main__":
    main()
