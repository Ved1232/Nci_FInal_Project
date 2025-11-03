import random
import time
import threading
import logging
import math
from datetime import datetime
from enum import Enum
from dataclasses import dataclass
from typing import Optional, Dict, Any, List, Callable

logger = logging.getLogger(__name__)

class SensorType(Enum):
    SOIL_MOISTURE = "soil_moisture"
    SOIL_TEMPERATURE = "soil_temperature" 
    SOIL_PH = "soil_ph"
    SOIL_NUTRIENTS = "soil_nutrients"
    CROP_HEALTH = "crop_health"
    SOIL_HEALTH = "soil_health"
    PLANT_STRESS = "plant_stress"
    PLANT_GROWTH = "plant_growth"

@dataclass
class CustomSensorConfig:
    """Configuration for custom sensors"""
    sensor_id: str
    sensor_name: str
    location: str
    min_value: float
    max_value: float
    unit: str
    description: str
    purpose: str
    data_interval: int = 3  # seconds

class DummyIoTSensor:
    """Production-grade IoT sensor simulator"""
    
    # Sensor specifications with realistic ranges
    SENSOR_SPECS = {
        SensorType.SOIL_MOISTURE: {
            "min": 10.0, "max": 60.0, "unit": "%", 
            "description": "Soil water content",
            "purpose": "Measures soil water content for irrigation control"
        },
        SensorType.SOIL_TEMPERATURE: {
            "min": 5.0, "max": 40.0, "unit": "°C",
            "description": "Soil temperature", 
            "purpose": "Monitors soil temperature for optimal growth conditions"
        },
        SensorType.SOIL_PH: {
            "min": 5.5, "max": 8.5, "unit": "pH",
            "description": "Soil acidity level",
            "purpose": "Tracks soil acidity/alkalinity for nutrient management"
        },
        SensorType.SOIL_NUTRIENTS: {
            "min": 10.0, "max": 50.0, "unit": "NPK", 
            "description": "Soil nutrient levels",
            "purpose": "Analyzes NPK levels for precise fertilization"
        },
        SensorType.CROP_HEALTH: {
            "min": 0.0, "max": 100.0, "unit": "score",
            "description": "Crop health index", 
            "purpose": "Uses imaging to detect plant diseases and stress"
        },
        SensorType.SOIL_HEALTH: {
            "min": 0.0, "max": 100.0, "unit": "activity",
            "description": "Soil microbial activity",
            "purpose": "Measures microbial activity and soil biology"
        },
        SensorType.PLANT_STRESS: {
            "min": 0.0, "max": 100.0, "unit": "level", 
            "description": "Plant stress indicator",
            "purpose": "Detects plant stress through chemical signals"
        },
        SensorType.PLANT_GROWTH: {
            "min": 10.0, "max": 200.0, "unit": "cm",
            "description": "Plant growth measurement",
            "purpose": "3D scans plants for growth tracking and yield prediction"
        }
    }
    
    def __init__(self, sensor_id: str, sensor_type: SensorType, location: str):
        self.sensor_id = sensor_id
        self.sensor_type = sensor_type
        self.location = location
        self.data_count = 0
        self.last_read_time = None
        self.sensor_spec = self.SENSOR_SPECS.get(sensor_type, {})
        
        # Initialize with realistic base value
        self.base_value = random.uniform(
            self.sensor_spec.get("min", 0),
            self.sensor_spec.get("max", 100)
        )
        
        logger.info(f"Initialized sensor: {sensor_id} ({sensor_type.value}) at {location}")
    
    def generate_sensor_data(self) -> Dict[str, Any]:
        """Generate realistic sensor data with trends and noise"""
        self.data_count += 1
        current_time = datetime.utcnow()
        
        try:
            # Generate realistic value with trend and noise
            spec = self.sensor_spec
            trend = math.sin(self.data_count * 0.1) * (spec["max"] - spec["min"]) * 0.1
            noise = random.uniform(-1, 1) * (spec["max"] - spec["min"]) * 0.05
            
            value = self.base_value + trend + noise
            value = max(spec["min"], min(spec["max"], value))
            
            sensor_data = {
                "sensor_id": self.sensor_id,
                "sensor_type": self.sensor_type.value,
                "location": self.location,
                "reading": {
                    "value": round(value, 2),
                    "unit": spec["unit"],
                    "description": spec["description"]
                },
                "timestamp": current_time.isoformat() + "Z",  # UTC format
                "sequence_id": self.data_count,
                "status": "active",
                "sensor_purpose": spec["purpose"],
                "metadata": {
                    "sensor_model": "AGRI-2024",
                    "firmware_version": "1.2.0",
                    "battery_level": round(random.uniform(3.2, 4.1), 2),
                    "signal_strength": random.randint(-85, -65)
                }
            }
            
            self.last_read_time = current_time
            return sensor_data
            
        except Exception as e:
            logger.error(f"Error generating data for sensor {self.sensor_id}: {str(e)}")
            # Return error data structure
            return self._generate_error_data(str(e))
    
    def _generate_error_data(self, error_msg: str) -> Dict[str, Any]:
        """Generate error data structure"""
        return {
            "sensor_id": self.sensor_id,
            "sensor_type": self.sensor_type.value,
            "location": self.location,
            "reading": {
                "value": None,
                "unit": self.sensor_spec.get("unit", ""),
                "description": f"Error: {error_msg}"
            },
            "timestamp": datetime.utcnow().isoformat() + "Z",
            "sequence_id": self.data_count,
            "status": "error",
            "error": error_msg
        }

