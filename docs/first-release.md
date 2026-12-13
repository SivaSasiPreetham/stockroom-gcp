# First Stockroom deployment

The initial Cloud Run release on 12 December 2026 served the application in Iowa (`us-central1`). The first build completed successfully in 23 seconds. The exercise used a shared, fictional inventory.

## What was deployed

| Resource | Role in this project |
| --- | --- |
| Cloud Shell and the Google Cloud CLI | Ran the four stages in [deploy/gcp.sh](../deploy/gcp.sh). |
| IAM | Separated the build identity from the running application's identity. |
| Cloud Storage | Staged the source used by Cloud Build. |
| Cloud Build and Docker | Built the image using [cloudbuild.yaml](../deploy/cloudbuild.yaml) and the [Dockerfile](../Dockerfile). |
| Artifact Registry | Stored the container in the `demo-images` repository under `inventory-app:v1`. |
| Cloud SQL | Hosted the `inventory` database on `inventory-pg`, a single-zone PostgreSQL 16 instance with 10 GB SSD storage. |
| Cloud SQL Studio | Ran the [schema](../sql/01_schema.sql), [sample data](../sql/02_seed.sql) and [totals check](../sql/check_totals.sql). |
| Secret Manager | Supplied the database password to the Cloud Run revision. |
| Cloud Run | Served `inventory-demo` on the web, with port 8080 inside the container. |

## Password fix

The original script generated a hexadecimal password, which failed the instance's password complexity rules. The corrected script includes all required character classes and tracks the working secret version using the `database` alias. The first successful release used version 2. A fresh project can use a different version.

## Order check

A fresh load showed 6 products, 186 units and 3 orders. An order for 2 keyboards at $25 each reduced keyboard stock from 100 to 98. Moving the order from Pending to Shipped to Delivered preserved the new quantity.

The screenshot below reproduces the order test locally using fictional seed data.

![Delivered order for two keyboards totalling $50](delivered.png)

To verify a later order, open the [order query](../sql/verify_order.sql) and replace `1004` with the numeric part of your order ID. Run it in Cloud SQL Studio on the `inventory` database. The last column shows current stock, which can change after other sales.

## What Git preserves

This repository contains the source code, database structure, sample records, deployment instructions and test queries. The live database, its backups, secret values, billing account and cloud resources remain in Google Cloud. Keep the project-specific deployment guide and any database exports separate.

See the [deployment walkthrough](../DEPLOY.md) to reproduce the setup. To practise just the order flow, use the existing deployment after starting Cloud SQL, or use the [local preview](../README.md#optional-local-preview-with-docker-desktop).
