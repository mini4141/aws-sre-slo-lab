"""Follow one payment through the system and print what each store holds (run inside the service container).

  python -m tools.flow_check
"""
import json
import os
import time

import pika
import psycopg
import redis

from tools.loadgen import call


def main() -> None:
    base = os.environ.get("SERVICE_URL", "http://localhost:8000")
    code, payment = call("POST", f"{base}/payments", {"amount": "42.00", "currency": "EUR"})
    print(f"POST /payments -> {code}\n{json.dumps(payment, indent=2)}")
    code, again = call("GET", f"{base}/payments/{payment['id']}")
    print(f"GET /payments/{{id}} -> {code} (served from the Redis cache)")
    time.sleep(2)
    with psycopg.connect(os.environ["DATABASE_URL"]) as conn:
        row = conn.execute("select id, amount, currency, status from payment where id = %s", (payment["id"],)).fetchone()
    print(f"PostgreSQL row: {row}  (status 'checked' = the worker consumed the RabbitMQ message)")
    cache = redis.Redis.from_url(os.environ["REDIS_URL"], decode_responses=True)
    print(f"Redis key payment:{payment['id']} ttl={cache.ttl('payment:' + payment['id'])}s")
    channel = pika.BlockingConnection(pika.URLParameters(os.environ["RABBITMQ_URL"])).channel()
    sqs_url = os.environ.get("SQS_QUEUE_URL", "")
    queues = [os.environ.get("CHECKS_QUEUE", "checks")] + ([] if sqs_url else [os.environ.get("ASYNC_QUEUE", "checks-async")])
    for queue in queues:
        depth = channel.queue_declare(queue=queue, durable=True, passive=True).method.message_count
        print(f"RabbitMQ queue {queue}: {depth} waiting")
    if sqs_url:  # cloud: the async check went to SQS, where the Lambda consumes it
        import boto3
        attrs = boto3.client("sqs").get_queue_attributes(
            QueueUrl=sqs_url, AttributeNames=["ApproximateNumberOfMessages", "ApproximateNumberOfMessagesNotVisible"])["Attributes"]
        print(f"SQS queue {sqs_url.rsplit('/', 1)[-1]}: {attrs['ApproximateNumberOfMessages']} waiting, "
              f"{attrs['ApproximateNumberOfMessagesNotVisible']} in flight (the Lambda drains it)")
    print("trace_id of the POST: see the collector log and Loki lines for", payment["id"])


if __name__ == "__main__":
    main()
