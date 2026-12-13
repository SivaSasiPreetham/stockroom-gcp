#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 2 || ! "$2" =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]]; then
  echo "Usage: bash deploy/gcp.sh {prepare|db-access|build|release} YOUR_PROJECT_ID" >&2
  exit 2
fi

stage="$1"
project="$2"
export CLOUDSDK_CORE_PROJECT="$project"
export CLOUDSDK_CORE_DISABLE_PROMPTS=1
region=us-central1
instance=inventory-pg
service=inventory-demo
repo=demo-images
secret=inventory-db-password
runtime="inventory-app@${project}.iam.gserviceaccount.com"
builder="inventory-build@${project}.iam.gserviceaccount.com"
image="${region}-docker.pkg.dev/${project}/${repo}/inventory-app:v1"
cd "$(dirname "$0")/.."

project_number="$(gcloud projects describe "$project" --format='value(projectNumber)')"
[[ -n "$project_number" ]]
bucket="gs://${project_number}-inventory-build-src"

ensure_account() {
  local name="$1"
  local account="${name}@${project}.iam.gserviceaccount.com"
  if ! gcloud iam service-accounts describe "$account" --format=none 2>/dev/null; then
    gcloud iam service-accounts create "$name" --display-name="$name"
  fi
}

database_password_version() {
  gcloud secrets describe "$secret" --format='value(versionAliases.database)'
}

case "$stage" in
  prepare)
    gcloud services enable serviceusage.googleapis.com cloudresourcemanager.googleapis.com \
      iam.googleapis.com run.googleapis.com sqladmin.googleapis.com secretmanager.googleapis.com \
      cloudbuild.googleapis.com artifactregistry.googleapis.com storage.googleapis.com logging.googleapis.com
    ensure_account inventory-app
    ensure_account inventory-build
    if ! gcloud artifacts repositories describe "$repo" --location="$region" --format=none 2>/dev/null; then
      gcloud artifacts repositories create "$repo" --repository-format=docker --location="$region"
    fi
    if ! gcloud storage buckets describe "$bucket" --format=none 2>/dev/null; then
      gcloud storage buckets create "$bucket" --location="$region" \
        --uniform-bucket-level-access --public-access-prevention
    fi
    gcloud projects add-iam-policy-binding "$project" --member="serviceAccount:$runtime" \
      --role=roles/cloudsql.client --condition=None --format=none
    gcloud projects add-iam-policy-binding "$project" --member="serviceAccount:$builder" \
      --role=roles/logging.logWriter --condition=None --format=none
    gcloud artifacts repositories add-iam-policy-binding "$repo" --location="$region" \
      --member="serviceAccount:$builder" --role=roles/artifactregistry.writer --format=none
    gcloud storage buckets add-iam-policy-binding "$bucket" \
      --member="serviceAccount:$builder" --role=roles/storage.objectViewer --format=none
    operator="$(gcloud auth list --filter='status:ACTIVE' --format='value(account)')"
    [[ -n "$operator" ]]
    for account in "$runtime" "$builder"; do
      gcloud iam service-accounts add-iam-policy-binding "$account" \
        --member="user:$operator" --role=roles/iam.serviceAccountUser --format=none
    done
    echo "Ready: service accounts, image repository and source bucket in project $project."
    ;;
  db-access)
    gcloud sql databases describe inventory --instance="$instance" --format=none
    if ! gcloud secrets describe "$secret" --format=none 2>/dev/null; then
      gcloud secrets create "$secret" --replication-policy=automatic
    fi
    app_user="$(gcloud sql users list --instance="$instance" --filter='name=inventory_app' --format='value(name)')"
    etag="$(gcloud secrets describe "$secret" --format='value(etag)')"
    version="$(database_password_version)"
    if [[ -z "$app_user" && -z "$version" ]]; then
      # Old attempts may already have saved a hex-only password in version 1.
      # Reserve one valid credential before creating the user so retries agree.
      entropy="$(openssl rand -hex 30)"
      password="aA1!${entropy}"
      resource="$(printf '%s' "$password" | gcloud secrets versions add "$secret" \
        --data-file=- --format='value(name)')"
      if [[ ! "${resource##*/}" =~ ^[1-9][0-9]*$ ]]; then
        resource="$(gcloud secrets versions describe latest --secret="$secret" --format='value(name)')"
      fi
      version="${resource##*/}"
      if [[ ! "$version" =~ ^[1-9][0-9]*$ ]]; then
        echo "Could not identify the new Secret Manager version. Rerun db-access." >&2
        exit 1
      fi
      saved_password="$(gcloud secrets versions access "$version" --secret="$secret")"
      if [[ "$saved_password" != "$password" ]]; then
        echo "The new password version could not be verified. Rerun db-access." >&2
        exit 1
      fi
      unset password entropy saved_password
      gcloud secrets update "$secret" --update-version-aliases="database=$version" \
        --etag="$etag" --format=none
    fi
    # A working user from the original release already uses version 1.
    version="${version:-1}"
    if [[ -z "$app_user" ]]; then
      flags_file="$(mktemp)"
      trap 'rm -f -- "$flags_file"' EXIT
      gcloud secrets versions access "$version" --secret="$secret" --format='get(payload.data)' | \
        python3 -c '
import base64, json, sys
password = base64.urlsafe_b64decode(sys.stdin.read().strip()).decode("utf-8")
json.dump({"--password": password}, sys.stdout)
' > "$flags_file"
      gcloud sql users create inventory_app --instance="$instance" \
        --database-roles=inventory_rw --flags-file="$flags_file" --format=none
      rm -f -- "$flags_file"
      trap - EXIT
    fi
    gcloud secrets add-iam-policy-binding "$secret" --member="serviceAccount:$runtime" \
      --role=roles/secretmanager.secretAccessor --format=none
    echo "Ready: database user inventory_app and Secret Manager version $version."
    ;;
  build)
    gcloud builds submit . --suppress-logs --region="$region" --config=deploy/cloudbuild.yaml \
      --service-account="projects/$project/serviceAccounts/$builder" \
      --gcs-source-staging-dir="$bucket/source" --substitutions="_IMAGE=$image"
    echo "Ready: $image"
    ;;
  release)
    connection="$(gcloud sql instances describe "$instance" --format='value(connectionName)')"
    [[ -n "$connection" ]]
    version="$(database_password_version)"
    version="${version:-1}"
    gcloud run deploy "$service" --region="$region" --image="$image" --service-account="$runtime" \
      --no-invoker-iam-check --ingress=all --execution-environment=gen2 \
      --cpu=1 --memory=512Mi --concurrency=4 --min=0 --max=2 --cpu-throttling --port=8080 \
      --set-cloudsql-instances="$connection" \
      --set-env-vars="DB_HOST=/cloudsql/$connection,DB_NAME=inventory,DB_USER=inventory_app,DB_PORT=5432" \
      --set-secrets="DB_PASSWORD=$secret:$version"
    gcloud run services describe "$service" --region="$region" --format='value(status.url)'
    ;;
  *)
    echo "Use prepare, db-access, build, or release." >&2
    exit 2
    ;;
esac
