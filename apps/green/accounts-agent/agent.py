from langchain_core.messages import HumanMessage
from langchain_core.tools import tool

from bedrock_agentcore.runtime import BedrockAgentCoreApp

from model import get_model
from react_graph import build_react_graph


@tool
def get_balance(account_id: str) -> str:
    """Return the current balance for an account (stub)."""
    return f"Balance for {account_id}: 1000.00 (stub)"


@tool
def request_statement(account_id: str, months: int = 1) -> str:
    """Request an account statement for the given number of months (stub)."""
    return f"Statement requested for {account_id}, last {months} month(s) (stub)"


@tool
def update_address(account_id: str, new_address: str) -> str:
    """Submit a change of address for the account (stub)."""
    return f"Address change submitted for {account_id} (stub)"


SYSTEM_PROMPT = (
    "You are the Accounts agent for a fictional bank. Use tools to answer balance, "
    "statement, and address questions. Never invent account data."
)

graph = build_react_graph(
    get_model(),
    [get_balance, request_statement, update_address],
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
