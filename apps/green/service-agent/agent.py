from langchain_core.messages import HumanMessage
from langchain_core.tools import tool

from bedrock_agentcore.runtime import BedrockAgentCoreApp

from model import get_model
from react_graph import build_react_graph


@tool
def request_checkbook(account_id: str) -> str:
    """Order a cheque book for the account (stub)."""
    return f"Cheque book requested for {account_id} (stub)"


@tool
def update_kyc(account_id: str, document_type: str) -> str:
    """Record a KYC document update for the account (stub)."""
    return f"KYC update ({document_type}) recorded for {account_id} (stub)"


SYSTEM_PROMPT = (
    "You are the Service agent for a fictional bank. Handle cheque book requests and "
    "KYC updates using tools. Never invent service outcomes."
)

graph = build_react_graph(
    get_model(),
    [request_checkbook, update_kyc],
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
