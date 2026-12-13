# Deploy Stockroom on Google Cloud

Use these steps to create a new Stockroom demo. The release command allows public access to a shared application. Use fictional data only. Cloud resources can incur charges.

**Already deployed?** To use the existing demo, start the database in **Cloud SQL → Instances → inventory-pg** and open the existing service under **Cloud Run → Services → inventory-demo**. To save the code to Git, leave Cloud SQL stopped and skip these deployment commands.

This walkthrough uses your personal billing-enabled Google Cloud trial project. Use the Google account that owns the project and manages its trial billing. Budget for a small Cloud SQL instance running for the hours that you want the link available. The ZIP contains every application input except your project ID and the passwords created during setup.

## 1. Create and select a project

1. Open the [Google Cloud Console](https://console.cloud.google.com/). Click the **project selector** at the top, then **New project**.
2. Enter `Inventory Demo` as the name. If asked for an organization under a personal account, select **No organization**. Choose your trial billing account, then click **Create**.
3. Open the project selector again and select **Inventory Demo**. Copy its **Project ID**. This is the unique string beside the name. The commands below take this string as input.
4. Open **Billing → My projects** and check that the project is linked to your trial billing account. If it shows as unlinked, use its actions menu to link it.

**Result.** You have one project for the demo. Using a dedicated project makes it easy to see its costs or retire the whole demo after interviews.

## 2. Put the source in Cloud Shell

1. In the top bar click **Activate Cloud Shell** (the terminal icon). Click **Continue** or **Authorize** if prompted.
2. If you already have `~/inventory-demo` in Cloud Shell, check that it has the corrected `deploy/gcp.sh` file and use that folder. Otherwise, clone the repository or upload a source archive as described below.
3. For a new clone, copy the HTTPS address using **GitHub → Code → HTTPS**. With an empty destination and GitHub authentication available in Cloud Shell, replace the text in quotes and run the following.

~~~bash
cd ~
git clone 'YOUR_REPOSITORY_HTTPS_URL' inventory-demo
~~~

If using the original source ZIP instead, select **More → Upload** in Cloud Shell and upload `stockroom-gcp.zip`. The original ZIP contains an `inventory-demo` folder. A GitHub download can have a different top-level folder. Use the folder containing `Dockerfile` in the next step.

~~~bash
unzip -nq ~/stockroom-gcp.zip -d ~
~~~

In the source folder, set your project ID. Verify the files before running any deployment stage.

~~~bash
cd ~/inventory-demo
export PROJECT_ID='your-actual-project-id'
gcloud config set project "$PROJECT_ID"
ls -1 Dockerfile deploy/gcp.sh sql/01_schema.sql
~~~

In a new Cloud Shell session, reopen the folder and set the project ID again. Keep real credentials outside project files and Git.

## 3. Prepare the project for the build

Run this command in Cloud Shell.

~~~bash
bash deploy/gcp.sh prepare "$PROJECT_ID"
~~~

**Result.** Wait for `Ready: service accounts, image repository and source bucket`. The script enables the required APIs, creates two service accounts, and grants their access. To see what the next steps will use, type each bold service name into the Console’s top search bar.

| Open in the console | What you should see | How it will be used |
|---|---|---|
| **IAM & Admin → Service Accounts** | `inventory-build` and `inventory-app`. | The first builds and pushes the image. The second connects the running app to PostgreSQL and reads its password. |
| **Cloud Storage → Buckets** | A private bucket ending in `-inventory-build-src`. | Google Cloud stages the application source here when you submit the build. |
| **Artifact Registry → Repositories** | A Docker repository named `demo-images` in Iowa (`us-central1`). | It receives the runnable image at step 7. |

## 4. Create the PostgreSQL instance and database

1. Search the console for **Cloud SQL**. Open **Instances → Create instance → Choose PostgreSQL**. Choose a regular **Enterprise** instance, **Sandbox** preset and **PostgreSQL 16**. Some versions of the console show **Create Sandbox instance** on the PostgreSQL tab.
2. For **Instance ID**, enter `inventory-pg`. Set a strong password for **postgres** and save it in your password manager. You enter this administrator password in step 5.
3. Set **Region** to **Iowa (us-central1)** and **Zonal availability** to **Single zone**. Open **Customize your instance → Machine configuration**. Choose **Shared core** and the smallest size, **db-f1-micro**, shown as approximately **0.6 GB RAM**.
4. Under **Storage**, select **SSD** and **10 GB**. Under **Connections**, keep **Public IP** enabled and the **Authorized networks** list empty. Cloud Run will use its built-in Cloud SQL Auth Proxy and its service account to reach this instance.
5. Review the price estimate shown on this screen with those settings, then click **Create instance**. Wait for the instance to show as running.
6. Click **inventory-pg → Databases → Create database**. Enter `inventory` and click **Create**.

**Result.** The instance contains an empty database named `inventory`. The app will use it for both stock and orders. [Google’s Cloud SQL console walkthrough](https://docs.cloud.google.com/sql/docs/postgres/create-query-database) · [Cloud SQL connection from Cloud Run](https://docs.cloud.google.com/sql/docs/postgres/connect-run)

## 5. Create the tables and load the fictional data

1. In **Cloud SQL → inventory-pg**, click **Cloud SQL Studio** in the sidebar. Choose database **inventory**, select **Built-in database authentication**, enter username `postgres` and the administrator password from step 4, then click **Authenticate** or **Sign in**.
2. In VS Code open `sql/01_schema.sql`, press **Ctrl+A**, then **Ctrl+C**. In Cloud SQL Studio click **+** to open a new SQL editor, paste the entire file, and click **Run**.
3. When that finishes, open another **+** SQL editor. Copy and paste the whole of `sql/02_seed.sql` and click **Run**.
4. In a new SQL editor paste the query below and click **Run**.

~~~sql
SELECT
    (SELECT count(*) FROM products) AS products,
    (SELECT sum(available_qty) FROM products) AS available_units,
    (SELECT count(*) FROM orders) AS orders;
~~~

**Result.** The first run shows **6 products, 186 available units and 3 orders**. The app now has records it can display. Both SQL setup files can be rerun while preserving existing orders and current stock. [Using the SQL editor](https://docs.cloud.google.com/sql/docs/postgres/manage-data-using-studio)

## 6. Give the app its database login

Run this command in Cloud Shell.

~~~bash
bash deploy/gcp.sh db-access "$PROJECT_ID"
~~~

**Result.** The script generates a random password with uppercase and lowercase letters, a digit and a symbol. It stores the password in Secret Manager, creates the PostgreSQL user `inventory_app` with the `inventory_rw` permissions from step 5, and grants the runtime service account access to the secret. The final line prints the version number. You can check it under **Secret Manager → inventory-db-password → Versions**. If an earlier setup saved a password that Cloud SQL rejected, rerun this updated step. It creates a new version for the app login. [Cloud Run secrets](https://docs.cloud.google.com/run/docs/configuring/services/secrets)

## 7. Build the container image

Run this command in Cloud Shell.

~~~bash
bash deploy/gcp.sh build "$PROJECT_ID"
~~~

**Result.** Cloud Build takes the application files staged in Cloud Storage, reads `deploy/cloudbuild.yaml` and `Dockerfile`, installs the packages in `requirements.txt` and publishes the image. Open **Cloud Build → History**, select region **us-central1** if needed, and check for **Success**. Then go to **Artifact Registry → demo-images → inventory-app** and look for the tag **v1**.

The Docker image is now the exact input that Cloud Run needs. [Submitting a build](https://docs.cloud.google.com/sdk/gcloud/reference/builds/submit)

## 8. Deploy to Cloud Run

Run this command in Cloud Shell.

~~~bash
bash deploy/gcp.sh release "$PROJECT_ID"
~~~

**Result.** Look for an HTTPS service URL ending in `run.app`. You can also find it under **Cloud Run → Services → inventory-demo**. Click the URL. The **Operations overview** page should show your six seeded products.

| Setting supplied by the release command | Value or source |
|---|---|
| Image | `us-central1-docker.pkg.dev/YOUR_PROJECT_ID/demo-images/inventory-app:v1` |
| Service, region and port | `inventory-demo`, `us-central1`, port `8080` |
| Runtime service account | `inventory-app@YOUR_PROJECT_ID.iam.gserviceaccount.com` |
| Cloud SQL connection | `YOUR_PROJECT_ID:us-central1:inventory-pg` |
| Application database settings | `DB_HOST=/cloudsql/YOUR_PROJECT_ID:us-central1:inventory-pg`, `DB_PORT=5432`, `DB_NAME=inventory`, `DB_USER=inventory_app` |
| Password input | Cloud Run supplies `DB_PASSWORD` from the numeric version of `inventory-db-password` used in step 6 |
| Capacity and access | 1 CPU, 512 MiB, request-based billing, 0 minimum and 2 maximum instances, public HTTPS access |

The public URL lets visitors create fictional orders and change their status without a Google account. The first visit after inactivity can take a few seconds while Cloud Run starts an instance. [Cloud Run deployment settings](https://docs.cloud.google.com/sdk/gcloud/reference/run/deploy)

## 9. Verify the deployment

| Click or enter | Expected result on a freshly seeded database |
|---|---|
| Open the service URL in an Incognito or InPrivate window. | The overview shows **6 products**, **186 available units**, **3 orders**, and **1 pending order**. |
| Click **Inventory**, enter `Keyboard` under **Search products**, click **Apply**. | The keyboard row shows **$25.00** and **100** available. |
| On that row click **Order →**, change **Quantity** to `2` and click **Place order**. | A confirmation shows a new order number, **Pending**, and **$50.00**. Copy the order number. |
| Click **Inventory** again and find **Keyboard**. | Available quantity is **98**. If other visitors have used the demo, compare the before and after values for your own order. |
| Click **Orders**, search for your order number, click **Apply**, then click the order number. | The saved order displays the two keyboards and the price you saw when you placed it. |
| Click **Mark as shipped**, then **Mark as delivered**. Refresh the page. | The order still shows **Delivered**. Changing the status does not deduct another two keyboards. |
| Return to **Overview**. | On a fresh demo the totals are now **184 units**, **4 orders**, and **1 pending order**. |

Each visitor sees the current shared inventory. See the [first release notes](docs/first-release.md) for the order verification query.

## Pause the demo

In **Cloud SQL → Instances**, select **inventory-pg** and choose **Stop**. Confirm **Stop**. Storage, backups and the idle public IP can still incur charges. Review usage under **Billing → Reports** and consult [Cloud SQL pricing](https://cloud.google.com/sql/pricing). To resume the demo, open the instance and choose **Start**. See [Google Cloud’s instructions](https://docs.cloud.google.com/sql/docs/postgres/start-stop-restart-instance).

## If a checkpoint fails

| What you see | What to check |
|---|---|
| Cloud Shell cannot find `deploy/gcp.sh` | Run `cd ~/inventory-demo`, then `ls Dockerfile deploy/gcp.sh`. Set `PROJECT_ID` in the current shell. |
| A permission error immediately after setup | Confirm the signed-in account owns the personal project and billing is linked. IAM changes can take a few minutes. Rerun the failed stage. |
| Database user creation says `inventory_rw` does not exist | Open Cloud SQL Studio on `inventory`, run all of `01_schema.sql` and repeat step 6. |
| Cloud Run opens but reports that the database is unavailable | Check **Cloud SQL → inventory-pg** is running. In **Cloud Run → inventory-demo → Revisions**, check the connection name, the runtime account and secret version against step 8. Then check the service’s **Logs** tab. |
| The overview is missing tables or data | In Cloud SQL Studio select `inventory` and repeat step 5, including its verification query. Then refresh the public URL. |
| The URL asks a recruiter to sign in | Under **Cloud Run → inventory-demo → Security**, check **Allow public access**. Step 8 applies this setting in a personal project. |
| The product you want has sold out before an interview | As the owner, open Cloud SQL Studio on `inventory` and run `UPDATE products SET available_qty = available_qty + 20 WHERE id = 'P001' RETURNING name, available_qty;` to add 20 fictional keyboards. Every execution adds 20. Existing orders are preserved. |
