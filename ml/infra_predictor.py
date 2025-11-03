import pandas as pd
import joblib

# Load artifacts
model = joblib.load('ml/infra_classifier_model.pkl')
scaler = joblib.load('ml/infra_scaler.pkl')
mlb = joblib.load('ml/infra_label_binarizer.pkl')

def predict_services(sensor_data):
    # Feature engineering: extract ML input features from your actual sensor_data
    feature_row = {
        'data_rate': 10,  # Example: static or dynamically estimated elsewhere
        'type': sensor_type_to_int(sensor_data['sensor_type']),
        'payload_size': len(str(sensor_data)),
        'needs_analysis': 1,
        'needs_archive': 1,
        'needs_alert': 1 if sensor_data['reading']['value'] < 20 else 0  # Example threshold
    }
    df = pd.DataFrame([feature_row])
    X_scaled = scaler.transform(df)
    pred = model.predict(X_scaled)
    services = mlb.inverse_transform(pred)[0]
    return services

def sensor_type_to_int(sensor_type):
    mapping = {
        "soil_moisture": 0,
        "soil_temperature": 1,
        "soil_ph": 2,
        "soil_nutrients": 3,
        "crop_health": 4,
        "soil_health": 5,
        "plant_stress": 6,
        "plant_growth": 7,
    }
    return mapping.get(sensor_type, -1)
