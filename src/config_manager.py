"""
Configuration Manager for IoT Sensor System
"""

class ConfigManager:
    """Simple configuration manager"""
    
    def __init__(self):
        self.config = {
            'data_output': {
                'enable_console': True,
                'enable_file': False
            },
            'aws': {
                'region': 'us-east-1',
                'lambda_function': 'IoTSensorDataProcessor'
            },
            'sensors': {
                'data_interval': 3,
                'enable_jitter': True
            }
        }
    
    def get(self, key, default=None):
        """
        Get config value by dot notation key
        Example: config.get('data_output.enable_console')
        """
        keys = key.split('.')
        value = self.config
        
        for k in keys:
            if isinstance(value, dict):
                value = value.get(k)
            else:
                return default
        
        return value if value is not None else default
    
    def set(self, key, value):
        """Set config value by dot notation key"""
        keys = key.split('.')
        config = self.config
        
        for k in keys[:-1]:
            if k not in config:
                config[k] = {}
            config = config[k]
        
        config[keys[-1]] = value
    
    def get_all(self):
        """Get entire configuration"""
        return self.config
