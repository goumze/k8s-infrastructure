# Build one capability image per service. Context is apps/:
#   docker build --build-arg SERVICE=balance-enquiry -f capability/Dockerfile .
FROM python:3.12-slim

ARG SERVICE
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

WORKDIR /app
COPY capability/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY capability/common ./common
COPY capability/${SERVICE}/app.py .

USER 10001
EXPOSE 8080
CMD ["gunicorn", "--bind", "0.0.0.0:8080", "--workers", "2", "app:app"]
