# llama-scripts

A sample shell script for running local llm with llama.cpp

## Pi Coding Agent

Update `~/.pi/agent/models.json` before start a script

```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "local-llama": {
      "baseUrl": "http://0.0.0.0:8081/v1",
      "api": "openai-completions",
      "apiKey": "none",
      "models": [
        {
          "id": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS",
          "name": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS",
          "contextWindow": 131072,
          "maxTokens": 32768,
          "input": ["text", "image"]
        }
      ]
    }
  } 
}
```
