#!/bin/bash
set -e

SUMMARY_DIR="./summary"
mkdir -p "$SUMMARY_DIR"
SUMMARY_FILE="$SUMMARY_DIR/summary.txt"
> "$SUMMARY_FILE"

SPIDERS=("Aichi" "BankOfChina")  # list of spiders

IMAGES=(
  "asia-southeast1-docker.pkg.dev/bilbyai-dev/scrapers/oc-scraper:v1"
  "asia-southeast1-docker.pkg.dev/bilbyai-dev/scrapers/oc-scraper-v2:v1"
)

for IMAGE in "${IMAGES[@]}"; do
    for SPIDER in "${SPIDERS[@]}"; do
        echo "=== Running $SPIDER in $IMAGE ===" | tee -a "$SUMMARY_FILE"
        docker run --rm -v "$(pwd)/summary:/app/summary" \
          $IMAGE scrapy crawl "$SPIDER" 2>&1 | tee -a "$SUMMARY_FILE"
        echo "" | tee -a "$SUMMARY_FILE"
    done
done

echo "All scrapers completed. Summary at $SUMMARY_FILE"
