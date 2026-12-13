"""PostgreSQL, Redis and queue access. Each class has an in-memory twin in tests/fakes.py."""
import json
import time
import uuid

import pika
import redis
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

SCHEMA = """
create table if not exists payment (
  id uuid primary key,
  amount numeric(12,2) not null,
  currency char(3) not null,
  status text not null,
  created_at timestamptz not null default now()
)
"""


def _row(r: dict) -> dict:
    return {"id": str(r["id"]), "amount": str(r["amount"]), "currency": r["currency"].strip(),
            "status": r["status"], "created_at": r["created_at"].isoformat()}


class PaymentRepo:
    def __init__(self, url: str):
        self.pool = ConnectionPool(url, min_size=1, max_size=5, kwargs={"autocommit": True, "row_factory": dict_row},
                                   open=False)
        self.pool.open(wait=True, timeout=30)
        with self.pool.connection() as conn:
            conn.execute(SCHEMA)

    def insert(self, amount: str, currency: str) -> dict:
        with self.pool.connection() as conn:
            row = conn.execute(
                "insert into payment (id, amount, currency, status) values (%s, %s, %s, 'created') returning *",
                (uuid.uuid4(), amount, currency)).fetchone()
        return _row(row)

    def get(self, payment_id: str) -> dict | None:
        with self.pool.connection() as conn:
            row = conn.execute("select * from payment where id = %s", (payment_id,)).fetchone()
        return _row(row) if row else None

    def mark_checked(self, payment_id: str) -> None:
        with self.pool.connection() as conn:
            conn.execute("update payment set status = 'checked' where id = %s", (payment_id,))

    def ping(self) -> None:
        with self.pool.connection() as conn:
            conn.execute("select 1")


class PaymentCache:
    TTL_SECONDS = 60

    def __init__(self, url: str):
        self.client = redis.Redis.from_url(url, decode_responses=True)

    def put(self, payment: dict) -> None:
        self.client.setex(f"payment:{payment['id']}", self.TTL_SECONDS, json.dumps(payment))

    def get(self, payment_id: str) -> dict | None:
        raw = self.client.get(f"payment:{payment_id}")
        return json.loads(raw) if raw else None

    def ping(self) -> None:
        self.client.ping()


class CheckPublisher:
    """Queues an async check: RabbitMQ `checks` for the worker, plus the async path for the Lambda.

    The async path is SQS when a queue URL is set (cloud, credentials from IRSA) and a second RabbitMQ queue
    (the local stand-in for SQS) otherwise.
    """

    def __init__(self, rabbitmq_url: str, checks_queue: str, async_queue: str, sqs_queue_url: str = ""):
        self.params = pika.URLParameters(rabbitmq_url)
        self.checks_queue = checks_queue
        self.async_queue = async_queue
        self.sqs_queue_url = sqs_queue_url
        self.sqs = None
        if sqs_queue_url:
            import boto3
            self.sqs = boto3.client("sqs")  # region and role come from the pod environment (IRSA)

    def _connect(self) -> pika.BlockingConnection:
        for attempt in range(5):  # the broker can accept connections a moment after it reports healthy
            try:
                return pika.BlockingConnection(self.params)
            except pika.exceptions.AMQPConnectionError:
                if attempt == 4:
                    raise
                time.sleep(1)

    def publish(self, payload: dict) -> None:
        body = json.dumps(payload)
        queues = [self.checks_queue] + ([] if self.sqs else [self.async_queue])
        connection = self._connect()  # one per call: pika connections are not thread safe
        try:
            channel = connection.channel()
            for queue in queues:
                channel.queue_declare(queue=queue, durable=True)
                channel.basic_publish(exchange="", routing_key=queue, body=body,
                                      properties=pika.BasicProperties(delivery_mode=2))
        finally:
            connection.close()
        if self.sqs:
            self.sqs.send_message(QueueUrl=self.sqs_queue_url, MessageBody=body)
