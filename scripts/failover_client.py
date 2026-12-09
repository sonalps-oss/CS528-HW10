#!/usr/bin/env python3
import argparse
import csv
import time
from datetime import datetime, timezone
from urllib.request import Request, urlopen
from collections import Counter

parser = argparse.ArgumentParser()
parser.add_argument("--ip", default="34.133.74.194")
parser.add_argument("--duration", type=int, default=120)
parser.add_argument("--output", default="hw8-traffic.csv")
args = parser.parse_args()

url = f"http://{args.ip}:8080/graph_data/0.html"
counts = Counter()
errors = 0
start = time.monotonic()
sequence = 0

with open(args.output, "w", newline="") as f:
    writer = csv.writer(f)
    writer.writerow([
        "timestamp_utc", "request", "status",
        "zone", "latency_ms", "error"
    ])

    print("Starting HW8 client...", flush=True)
    print(f"URL: {url}", flush=True)

    try:
        while args.duration == 0 or time.monotonic() - start < args.duration:
            sequence += 1
            request_start = time.monotonic()
            timestamp = datetime.now(timezone.utc).isoformat()
            status = 0
            zone = "UNKNOWN"
            error = ""

            try:
                req = Request(url, headers={"Connection": "close"})
                with urlopen(req, timeout=4) as response:
                    status = response.status
                    zone = response.headers.get(
                        "X-Server-Zone", "UNKNOWN"
                    )
                    response.read()

                if status == 200 and zone != "UNKNOWN":
                    counts[zone] += 1
                else:
                    errors += 1

            except Exception as exc:
                error = str(exc)
                errors += 1

            latency = round(
                (time.monotonic() - request_start) * 1000, 2
            )

            writer.writerow([
                timestamp, sequence, status,
                zone, latency, error
            ])
            f.flush()

            print(
                f"{timestamp} | Request {sequence} | "
                f"Status {status} | Zone {zone} | "
                f"{latency}ms | {error}",
                flush=True
            )

            remaining = 1 - (time.monotonic() - request_start)
            if remaining > 0:
                time.sleep(remaining)

    except KeyboardInterrupt:
        print("\nStopped by user.", flush=True)

print("\n===== TRAFFIC SUMMARY =====")
total = sum(counts.values())
print(f"Successful requests: {total}")
print(f"Errors: {errors}")

for zone, count in sorted(counts.items()):
    percentage = 100 * count / total if total else 0
    print(f"{zone}: {count} ({percentage:.2f}%)")

print(f"CSV saved: {args.output}")
