from aws_cdk import (
    Stack,
    aws_dynamodb as dynamodb,
    aws_lambda as _lambda,
    aws_iam as iam,
    aws_sns as sns,
    CfnOutput
)
from constructs import Construct

class DatabaseStack(Stack):
    def __init__(self, scope: Construct, construct_id: str, **kwargs) -> None:
        super().__init__(scope, construct_id, **kwargs)

        # DynamoDB Tables
        metadata_table = dynamodb.Table(
            self, "SensorMetadataTable",
            table_name="iot_sensor_metadata",
            partition_key=dynamodb.Attribute(
                name="sensor_id", type=dynamodb.AttributeType.STRING
            ),
            sort_key=dynamodb.Attribute(
                name="timestamp", type=dynamodb.AttributeType.STRING
            ),
            billing_mode=dynamodb.BillingMode.PAY_PER_REQUEST,
            time_to_live_attribute="expiry_time"
        )

        alerts_table = dynamodb.Table(
            self, "SensorAlertsTable",
            table_name="iot_sensor_alerts",
            partition_key=dynamodb.Attribute(
                name="alert_id", type=dynamodb.AttributeType.STRING
            ),
            billing_mode=dynamodb.BillingMode.PAY_PER_REQUEST,
            time_to_live_attribute="expiry_time"
        )

        # SNS Topic for Alerts
        alerts_topic = sns.Topic(
            self, "SensorAlertsTopic",
            topic_name="iot-sensor-alerts"
        )

        # Lambda Function
        processor_lambda = _lambda.Function(
            self, "DataProcessor",
            runtime=_lambda.Runtime.PYTHON_3_9,
            handler="lambda_function.lambda_handler",
            code=_lambda.Code.from_asset("lambda/data_processor"),
            environment={
                "INFLUXDB_URL": "http://your-influxdb:8086",  # Update this
                "INFLUXDB_TOKEN": "your-token",  # Set via environment
                "INFLUXDB_ORG": "your-org",
                "INFLUXDB_BUCKET": "sensor-data"
            },
            timeout=Duration.seconds(30)
        )

        # Grant permissions
        metadata_table.grant_read_write_data(processor_lambda)
        alerts_table.grant_read_write_data(processor_lambda)
        alerts_topic.grant_publish(processor_lambda)

        # Outputs
        CfnOutput(self, "MetadataTableName", value=metadata_table.table_name)
        CfnOutput(self, "AlertsTableName", value=alerts_table.table_name)
        CfnOutput(self, "AlertsTopicArn", value=alerts_topic.topic_arn)
        CfnOutput(self, "ProcessorLambdaArn", value=processor_lambda.function_arn)