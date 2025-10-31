# syntax=docker/dockerfile:1
FROM python:3.11-slim

WORKDIR /app

# Install system dependencies
RUN apt-get update && \
    apt-get install -y --no-install-recommends git python3-venv && \
    rm -rf /var/lib/apt/lists/*
RUN apt-get update && apt-get install -y curl

# Accept GitHub token and branch names as build args
ARG GITHUB_TOKEN
ARG BRANCH1=main
ARG BRANCH2=main
ARG VENV_PATH=/app/venv

# Store branch names and venv path as environment variables
ENV BRANCH1=${BRANCH1}
ENV BRANCH2=${BRANCH2}
ENV VENV_PATH=${VENV_PATH}

# Clone repositories at build time (GITHUB_TOKEN passed as build arg)
RUN git clone https://${GITHUB_TOKEN}@github.com/bilbyai/OC-Scraper.git && \
    git clone https://${GITHUB_TOKEN}@github.com/bilbyai/OC-scraper-v2.git

# Create virtual environment
RUN python3 -m venv $VENV_PATH

# Install dependencies
COPY requirements.txt /app/requirements.txt
# Optional: copy credentials if safe
COPY bilbyai-dev-ffaef4f39949.json /app/creds/service-account.json
ENV GOOGLE_APPLICATION_CREDENTIALS=/app/creds/service-account.json

RUN $VENV_PATH/bin/pip install --upgrade pip && \
    if [ -f requirements.txt ]; then $VENV_PATH/bin/pip install -r requirements.txt; fi

# Copy crawler script
COPY run_crawlers.sh /app/run_crawlers.sh
RUN chmod +x /app/run_crawlers.sh

# Use JSON array CMD to handle signals correctly
CMD ["bash", "-c", "/app/run_crawlers.sh"]
