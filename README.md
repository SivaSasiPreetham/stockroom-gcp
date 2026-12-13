# Stockroom

Stockroom is an inventory and order management web application built with Python, Flask and PostgreSQL 16. Search the catalog, place an order and follow it from **Pending** to **Shipped** to **Delivered**. A single database transaction saves the order and adjusts its stock. All visitors share the same fictional data. Prices are in USD.

[Deployment walkthrough](DEPLOY.md) · [First release and test results](docs/first-release.md) · [Run locally](#optional-local-preview-with-docker-desktop)

![Stockroom showing six products, 186 available units and three sample orders](docs/overview.png)

## Deployment overview

Cloud Build uses the Dockerfile to create a container image and pushes it to Artifact Registry. Cloud Run serves the Flask app, connects it to Cloud SQL and reads its database password from Secret Manager. The deployment script runs manually from Cloud Shell. A Git push alone does not deploy this application.

## Project files

| Files | What they do | Who uses them |
|---|---|---|
| `app.py` | Serves the overview, inventory, order form, order history and detail pages. | Cloud Run executes this inside the image. |
| `db.py` | Connects to PostgreSQL. It saves an order and deducts every item together. | The running app uses its Cloud SQL connection and database credentials. |
| `templates/` | Contains `base.html`, `_parts.html`, `dashboard.html`, `inventory.html`, `orders.html`, `new_order.html`, `order_detail.html` and `error.html`. | The app fills these pages with the current database records. |
| `static/style.css` and `static/order.js` | Style the pages and calculate the on-screen total when a visitor changes quantities. | The browser receives these files from Cloud Run. |
| `requirements.txt` | Lists the exact Flask, Gunicorn and PostgreSQL driver versions used by the application. | Cloud Build’s Docker build installs them. |
| `Dockerfile` | Packages the code and tells the container how to start its web server. | Cloud Build uses it to make the image. Cloud Run starts the image on port 8080. |
| `deploy/cloudbuild.yaml` | Tells Cloud Build which image to build and publish. | Cloud Build reads it. Artifact Registry receives the finished image. |
| `sql/01_schema.sql` | Creates the products, orders and order-items tables and an application access role. | You run it in Cloud SQL Studio on the `inventory` database. |
| `sql/02_seed.sql` | Inserts six fictional products, three example orders and their line items. | You run it second in Cloud SQL Studio, before opening the live app. |
| `deploy/gcp.sh` | Contains the four commands for setup, database access, building and releasing. | You run one stage at a time in Cloud Shell. Each stage uses your project ID. |
| `compose.yaml`, `.env.example` and `deploy/local-user.sh` | Start an optional local copy with its own database. | Docker Desktop on your computer. You can go directly to the GCP guide. |
| `.gitignore`, `.gitattributes`, `.dockerignore` and `.gcloudignore` | Keep local secrets out of the normal Git workflow, preserve script line endings, and limit what goes into the image and the cloud source upload. | Git, Docker and the Google Cloud command-line tool. |
| `README.md` and `DEPLOY.md` | Explain the package and give click-by-click deployment and verification steps. | You read them in VS Code or GitHub. |

## Test an order

1. Open **Inventory**, search for **Keyboard**, and read the available quantity. A new database starts at **100**.
2. Click **Order →** on the keyboard row, enter **2**, and click **Place order**. The app shows an order number, **$50.00**, and **Pending**.
3. Open **Inventory** again. A fresh demo now has **98 keyboards**. All visitors see the updated figure.
4. Open **Orders**, click that order number, then click **Mark as shipped** and **Mark as delivered**. Reload the page. The order keeps its status and stock stays at **98**.
5. For a multi-product example, create a new order with **2 keyboards** and **1 mouse**. The total is **$65.00**. An order that asks for more stock than is available displays an error and saves none of its items.

The overview starts with **6 products, 186 available units, 3 orders, and 1 pending order**. The USB-C Hub starts at its low-stock warning range, and the HDMI Cable starts at zero. The opening quantities already account for the historical orders.

## Open the project in VS Code

Open the folder containing `Dockerfile` with **File → Open Folder**. To read the deployment walkthrough, select `DEPLOY.md` in Explorer and press **Ctrl+Shift+V** on Windows. The database can stay stopped while you work with Git.

## Optional local preview with Docker Desktop

Open Docker Desktop. In the project folder in VS Code, choose **Terminal → New Terminal**. Run this command in Windows PowerShell.

~~~powershell
Copy-Item .env.example .env
~~~

In VS Code open `.env`, enter two different local-only passwords after the equals signs, and save. Use letters and digits for these two values. Start the local app with this command.

~~~powershell
docker compose up --build -d
~~~

Open [the local app](http://localhost:8080). The first startup creates the database and loads the sample data. The database is accessible only inside the local Compose network. When finished, run `docker compose down`. Starting it again with `docker compose up -d` reuses the saved orders and the original database passwords. The cloud database is separate.
