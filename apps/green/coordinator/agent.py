import json
import uuid

import boto3
from langchain_core.messages import HumanMessage
from langchain_core.tools import tool

from bedrock_agentcore.runtime import BedrockAgentCoreApp

from model import AWS_REGION, get_model
from react_graph import build_react_graph

# AgentRuntime names as declared in the agentcore-resources GitOps chart.
SPECIALIST_RUNTIME_NAMES = {
    "accounts": "fictional_bank_accounts",
    "transactions": "fictional_bank_transactions",
    "service": "fictional_bank_service",
}

_agentcore = boto3.client("bedrock-agentcore", region_name=AWS_REGION)
_control = boto3.client("bedrock-agentcore-control", region_name=AWS_REGION)
_runtime_arns: dict[str, str] = {}


def _runtime_arn_by_name(runtime_name: str) -> str:
    # Resolved by name so the coordinator does not depend on ARNs known only after deploy.
    token = None
    while True:
        kwargs = {"nextToken": token} if token else {}
        page = _control.list_agent_runtimes(**kwargs)
        for runtime in page.get("agentRuntimes", []):
            if runtime.get("agentRuntimeName") == runtime_name:
                return runtime["agentRuntimeArn"]
        token = page.get("nextToken")
        if not token:
            return ""


def _call_specialist(name: str, prompt: str) -> str:
    if name not in _runtime_arns:
        _runtime_arns[name] = _runtime_arn_by_name(SPECIALIST_RUNTIME_NAMES[name])
    arn = _runtime_arns[name]
    if not arn:
        return f"{name} agent runtime not found (stub response)"
    response = _agentcore.invoke_agent_runtime(
        agentRuntimeArn=arn,
        runtimeSessionId=uuid.uuid4().hex + uuid.uuid4().hex,
        payload=json.dumps({"prompt": prompt}).encode(),
    )
    body = json.loads(response["response"].read())
    return body.get("result", "")


@tool
def ask_accounts_agent(request: str) -> str:
    """Delegate balance, statement, or address questions to the Accounts agent."""
    return _call_specialist("accounts", request)


@tool
def ask_transaction_agent(request: str) -> str:
    """Delegate transaction history or transaction detail questions to the Transaction agent."""
    return _call_specialist("transactions", request)


@tool
def ask_service_agent(request: str) -> str:
    """Delegate cheque book requests or KYC updates to the Service agent."""
    return _call_specialist("service", request)


SYSTEM_PROMPT = (
    "You are the Coordinator for a fictional bank. Route each customer request to the "
    "right specialist agent: Accounts, Transactions, or Service. Combine their answers "
    "into one reply. Do not answer account data yourself."
)

graph = build_react_graph(
    get_model(),
    [ask_accounts_agent, ask_transaction_agent, ask_service_agent],
    SYSTEM_PROMPT,
)

app = BedrockAgentCoreApp()


@app.entrypoint
def invoke(payload):
    prompt = payload.get("prompt", "")
    result = graph.invoke({"messages": [HumanMessage(content=prompt)]})
    return {"result": result["messages"][-1].content}


if __name__ == "__main__":
    app.run()
