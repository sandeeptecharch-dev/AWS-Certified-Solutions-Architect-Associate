# LAB SAMPLE: orders-api after the fix. Nothing secret in code; the role + Secrets Manager provide it.
import json
import os

import boto3

SECRET_ID = os.environ.get("DB_SECRET_ID", "prod/orders/aurora")
_sm = boto3.client("secretsmanager", region_name=os.environ.get("AWS_REGION", "ap-south-1"))
creds = json.loads(_sm.get_secret_value(SecretId=SECRET_ID)["SecretString"])
DATABASE_URL = f"postgresql://{creds['host']}:{creds['port']}/{creds['dbname']}"  # user/password passed separately
