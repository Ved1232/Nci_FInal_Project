import pandas as pd
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.multioutput import MultiOutputClassifier
from sklearn.preprocessing import StandardScaler, MultiLabelBinarizer
import joblib

records = [
    ({'data_rate': 100, 'type': 0, 'payload_size': 100, 'needs_analysis': 1, 'needs_archive': 0, 'needs_alert': 1}, ['DynamoDB', 'SNS']),
    ({'data_rate': 1,   'type': 1, 'payload_size': 2048, 'needs_analysis': 1, 'needs_archive': 1, 'needs_alert': 0}, ['S3', 'Athena']),
    ({'data_rate': 10,  'type': 2, 'payload_size': 500, 'needs_analysis': 1, 'needs_archive': 0, 'needs_alert': 1}, ['Timestream', 'SNS']),
    ({'data_rate': 1,   'type': 0, 'payload_size': 50, 'needs_analysis': 0, 'needs_archive': 1, 'needs_alert': 0}, ['S3']),
    ({'data_rate': 50,  'type': 0, 'payload_size': 128, 'needs_analysis': 1, 'needs_archive': 0, 'needs_alert': 1}, ['DynamoDB', 'SNS']),
    ({'data_rate': 15,  'type': 1, 'payload_size': 1024, 'needs_analysis': 1, 'needs_archive': 1, 'needs_alert': 1}, ['S3', 'SNS', 'Athena']),
    ({'data_rate': 5,   'type': 2, 'payload_size': 200, 'needs_analysis': 0, 'needs_archive': 0, 'needs_alert': 1}, ['Timestream', 'SNS']),
    ({'data_rate': 2,   'type': 0, 'payload_size': 80, 'needs_analysis': 1, 'needs_archive': 0, 'needs_alert': 0}, ['DynamoDB']),
]

features_df = pd.DataFrame([r[0] for r in records])
labels = [r[1] for r in records]

mlb = MultiLabelBinarizer()
Y = mlb.fit_transform(labels)
scaler = StandardScaler()
X = scaler.fit_transform(features_df)

rf = RandomForestClassifier(n_estimators=100, random_state=42)
model = MultiOutputClassifier(rf)
model.fit(X, Y)

joblib.dump(model, 'infra_classifier_model.pkl')
joblib.dump(scaler, 'infra_scaler.pkl')
joblib.dump(mlb, 'infra_label_binarizer.pkl')

print("Model training complete. Artifacts saved:")
print("- infra_classifier_model.pkl")
print("- infra_scaler.pkl")
print("- infra_label_binarizer.pkl")
