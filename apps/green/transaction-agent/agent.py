from langchain_core.messages import HumanMessage
from langchain_core.tools import tool

from bedrock_agentcore.runtime import BedrockAgentCoreApp

from model import get_model
from react_graph import build_react_graph


@tool
def list_transactions(account_id: str, limit: int = 10) -> str:
    """List recent transactions for an account (stub)."""
    return f"Last {limit} transactions for {account_id}: none (stub)"


@tool
def get_transaction_details(transaction_id: str) -> str:
    """Return details for one transaction (stub)."""
    return f"Details for {transaction_id}: amount 0.00 (stub)"


SYSTEM_PROMPT = (
    "You are the Transaction agent for a fictional bank. Use tools to look up "
    "transactions and their details. Never invent transaction data."
)

graph = build_react_graph(
    get_model(),
    [list_transactions, get_transaction_details],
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
