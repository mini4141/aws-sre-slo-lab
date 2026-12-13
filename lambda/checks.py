"""The async payment check. One handler, two hosts: AWS Lambda (`lambda_handler`, SQS event source, result
written to S3) and local_runner.py (RabbitMQ consumer in a container, the local stand-in for SQS)."""
import json
import logging
import os

log = logging.getLogger("checks")
log.setLevel(logging.INFO)
REVIEW_ABOVE = 10000  # amounts above this need a manual review


def handle(body: str) -> dict:
    message = json.loads(body)
    result = {
        "payment_id": message["payment_id"],
        "verdict": "review" if float(message["amount"]) > REVIEW_ABOVE else "ok",
    }
    log.info("check handled %s", json.dumps(result))
    return result


def lambda_handler(event: dict, _context) -> dict:
    """SQS batch: one result per message, stored as s3://$RESULTS_BUCKET/checks/<payment_id>.json."""
    import boto3  # part of the Lambda runtime; imported here so local tests need no AWS SDK

    bucket = os.environ["RESULTS_BUCKET"]
    s3 = boto3.client("s3")
    results = [handle(record["body"]) for record in event.get("Records", [])]
    for result in results:
        s3.put_object(Bucket=bucket, Key=f"checks/{result['payment_id']}.json", Body=json.dumps(result).encode(),
                      ContentType="application/json")
    return {"handled": len(results)}
