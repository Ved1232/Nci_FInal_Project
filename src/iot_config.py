"""Auto-generated IoT Configuration"""
import os

BASE_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CERTS_DIR = os.path.join(BASE_DIR, 'certs')

IOT_CONFIG = {
    'endpoint': 'auypbbk6o83t2-ats.iot.us-east-1.amazonaws.com',
    'port': 443,
    'use_websocket': True,
    'root_ca_path': os.path.join(CERTS_DIR, 'root-CA.crt'),
    'certificate_path': os.path.join(CERTS_DIR, 'certificate.pem.crt'),
    'private_key_path': os.path.join(CERTS_DIR, 'private.pem.key'),
    'client_id': 'AgricultureSensorDevice',
    'topic': 'iot/sensors'
}
