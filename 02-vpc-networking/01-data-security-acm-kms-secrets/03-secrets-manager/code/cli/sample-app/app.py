# LAB SAMPLE: orders-api before the fix. Spot the problems.
import os

import psycopg2  # noqa: F401  (not needed to run the scanner)

DATABASE_URL = "postgresql://orders_app:Sh0pF@st2023!@shopfast-orders.cluster-abcdefghijkl.ap-south-1.rds.amazonaws.com:5432/orders"
JWT_SECRET = "super-secret-jwt-key-2023"
REGION = os.environ.get("AWS_REGION", "ap-south-1")
