import os

from langchain_aws import ChatBedrockConverse

# Amazon Ergo on Bedrock. Override with ERGO_MODEL_ID if the region needs an inference profile.
ERGO_MODEL_ID = os.environ.get("ERGO_MODEL_ID", "amazon.ergo-1.0")
AWS_REGION = os.environ.get("AWS_REGION", "ap-south-1")


def get_model() -> ChatBedrockConverse:
    return ChatBedrockConverse(model=ERGO_MODEL_ID, region_name=AWS_REGION, temperature=0)
