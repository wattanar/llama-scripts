# llama-scripts

Shell scripts for running local LLMs with [llama.cpp](https://github.com/ggml-org/llama.cpp)
(`llama-server`). Tested on AMD RX 9070 XT (16 GiB VRAM) with 32 GiB RAM.

| Script | Model | Notes |
|---|---|---|
| `muse-glimmer-30b.sh` | Muse-Glimmer-1.5-30B (dense, IQ3_XXS + Q8_0 vision) | `--fit`, mmap, q8 KV, reasoning effort `xhigh` |
| `qwen4_35b_a3b.sh` | Qwen4-35B-A3B (MoE, IQ3_XXS + BF16 vision) | `-ngl 999`, `--n-cpu-moe 9`, lazy loading |

Both scripts share helpers in `common.sh` (keep it next to the scripts) and
preserve their tuned defaults — every setting is overridable via environment
variables; run `<script> --help` for the full list.

```sh
./muse-glimmer-30b.sh --check          # validate paths/values, print command, don't start
CTX=65536 ./qwen4_35b_a3b.sh          # lower the context budget
HOST=0.0.0.0 API_KEY=secret ./muse-glimmer-30b.sh   # LAN access, authenticated
```

Validation fails before starting: missing binary/model/mmproj, non-integer
`CTX`/`PORT`, out-of-range ports, and invalid KV types / reasoning levels are
rejected. By default the server binds `127.0.0.1` (loopback only); binding
`0.0.0.0` without `API_KEY` prints a warning.

## Pi Coding Agent

Update `~/.pi/agent/models.json` before starting a script:

```json
{
  "$schema": "https://pi.dev/schemas/models.schema.json",
  "providers": {
    "local-llama": {
      "baseUrl": "http://127.0.0.1:8081/v1",
      "api": "openai-completions",
      "apiKey": "none",
      "models": [
        {
          "id": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS",
          "name": "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS",
          "contextWindow": 131072,
          "maxTokens": 32768,
          "reasoning": true,
          "input": ["text", "image"]
        },
        {
          "id": "Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS",
          "name": "Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_XXS",
          "contextWindow": 131072,
          "maxTokens": 32768,
          "reasoning": true,
          "input": ["text", "image"]
        }
      ]
    }
  }
}
```

## Tests

```sh
shellcheck common.sh muse-glimmer-30b.sh qwen4_35b_a3b.sh tests/test_scripts.sh
./tests/test_scripts.sh   # stub llama-server; no GPU or real models needed
```
