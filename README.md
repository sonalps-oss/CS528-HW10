# CS528 Homework 10 - Terraform Infrastructure Deployment

Author: Sonal Phatige Sanjay

## Objective

Deploy a fault-tolerant Google Cloud application using Terraform,
combining functionality from HW2, HW4, HW5 and HW8.

## Architecture

- Two Compute Engine web servers in different zones
- Internal passthrough Network Load Balancer
- Cloud Storage
- Cloud SQL PostgreSQL
- Pub/Sub topic and subscription
- Reporter/client VM
- Secret Manager
- Dedicated service accounts, VPC and firewall rules

## Prerequisites

- Google Cloud project with required APIs enabled
- Terraform
- Google Cloud CLI
- Existing HW2 HTML files in Cloud Storage
- Course-provided HTTP client executable

Copy the provided HTTP client:

    cp ~/http-client scripts/http-client
    chmod +x scripts/http-client

## Deployment

    cd terraform
    terraform init
    terraform fmt -recursive
    terraform validate
    terraform plan -out=hw10.tfplan
    terraform apply hw10.tfplan
    terraform output

## Health Verification

    gcloud compute backend-services get-health hw10-backend \
      --region=us-central1

Verify both backends are healthy before testing.

## HTTP Client

Connect to the reporter VM:

    gcloud compute ssh hw10-reporter \
      --zone=us-central1-a --tunnel-through-iap

Run the provided client:

    /opt/hw10/http-client -d 10.20.0.100 -p 8080 \
      -b sonal-graph-2026-sps -w graph_data -n 20 -i 100 -t 30

## HTTP Testing

    URL=http://10.20.0.100:8080

    curl -I "$URL/graph_data/0.html"
    curl -i "$URL/graph_data/0.html"
    curl -i -X POST -H "Content-Type: application/json" \
      -d '{"file":"graph_data/0.html"}' "$URL/graph_data/0.html"
    curl -i "$URL/graph_data/nonexistent_hw10.html"
    curl -i -X PUT "$URL/graph_data/0.html"
    curl -i -H "X-Country-Code: IR" "$URL/graph_data/0.html"

Expected results: GET/POST 200, missing file 404,
unsupported methods 501, forbidden country 400.

## Database

The application automatically initializes the database schema using
a PostgreSQL advisory transaction lock.

All application requests are recorded in requests.
Non-200 requests are also recorded in request_errors.
Health probes are excluded.

## Failover Testing

From the reporter VM:

    python3 /opt/hw10/failover_client.py \
      --ip 10.20.0.100 --duration 150 --output failover.csv

While traffic is running, stop one backend from Cloud Shell:

    gcloud compute instances stop hw10-web-a --zone=us-central1-a

Continue recording responses and measure stabilization time,
errors, timeouts and surviving backend responses.

## Cleanup

Save all database and experimental results before cleanup.

    cd terraform
    terraform plan -destroy
    terraform destroy
    terraform state list

Existing homework resources must remain intact.

## Security

Database credentials are generated automatically and stored in
Secret Manager. Terraform state, credentials and saved plans
must not be committed.