class CustomSensor(DummyIoTSensor):
    """Custom sensor with user-defined parameters"""
    
    def __init__(self, config: CustomSensorConfig):
        self.config = config
        self.data_count = 0
        self.last_read_time = None
        
        # Initialize base value
        self.base_value = random.uniform(config.min_value, config.max_value)
        
        logger.info(f"Initialized custom sensor: {config.sensor_id} ({config.sensor_name})")
    
    def generate_sensor_data(self) -> Dict[str, Any]:
        """Generate data for custom sensor"""
        self.data_count += 1
        current_time = datetime.utcnow()
        
        try:
            # Generate value with realistic variations
            trend = math.sin(self.data_count * 0.1) * (self.config.max_value - self.config.min_value) * 0.1
            noise = random.uniform(-1, 1) * (self.config.max_value - self.config.min_value) * 0.05
            
            value = self.base_value + trend + noise
            value = max(self.config.min_value, min(self.config.max_value, value))
            
            return {
                "sensor_id": self.config.sensor_id,
                "sensor_type": f"custom_{self.config.sensor_name.lower().replace(' ', '_')}",
                "location": self.config.location,
                "reading": {
                    "value": round(value, 2),
                    "unit": self.config.unit,
                    "description": self.config.description
                },
                "timestamp": current_time.isoformat() + "Z",
                "sequence_id": self.data_count,
                "status": "active",
                "sensor_purpose": self.config.purpose,
                "metadata": {
                    "sensor_type": "custom",
                    "custom_config": True
                }
            }
            
        except Exception as e:
            logger.error(f"Error generating custom sensor data {self.config.sensor_id}: {str(e)}")
            return self._generate_error_data(str(e))

class DummyIoTDataGenerator:
    """Production-grade IoT data generator with fault tolerance"""
    
    def __init__(self, output_callback: Optional[Callable] = None, config: Optional[Any] = None):
        self.sensors: List[DummyIoTSensor] = []
        self.custom_sensors: List[CustomSensor] = []
        self.output_callback = output_callback
        self.config = config or {}
        self.running = False
        self.threads: List[threading.Thread] = []
        self.thread_lock = threading.Lock()
        
        logger.info("IoT Data Generator initialized")
    
    def add_sensor(self, sensor_id: str, sensor_type: SensorType, location: str) -> None:
        """Add a standard sensor to the generator"""
        try:
            sensor = DummyIoTSensor(sensor_id, sensor_type, location)
            with self.thread_lock:
                self.sensors.append(sensor)
            logger.info(f"Added standard sensor: {sensor_id}")
        except Exception as e:
            logger.error(f"Failed to add sensor {sensor_id}: {str(e)}")
            raise
    
    def add_custom_sensor(self, custom_sensor: CustomSensor) -> None:
        """Add a custom sensor to the generator"""
        try:
            with self.thread_lock:
                self.custom_sensors.append(custom_sensor)
            logger.info(f"Added custom sensor: {custom_sensor.config.sensor_id}")
        except Exception as e:
            logger.error(f"Failed to add custom sensor: {str(e)}")
            raise
    
    def start_generation(self) -> None:
        """Start data generation with fault tolerance"""
        if self.running:
            logger.warning("Data generation already running")
            return
            
        self.running = True
        total_sensors = len(self.sensors) + len(self.custom_sensors)
        
        logger.info(f"Starting data generation with {total_sensors} sensors")
        
        # Start standard sensor threads
        for sensor in self.sensors:
            self._start_sensor_thread(sensor, is_custom=False)
        
        # Start custom sensor threads  
        for custom_sensor in self.custom_sensors:
            self._start_sensor_thread(custom_sensor, is_custom=True)
        
        logger.info("Data generation started successfully")
    
    def _start_sensor_thread(self, sensor: Any, is_custom: bool = False) -> None:
        """Start a sensor data generation thread"""
        try:
            thread_name = f"SensorThread-{sensor.sensor_id if hasattr(sensor, 'sensor_id') else sensor.config.sensor_id}"
            thread = threading.Thread(
                target=self._sensor_loop,
                args=(sensor, is_custom),
                name=thread_name,
                daemon=True
            )
            thread.start()
            
            with self.thread_lock:
                self.threads.append(thread)
                
        except Exception as e:
            logger.error(f"Failed to start sensor thread: {str(e)}")
    
    def _sensor_loop(self, sensor: Any, is_custom: bool) -> None:
        """Main sensor data generation loop with error handling"""
        sensor_id = sensor.sensor_id if hasattr(sensor, 'sensor_id') else sensor.config.sensor_id
        
        while self.running:
            try:
                if is_custom:
                    data = sensor.generate_sensor_data()
                else:
                    data = sensor.generate_sensor_data()
                
                if self.output_callback and data:
                    self.output_callback(data)
                
                # Configurable interval with jitter for load distribution
                interval = getattr(sensor, 'data_interval', 3) if is_custom else 3
                jitter = random.uniform(-0.5, 0.5)  # ±0.5 second jitter
                time.sleep(max(1, interval + jitter))
                
            except Exception as e:
                logger.error(f"Error in sensor loop {sensor_id}: {str(e)}")
                time.sleep(10)  # Longer delay on error
    
    def stop(self) -> None:
        """Stop all data generation"""
        logger.info("Stopping data generation...")
        self.running = False
        
        # Wait for threads to complete
        for thread in self.threads:
            thread.join(timeout=5.0)
        
        logger.info("Data generation stopped")
    
    def is_running(self) -> bool:
        """Check if generator is running"""
        return self.running
    
    def get_sensor_count(self) -> int:
        """Get total number of sensors"""
        with self.thread_lock:
            return len(self.sensors) + len(self.custom_sensors)
