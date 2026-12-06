FROM public.ecr.aws/docker/library/python:3.11-slim

WORKDIR /app

# Playwright's bundled Node driver needs libatomic at runtime
RUN apt-get update \
    && apt-get install -y --no-install-recommends libatomic1 \
    && rm -rf /var/lib/apt/lists/*

COPY market-data/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY _shared /app/_shared
COPY market-data/agent.py market-data/server.py /app/

EXPOSE 8080

CMD ["opentelemetry-instrument", "uvicorn", "server:app", "--host", "0.0.0.0", "--port", "8080"]
