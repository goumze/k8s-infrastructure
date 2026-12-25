# Build one stub image per service: docker build --build-arg SERVICE=api -f blue/Dockerfile .
FROM python:3.12-slim

ARG SERVICE
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

WORKDIR /app
COPY blue/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY blue/${SERVICE}/app.py .

USER 10001
EXPOSE 8080
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "app:app"]
