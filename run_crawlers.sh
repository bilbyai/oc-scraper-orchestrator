#!/bin/bash
set -e

# === Environment setup ===
# Activate virtual environment if available
if [ -z "$VIRTUAL_ENV" ]; then
    echo "Activating virtual environment..."
    source "${VENV_PATH:-venv}/bin/activate"
fi

# === Directories ===
SUMMARY_DIR="/app/summary"
mkdir -p "$SUMMARY_DIR"
SUMMARY_FILE="$SUMMARY_DIR/summary.txt"
> "$SUMMARY_FILE"

# === Configuration ===
# Define your spiders, repos, and branches here
SPIDERS=("ExampleSpider")
REPOS=("example-repo-1" "example-repo-2")
BRANCHES=("main" "main")

# Optional GCS / Slack vars (should be set in environment)
GCS_BUCKET="${GCS_BUCKET:-your-bucket-name}"
GCS_PREFIX="${GCS_PREFIX:-summary}"
SLACK_WEBHOOK_URL="${SLACK_WEBHOOK_URL:-}"
SLACK_BOT_TOKEN="${SLACK_BOT_TOKEN:-}"
SLACK_CHANNEL_ID="${SLACK_CHANNEL_ID:-}"

# === Helper: Load .env file if exists ===
load_env() {
    local repo_path=$1
    if [ -f "/app/$repo_path/.env" ]; then
        echo "Loading environment variables from /app/$repo_path/.env"
        set -o allexport
        source "/app/$repo_path/.env"
        set +o allexport
    fi
}

# === Spider execution ===
run_spiders() {
    local repo_path=$1
    local branch=$2

    echo "Processing $repo_path on branch $branch..."
    cd "/app/$repo_path"

    load_env "$repo_path"
    git fetch --all
    git checkout "$branch"

    for spider in "${SPIDERS[@]}"; do
        RETRY_TRACK_FILE="${SUMMARY_DIR}/${repo_path}___${branch}___${spider}___retries.txt"
        : > "$RETRY_TRACK_FILE"

        echo "🕷️  Running spider $spider in $repo_path ($branch)..."

        max_retries=3
        retry_delay=5
        attempt=1

        while (( attempt <= max_retries )); do
            TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
            LOG_FILE="${SUMMARY_DIR}/${repo_path}___${branch}___${spider}___attempt${attempt}.log"
            : > "$LOG_FILE"

            echo "🕷️  Attempt $attempt/$max_retries — running $spider ..."

            if (( attempt == 2 )); then
                echo "⚙️  Applying custom retry settings with proxy middleware..."
                scrapy crawl "$spider" \
                    --nolog \
                    --logfile "$LOG_FILE" \
                    -s DOWNLOADER_MIDDLEWARES='{"scraper.middlewares.OxylabsProxyMiddleware": 350}' \
                    -s PROXY_COUNTRY="VN"
            else
                scrapy crawl "$spider" \
                    --nolog \
                    --logfile "$LOG_FILE"
            fi

            exit_code=$?
            result="fail"

            if (( exit_code == 0 )) && grep -q "'scraper_run_is_a_success': True" "$LOG_FILE"; then
                result="success"
                echo "✅  $repo_path/$branch/$spider succeeded (attempt $attempt)." >> "$SUMMARY_FILE"
            else
                echo "⚠️  $repo_path/$branch/$spider failed (attempt $attempt)."
            fi

            echo "attempt_${attempt}=${result}" >> "$RETRY_TRACK_FILE"

            [[ "$result" == "success" ]] && break

            if (( attempt < max_retries )); then
                echo "🔁 Retrying in ${retry_delay}s..."
                sleep $retry_delay
            else
                echo "❌  $repo_path/$branch/$spider failed after $max_retries attempts." >> "$SUMMARY_FILE"
            fi

            ((attempt++))
        done
    done

    cd - > /dev/null
}

# === Main loop ===
for i in "${!REPOS[@]}"; do
    run_spiders "${REPOS[$i]}" "${BRANCHES[$i]}"
done

echo "🧩 Crawling complete. Generating summary..."

# === Summarize results ===
python3 - <<'EOF'
import os, re, csv, ast

SUMMARY_DIR = "/app/summary"
CSV_PATH = os.path.join(SUMMARY_DIR, "summary.csv")

def parse_log(path):
    with open(path, "r", errors="ignore") as f:
        lines = f.readlines()
    tail = "".join(lines[-50:])
    matches = re.findall(r"\{[\s\S]*?\}", tail)
    if not matches:
        return {}
    try:
        return ast.literal_eval(matches[-1])
    except Exception:
        return {}

rows = []
for file in os.listdir(SUMMARY_DIR):
    if not file.endswith(".log"):
        continue
    parts = file.split("___")
    if len(parts) < 3:
        continue
    repo, branch, spider = parts[0], parts[1], parts[2]
    data = parse_log(os.path.join(SUMMARY_DIR, file))
    result = "success" if data.get("scraper_run_is_a_success") else "fail"
    rows.append({
        "repo": repo,
        "branch": branch,
        "spider": spider,
        "result": result,
        "articles_crawled": data.get("count_summary__articles_crawled", 0)
    })

if not rows:
    print("⚠️ No logs found to summarize.")
    exit()

with open(CSV_PATH, "w", newline="") as f:
    writer = csv.DictWriter(f, fieldnames=rows[0].keys())
    writer.writeheader()
    writer.writerows(rows)

print(f"✅ Summary CSV written → {CSV_PATH}")
EOF

# === Slack notification (optional) ===
echo "📤 Sending summary report to Slack..."
if [ -n "$SLACK_WEBHOOK_URL" ]; then
    curl -X POST -H 'Content-type: application/json' \
         --data "{\"text\": \"🕷️ Crawler run complete! Summary ready in /app/summary/summary.csv\"}" \
         "$SLACK_WEBHOOK_URL"
else
    echo "⚠️  No Slack webhook configured. Skipping notification."
fi

echo "✅ Done!"
