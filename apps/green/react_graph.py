from typing import Annotated, Sequence, TypedDict

from langchain_core.messages import AnyMessage, SystemMessage
from langgraph.graph import END, START, StateGraph
from langgraph.graph.message import add_messages
from langgraph.prebuilt import ToolNode


class AgentState(TypedDict):
    messages: Annotated[Sequence[AnyMessage], add_messages]


def build_react_graph(model, tools, system_prompt: str):
    """Build a tool-calling loop: model -> (tools -> model)* -> END."""
    model_with_tools = model.bind_tools(tools)

    def call_model(state: AgentState):
        messages = [SystemMessage(content=system_prompt), *state["messages"]]
        return {"messages": [model_with_tools.invoke(messages)]}

    def should_continue(state: AgentState):
        return "tools" if state["messages"][-1].tool_calls else END

    graph = StateGraph(AgentState)
    graph.add_node("model", call_model)
    graph.add_node("tools", ToolNode(tools))
    graph.add_edge(START, "model")
    graph.add_conditional_edges("model", should_continue, ["tools", END])
    graph.add_edge("tools", "model")
    return graph.compile()
