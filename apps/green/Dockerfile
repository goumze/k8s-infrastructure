# Build one image per agent from the apps/green context, for example:
#   docker buildx build --platform linux/arm64 --build-arg AGENT=accounts-agent -t fictional-bank:green-accounts-agent-v1 apps/green
FROM python:3.12-slim

ARG AGENT
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY model.py react_graph.py ./
COPY ${AGENT}/agent.py ./agent.py

# AgentCore runtimes serve on 8080 (BedrockAgentCoreApp).
USER 10001
EXPOSE 8080
CMD ["python", "agent.py"]
